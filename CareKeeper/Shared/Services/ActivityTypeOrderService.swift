import CloudKit
import Combine
import Foundation

// MARK: - Storage

/// Where a participant's personal activity type order for each shared caree is kept for
/// their other devices.
protocol ActivityTypeOrderStore: Sendable {
    /// The stored order for the caree, or `nil` if the user has never saved one.
    func fetchOrder(careeID: UUID) async throws -> [UUID]?
    func saveOrder(_ ids: [UUID], careeID: UUID) async throws
}

/// Stores each caree's order in the user's **private** database as
/// `CD_UserSettings/activityTypeOrder/<careeID>`: the record type and `CD_value` string field
/// the display name and the caree order already use, so no schema change. One record per
/// caree, so two devices reordering different carees never overwrite each other. Private
/// records are never shared: the owner and other participants never see it.
struct CloudKitActivityTypeOrderStore: ActivityTypeOrderStore {
    private func recordID(for careeID: UUID) -> CKRecord.ID {
        CKRecord.ID(
            recordName: ActivityTypeOrderService.recordName(for: careeID),
            zoneID: CKRecordZone.ID(zoneName: CloudKitConfig.zoneName)
        )
    }

    private var database: CKDatabase {
        CKContainer(identifier: CloudKitConfig.containerID).privateCloudDatabase
    }

    func fetchOrder(careeID: UUID) async throws -> [UUID]? {
        do {
            let record = try await database.record(for: recordID(for: careeID))
            guard let value = record[ActivityTypeOrderService.valueField] as? String else { return nil }
            return CareeOrderService.decode(value)
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            return nil
        }
    }

    func saveOrder(_ ids: [UUID], careeID: UUID) async throws {
        let id = recordID(for: careeID)
        let record = CKRecord(recordType: ActivityTypeOrderService.recordType, recordID: id)
        record[ActivityTypeOrderService.valueField] = CareeOrderService.encode(ids) as CKRecordValue
        // Last writer wins: overwrite whatever is on the server, no change-tag check.
        let results = try await database.modifyRecords(
            saving: [record],
            deleting: [],
            savePolicy: .allKeys,
            atomically: true
        )
        if case let .failure(error)? = results.saveResults[id] {
            throw error
        }
    }
}

// MARK: - Service

/// A participant's personal order of a shared caree's activity types: a list of activity type
/// IDs per caree. Applied on top of the owner's order with `CareeOrdering.ordered`, so types
/// it does not name (added later) follow it in the owner's order.
///
/// Only shared carees use it; an owner's drag still sets the shared `listOrder`. Kept locally
/// in app group `UserDefaults` for an instant display, and in CloudKit for the user's other
/// devices. Modelled on `CareeOrderService`. The phone writes it; the watch only reads it.
@MainActor
final class ActivityTypeOrderService: ObservableObject {
    static let shared = ActivityTypeOrderService()

    nonisolated static let recordType = "CD_UserSettings"
    nonisolated static let valueField = "CD_value"
    nonisolated static let defaultsKey = "personalActivityTypeOrders"

    nonisolated static func recordName(for careeID: UUID) -> String {
        "CD_UserSettings/activityTypeOrder/\(careeID.uuidString)"
    }

    @Published private(set) var orders: [UUID: [UUID]]

    private let defaults: UserDefaults
    private let store: ActivityTypeOrderStore?
    private let saveDelay: Duration
    private var saveTasks: [UUID: Task<Void, Never>] = [:]
    private var saveTokens: [UUID: UUID] = [:]
    /// Bumped per caree on every local change, so a fetch that started earlier cannot
    /// overwrite it.
    private var localRevisions: [UUID: Int] = [:]

    private convenience init() {
        self.init(
            defaults: UserDefaults(suiteName: CloudKitConfig.appGroupID) ?? .standard,
            store: CloudKitActivityTypeOrderStore()
        )
    }

    /// - Parameters:
    ///   - store: `nil` keeps the orders on this device only (tests, previews).
    ///   - saveDelay: coalesces rapid drags into one CloudKit write per caree.
    init(defaults: UserDefaults, store: ActivityTypeOrderStore?, saveDelay: Duration = .seconds(1)) {
        self.defaults = defaults
        self.store = store
        self.saveDelay = saveDelay
        // Read only: launching never writes, so a stale local copy cannot overwrite CloudKit.
        let stored = defaults.dictionary(forKey: Self.defaultsKey) as? [String: [String]] ?? [:]
        var orders: [UUID: [UUID]] = [:]
        for (key, value) in stored {
            guard let careeID = UUID(uuidString: key) else { continue }
            orders[careeID] = value.compactMap(UUID.init(uuidString:))
        }
        self.orders = orders
    }

    /// The personal order for the caree; empty when the user has not arranged it.
    func order(for careeID: UUID) -> [UUID] {
        orders[careeID] ?? []
    }

    /// Replaces the caree's order (after a drag) and saves it locally and, shortly after, to
    /// CloudKit.
    func setOrder(_ ids: [UUID], for careeID: UUID) {
        guard ids != order(for: careeID) else { return }
        orders[careeID] = ids
        localRevisions[careeID, default: 0] += 1
        persistLocally()
        scheduleSave(for: careeID)
    }

    /// Reads the caree's order saved by the user's other devices. On failure or when offline
    /// the last known order stays. A local change made while the fetch was in flight wins.
    func refresh(careeID: UUID) async {
        guard let store, saveTasks[careeID] == nil else { return }
        let revision = localRevisions[careeID, default: 0]
        do {
            guard let remote = try await store.fetchOrder(careeID: careeID),
                  revision == localRevisions[careeID, default: 0], saveTasks[careeID] == nil,
                  remote != order(for: careeID) else { return }
            orders[careeID] = remote
            persistLocally()
        } catch {
            AppLogger.cloudkit.warning("Failed to fetch personal activity type order: \(error.localizedDescription)")
        }
    }

    private func persistLocally() {
        var stored: [String: [String]] = [:]
        for (careeID, ids) in orders {
            stored[careeID.uuidString] = ids.map(\.uuidString)
        }
        defaults.set(stored, forKey: Self.defaultsKey)
    }

    private func scheduleSave(for careeID: UUID) {
        guard let store else { return }
        let previous = saveTasks[careeID]
        previous?.cancel()
        let value = order(for: careeID)
        let delay = saveDelay
        let token = UUID()
        saveTokens[careeID] = token
        saveTasks[careeID] = Task { [weak self] in
            // Saves for one caree run one at a time, so an older write never lands after a
            // newer one.
            await previous?.value
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            if !Task.isCancelled {
                do {
                    try await store.saveOrder(value, careeID: careeID)
                } catch {
                    AppLogger.cloudkit
                        .warning("Failed to save personal activity type order: \(error.localizedDescription)")
                }
            }
            guard let self, saveTokens[careeID] == token else { return }
            saveTasks[careeID] = nil
            saveTokens[careeID] = nil
        }
    }
}
