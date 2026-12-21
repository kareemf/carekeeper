import XCTest

/// The personal activity type order of shared carees, one order per caree.
@MainActor
final class ActivityTypeOrderServiceTests: XCTestCase {
    /// In-memory stand-in for the per-caree CloudKit records. `holdNextFetch` holds a fetch open.
    private actor FakeStore: ActivityTypeOrderStore {
        var remote: [UUID: [UUID]] = [:]
        var fetchError: Error?
        var saves: [(careeID: UUID, ids: [UUID])] = []
        var fetchCount = 0
        private var gate: CheckedContinuation<Void, Never>?
        private var holdFetch = false

        init(remote: [UUID: [UUID]] = [:]) {
            self.remote = remote
        }

        func setRemote(_ ids: [UUID]?, for careeID: UUID) {
            remote[careeID] = ids
        }

        func failFetches(with error: Error) {
            fetchError = error
        }

        func holdNextFetch() {
            holdFetch = true
        }

        func releaseFetch() {
            gate?.resume()
            gate = nil
        }

        func fetchOrder(careeID: UUID) async throws -> [UUID]? {
            fetchCount += 1
            if holdFetch {
                holdFetch = false
                await withCheckedContinuation { gate = $0 }
            }
            if let fetchError { throw fetchError }
            return remote[careeID]
        }

        func saveOrder(_ ids: [UUID], careeID: UUID) async throws {
            saves.append((careeID, ids))
            remote[careeID] = ids
        }
    }

    private var defaults: UserDefaults!
    private var suiteName: String!
    private let caree1 = UUID(), caree2 = UUID()
    private let a = UUID(), b = UUID(), c = UUID()

    override func setUp() {
        super.setUp()
        suiteName = "ActivityTypeOrderServiceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func waitForSaves(_ store: FakeStore, count: Int) async {
        for _ in 0 ..< 100 {
            if await store.saves.count >= count { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func testStartsEmpty() {
        let service = ActivityTypeOrderService(defaults: defaults, store: nil)
        XCTAssertEqual(service.order(for: caree1), [])
    }

    func testOrdersAreKeptPerCaree() {
        let service = ActivityTypeOrderService(defaults: defaults, store: nil)
        service.setOrder([b, a], for: caree1)
        service.setOrder([c], for: caree2)

        XCTAssertEqual(service.order(for: caree1), [b, a])
        XCTAssertEqual(service.order(for: caree2), [c])
    }

    func testLocalCopySurvivesRelaunch() {
        let first = ActivityTypeOrderService(defaults: defaults, store: nil)
        first.setOrder([b, a, c], for: caree1)
        first.setOrder([c, a], for: caree2)

        let second = ActivityTypeOrderService(defaults: defaults, store: nil)
        XCTAssertEqual(second.order(for: caree1), [b, a, c])
        XCTAssertEqual(second.order(for: caree2), [c, a])
    }

    func testLaunchDoesNotWriteToCloudKit() async {
        let seed = ActivityTypeOrderService(defaults: defaults, store: nil)
        seed.setOrder([b, a], for: caree1)
        let store = FakeStore(remote: [caree1: [a, b]])

        _ = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        try? await Task.sleep(for: .milliseconds(100))

        let saves = await store.saves
        XCTAssertTrue(saves.isEmpty, "A stale local copy must not overwrite CloudKit at launch")
    }

    func testSetOrderSavesThatCareesRecord() async {
        let store = FakeStore()
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)

        service.setOrder([c, b, a], for: caree1)
        await waitForSaves(store, count: 1)

        let saves = await store.saves
        XCTAssertEqual(saves.map(\.careeID), [caree1])
        XCTAssertEqual(saves.map(\.ids), [[c, b, a]])
    }

    func testRapidChangesToOneCareeCoalesceIntoLatestSave() async {
        let store = FakeStore()
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .milliseconds(50))

        service.setOrder([a, b, c], for: caree1)
        service.setOrder([b, a, c], for: caree1)
        service.setOrder([c, b, a], for: caree1)
        await waitForSaves(store, count: 1)
        try? await Task.sleep(for: .milliseconds(100))

        let saves = await store.saves
        XCTAssertEqual(saves.map(\.ids), [[c, b, a]])
    }

    /// A drag on one caree must not cancel the pending save of another.
    func testChangesToDifferentCareesBothSave() async {
        let store = FakeStore()
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .milliseconds(50))

        service.setOrder([b, a], for: caree1)
        service.setOrder([c], for: caree2)
        await waitForSaves(store, count: 2)
        try? await Task.sleep(for: .milliseconds(100))

        let saves = await store.saves
        XCTAssertEqual(Set(saves.map(\.careeID)), [caree1, caree2])
        XCTAssertEqual(saves.count, 2)
    }

    func testSettingTheSameOrderDoesNotSave() async {
        let store = FakeStore()
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        service.setOrder([a, b], for: caree1)
        await waitForSaves(store, count: 1)

        service.setOrder([a, b], for: caree1)
        try? await Task.sleep(for: .milliseconds(100))

        let saves = await store.saves
        XCTAssertEqual(saves.count, 1)
    }

    func testRefreshAppliesRemoteOrderWithoutWritingBack() async {
        let store = FakeStore(remote: [caree1: [c, a, b]])
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)

        await service.refresh(careeID: caree1)
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(service.order(for: caree1), [c, a, b])
        XCTAssertEqual(
            ActivityTypeOrderService(defaults: defaults, store: nil).order(for: caree1),
            [c, a, b],
            "a fetched order is kept locally"
        )
        let saves = await store.saves
        XCTAssertTrue(saves.isEmpty)
    }

    func testRefreshOfOneCareeLeavesOthersAlone() async {
        let store = FakeStore(remote: [caree1: [c, a]])
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        service.setOrder([b], for: caree2)
        await waitForSaves(store, count: 1)

        await service.refresh(careeID: caree1)

        XCTAssertEqual(service.order(for: caree1), [c, a])
        XCTAssertEqual(service.order(for: caree2), [b])
    }

    func testRefreshWithNoRemoteRecordKeepsLocalOrder() async {
        let store = FakeStore()
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        service.setOrder([b, a], for: caree1)
        await waitForSaves(store, count: 1)
        await store.setRemote(nil, for: caree1)

        await service.refresh(careeID: caree1)

        XCTAssertEqual(service.order(for: caree1), [b, a])
    }

    func testRefreshFailureKeepsLastKnownOrder() async {
        let seed = ActivityTypeOrderService(defaults: defaults, store: nil)
        seed.setOrder([b, a], for: caree1)
        let store = FakeStore()
        await store.failFetches(with: URLError(.notConnectedToInternet))
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)

        await service.refresh(careeID: caree1)

        XCTAssertEqual(service.order(for: caree1), [b, a])
    }

    func testRefreshIsSkippedWhileThatCareesSaveIsPending() async {
        let store = FakeStore(remote: [caree1: [a, b, c]])
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .milliseconds(200))

        service.setOrder([c, b, a], for: caree1)
        await service.refresh(careeID: caree1)

        XCTAssertEqual(service.order(for: caree1), [c, b, a])
        let fetches = await store.fetchCount
        XCTAssertEqual(fetches, 0)
    }

    func testLocalChangeDuringFetchWinsOverFetchedValue() async {
        let store = FakeStore(remote: [caree1: [a, b, c]])
        let service = ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        await store.holdNextFetch()

        let refresh = Task { await service.refresh(careeID: caree1) }
        for _ in 0 ..< 100 where await store.fetchCount == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        service.setOrder([c, b, a], for: caree1) // user drags while the fetch is in flight
        await store.releaseFetch()
        await refresh.value

        XCTAssertEqual(service.order(for: caree1), [c, b, a])
    }

    func testRecordNameIsPerCareeUnderTheExistingRecordType() {
        XCTAssertEqual(ActivityTypeOrderService.recordType, "CD_UserSettings")
        XCTAssertEqual(
            ActivityTypeOrderService.recordName(for: caree1),
            "CD_UserSettings/activityTypeOrder/\(caree1.uuidString)"
        )
        XCTAssertEqual(ActivityTypeOrderService.valueField, "CD_value")
    }
}
