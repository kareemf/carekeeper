import CloudKit
import Combine
import Foundation

// MARK: - Ordering rules

/// Pure rules for the personal caree order. No view or CloudKit involvement, so they are
/// unit tested directly and shared by the phone and the watch.
enum CareeOrdering {
    /// Displayed order: items whose IDs are in `order`, in that order, then every other item
    /// in the order given (today's default: owned by `listOrder`, then shared by `listOrder`).
    ///
    /// Returns every item it is given exactly once: an item missing from `order` is placed
    /// after the ordered ones, never dropped.
    static func ordered<T>(_ items: [T], by order: [UUID], id: (T) -> UUID) -> [T] {
        guard !order.isEmpty, !items.isEmpty else { return items }

        var indicesByID: [UUID: [Int]] = [:]
        for (index, item) in items.enumerated() {
            indicesByID[id(item), default: []].append(index)
        }

        var used = [Bool](repeating: false, count: items.count)
        var placed = Set<UUID>()
        var result: [T] = []
        result.reserveCapacity(items.count)

        for orderedID in order where placed.insert(orderedID).inserted {
            for index in indicesByID[orderedID] ?? [] {
                result.append(items[index])
                used[index] = true
            }
        }
        for (index, item) in items.enumerated() where !used[index] {
            result.append(item)
        }
        return result
    }

    static func ordered<T: Identifiable>(_ items: [T], by order: [UUID]) -> [T] where T.ID == UUID {
        ordered(items, by: order, id: \.id)
    }

    /// Moves the elements at `offsets` so they sit before `destination`, with the same meaning
    /// as SwiftUI's `move(fromOffsets:toOffset:)` (written out so `Shared/` needs no SwiftUI).
    static func move<T>(_ elements: [T], fromOffsets offsets: IndexSet, toOffset destination: Int) -> [T] {
        let sources = offsets.filter { $0 >= 0 && $0 < elements.count }.sorted()
        guard !sources.isEmpty else { return elements }

        let moving = sources.map { elements[$0] }
        var remaining = elements
        for index in sources.reversed() {
            remaining.remove(at: index)
        }
        let clamped = min(max(destination, 0), elements.count)
        let insertAt = clamped - sources.count(where: { $0 < clamped })
        remaining.insert(contentsOf: moving, at: insertAt)
        return remaining
    }

    /// The personal order after the user drags rows of the displayed list.
    ///
    /// `displayed` is the list as shown (loaded carees only); `current` is the stored order,
    /// which may name carees that have not loaded yet (shared carees load after owned ones).
    /// Those unloaded IDs stay anchored after the loaded ID that preceded them, so a drag
    /// during launch never erases their positions.
    static func personalOrder(
        afterMoving offsets: IndexSet,
        to destination: Int,
        displayed: [UUID],
        current: [UUID]
    ) -> [UUID] {
        let displayedSet = Set(displayed)
        var head: [UUID] = []
        var followers: [UUID: [UUID]] = [:]
        var previousLoaded: UUID?
        var seen = Set<UUID>()

        for id in current where seen.insert(id).inserted {
            if displayedSet.contains(id) {
                previousLoaded = id
            } else if let previousLoaded {
                followers[previousLoaded, default: []].append(id)
            } else {
                head.append(id)
            }
        }

        var result = head
        var added = Set(head)
        for id in move(displayed, fromOffsets: offsets, toOffset: destination) where added.insert(id).inserted {
            result.append(id)
            for follower in followers[id] ?? [] where added.insert(follower).inserted {
                result.append(follower)
            }
        }
        return result
    }

    /// The order without `ids`; used when the user deletes a caree or leaves a share.
    static func removing(_ ids: [UUID], from order: [UUID]) -> [UUID] {
        let removed = Set(ids)
        return order.filter { !removed.contains($0) }
    }
}

// MARK: - Storage

/// Where the personal order is kept for the user's other devices.
protocol CareeOrderStore: Sendable {
    /// The stored order, or `nil` if the user has never saved one.
    func fetchOrder() async throws -> [UUID]?
    func saveOrder(_ ids: [UUID]) async throws
}

/// Stores the order in the user's **private** database as `CD_UserSettings/careeOrder`, the
/// same record type and `CD_value` string field the display name uses. Private records are
/// never shared, so no other user can see or change it. No schema change.
struct CloudKitCareeOrderStore: CareeOrderStore {
    private var recordID: CKRecord.ID {
        CKRecord.ID(
            recordName: CareeOrderService.recordName,
            zoneID: CKRecordZone.ID(zoneName: CloudKitConfig.zoneName)
        )
    }

    private var database: CKDatabase {
        CKContainer(identifier: CloudKitConfig.containerID).privateCloudDatabase
    }

    func fetchOrder() async throws -> [UUID]? {
        do {
            let record = try await database.record(for: recordID)
            guard let value = record[CareeOrderService.valueField] as? String else { return nil }
            return CareeOrderService.decode(value)
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            return nil
        }
    }

    func saveOrder(_ ids: [UUID]) async throws {
        let id = recordID
        let record = CKRecord(recordType: CareeOrderService.recordType, recordID: id)
        record[CareeOrderService.valueField] = CareeOrderService.encode(ids) as CKRecordValue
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

/// The user's personal caree order: a list of caree IDs, owned and shared together.
///
/// Kept locally in app group `UserDefaults` for an instant launch, and in CloudKit for the
/// user's other devices. Modelled on `CaregiverDisplayNameService`. The phone writes it;
/// the watch only reads it.
@MainActor
final class CareeOrderService: ObservableObject {
    static let shared = CareeOrderService()

    nonisolated static let recordType = "CD_UserSettings"
    nonisolated static let recordName = "CD_UserSettings/careeOrder"
    nonisolated static let valueField = "CD_value"
    nonisolated static let defaultsKey = "personalCareeOrder"

    @Published private(set) var order: [UUID]

    private let defaults: UserDefaults
    private let store: CareeOrderStore?
    private let saveDelay: Duration
    private var saveTask: Task<Void, Never>?
    private var saveToken: UUID?
    /// Bumped on every local change, so a fetch that started earlier cannot overwrite it.
    private var localRevision = 0

    private convenience init() {
        self.init(
            defaults: UserDefaults(suiteName: CloudKitConfig.appGroupID) ?? .standard,
            store: CloudKitCareeOrderStore()
        )
    }

    /// - Parameters:
    ///   - store: `nil` keeps the order on this device only (tests, previews).
    ///   - saveDelay: coalesces rapid drags into one CloudKit write.
    init(defaults: UserDefaults, store: CareeOrderStore?, saveDelay: Duration = .seconds(1)) {
        self.defaults = defaults
        self.store = store
        self.saveDelay = saveDelay
        // Read only: launching never writes, so a stale local copy cannot overwrite CloudKit.
        let stored = defaults.stringArray(forKey: Self.defaultsKey) ?? []
        self.order = stored.compactMap(UUID.init(uuidString:))
    }

    /// Replaces the order (after a drag) and saves it locally and, shortly after, to CloudKit.
    func setOrder(_ ids: [UUID]) {
        guard ids != order else { return }
        order = ids
        localRevision += 1
        persistLocally()
        scheduleSave()
    }

    /// Forgets carees the user deleted or whose share they left.
    func remove(_ ids: [UUID]) {
        setOrder(CareeOrdering.removing(ids, from: order))
    }

    /// Reads the order saved by the user's other devices. On failure or when offline the last
    /// known order stays. A local change made while the fetch was in flight wins.
    func refresh() async {
        guard let store, saveTask == nil else { return }
        let revision = localRevision
        do {
            guard let remote = try await store.fetchOrder(), revision == localRevision, saveTask == nil,
                  remote != order else { return }
            order = remote
            persistLocally()
        } catch {
            AppLogger.cloudkit.warning("Failed to fetch personal caree order: \(error.localizedDescription)")
        }
    }

    private func persistLocally() {
        defaults.set(order.map(\.uuidString), forKey: Self.defaultsKey)
    }

    private func scheduleSave() {
        guard let store else { return }
        let previous = saveTask
        previous?.cancel()
        let value = order
        let delay = saveDelay
        let token = UUID()
        saveToken = token
        saveTask = Task { [weak self] in
            // Saves run one at a time, so an older write can never land after a newer one.
            await previous?.value
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            if !Task.isCancelled {
                do {
                    try await store.saveOrder(value)
                } catch {
                    AppLogger.cloudkit.warning("Failed to save personal caree order: \(error.localizedDescription)")
                }
            }
            guard let self, saveToken == token else { return }
            saveTask = nil
            saveToken = nil
        }
    }

    // MARK: - Encoding (`CD_value` holds a JSON array of UUID strings)

    nonisolated static func encode(_ ids: [UUID]) -> String {
        let strings = ids.map(\.uuidString)
        guard let data = try? JSONEncoder().encode(strings),
              let json = String(bytes: data, encoding: .utf8)
        else { return "[]" }
        return json
    }

    nonisolated static func decode(_ value: String) -> [UUID]? {
        guard let strings = try? JSONDecoder().decode([String].self, from: Data(value.utf8)) else { return nil }
        return strings.compactMap(UUID.init(uuidString:))
    }
}
