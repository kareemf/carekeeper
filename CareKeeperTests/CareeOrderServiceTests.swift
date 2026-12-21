import XCTest

@MainActor
final class CareeOrderServiceTests: XCTestCase {
    /// In-memory stand-in for the CloudKit record. `fetchGate` lets a test hold a fetch open.
    private actor FakeStore: CareeOrderStore {
        var remote: [UUID]?
        var fetchError: Error?
        var saves: [[UUID]] = []
        var fetchCount = 0
        private var gate: CheckedContinuation<Void, Never>?
        private var holdFetch = false

        init(remote: [UUID]? = nil) {
            self.remote = remote
        }

        func setRemote(_ ids: [UUID]?) {
            remote = ids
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

        func fetchOrder() async throws -> [UUID]? {
            fetchCount += 1
            if holdFetch {
                holdFetch = false
                await withCheckedContinuation { gate = $0 }
            }
            if let fetchError { throw fetchError }
            return remote
        }

        func saveOrder(_ ids: [UUID]) async throws {
            saves.append(ids)
            remote = ids
        }
    }

    private var defaults: UserDefaults!
    private var suiteName: String!
    private let a = UUID(), b = UUID(), c = UUID()

    override func setUp() {
        super.setUp()
        suiteName = "CareeOrderServiceTests.\(UUID().uuidString)"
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

    func testStartsEmptyWithNoLocalCopy() {
        let service = CareeOrderService(defaults: defaults, store: nil)
        XCTAssertEqual(service.order, [])
    }

    func testLocalCopySurvivesRelaunch() {
        let first = CareeOrderService(defaults: defaults, store: nil)
        first.setOrder([b, a, c])

        let second = CareeOrderService(defaults: defaults, store: nil)
        XCTAssertEqual(second.order, [b, a, c])
    }

    func testLaunchDoesNotWriteToCloudKit() async {
        defaults.set([b, a].map(\.uuidString), forKey: CareeOrderService.defaultsKey)
        let store = FakeStore(remote: [a, b])

        _ = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        try? await Task.sleep(for: .milliseconds(100))

        let saves = await store.saves
        XCTAssertEqual(saves, [], "A stale local copy must not overwrite CloudKit at launch")
    }

    func testSetOrderSavesToStore() async {
        let store = FakeStore()
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)

        service.setOrder([c, b, a])
        await waitForSaves(store, count: 1)

        let saves = await store.saves
        XCTAssertEqual(saves, [[c, b, a]])
    }

    func testRapidChangesCoalesceIntoLatestSave() async {
        let store = FakeStore()
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .milliseconds(50))

        service.setOrder([a, b, c])
        service.setOrder([b, a, c])
        service.setOrder([c, b, a])
        await waitForSaves(store, count: 1)
        try? await Task.sleep(for: .milliseconds(100))

        let saves = await store.saves
        XCTAssertEqual(saves, [[c, b, a]])
    }

    func testSettingTheSameOrderDoesNotSave() async {
        let store = FakeStore()
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        service.setOrder([a, b])
        await waitForSaves(store, count: 1)

        service.setOrder([a, b])
        try? await Task.sleep(for: .milliseconds(100))

        let saves = await store.saves
        XCTAssertEqual(saves.count, 1)
    }

    func testRefreshAppliesRemoteOrderWithoutWritingBack() async {
        let store = FakeStore(remote: [c, a, b])
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)

        await service.refresh()
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(service.order, [c, a, b])
        XCTAssertEqual(defaults.stringArray(forKey: CareeOrderService.defaultsKey), [c, a, b].map(\.uuidString))
        let saves = await store.saves
        XCTAssertEqual(saves, [])
    }

    func testRefreshWithNoRemoteRecordKeepsLocalOrder() async {
        let store = FakeStore(remote: nil)
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        service.setOrder([b, a])
        await waitForSaves(store, count: 1)
        await store.setRemote(nil)

        await service.refresh()

        XCTAssertEqual(service.order, [b, a])
    }

    func testRefreshFailureKeepsLastKnownOrder() async {
        let store = FakeStore()
        await store.failFetches(with: URLError(.notConnectedToInternet))
        defaults.set([b, a].map(\.uuidString), forKey: CareeOrderService.defaultsKey)
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)

        await service.refresh()

        XCTAssertEqual(service.order, [b, a])
    }

    func testLocalChangeDuringFetchWinsOverFetchedValue() async {
        let store = FakeStore(remote: [a, b, c])
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        await store.holdNextFetch()

        let refresh = Task { await service.refresh() }
        for _ in 0 ..< 100 where await store.fetchCount == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        service.setOrder([c, b, a]) // user drags while the fetch is in flight
        await store.releaseFetch()
        await refresh.value

        XCTAssertEqual(service.order, [c, b, a])
    }

    func testRemoveDropsIDsAndSaves() async {
        let store = FakeStore()
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        service.setOrder([a, b, c])
        await waitForSaves(store, count: 1)

        service.remove([b])
        await waitForSaves(store, count: 2)

        XCTAssertEqual(service.order, [a, c])
        let saves = await store.saves
        XCTAssertEqual(saves.last, [a, c])
    }

    func testRemovingUnknownIDDoesNotSave() async {
        let store = FakeStore()
        let service = CareeOrderService(defaults: defaults, store: store, saveDelay: .zero)
        service.setOrder([a])
        await waitForSaves(store, count: 1)

        service.remove([c])
        try? await Task.sleep(for: .milliseconds(100))

        let saves = await store.saves
        XCTAssertEqual(saves.count, 1)
    }

    func testEncodingRoundTripsAndSkipsInvalidEntries() {
        let encoded = CareeOrderService.encode([a, b])
        XCTAssertEqual(CareeOrderService.decode(encoded), [a, b])
        XCTAssertEqual(CareeOrderService.decode("[\"\(a.uuidString)\",\"not-a-uuid\"]"), [a])
        XCTAssertNil(CareeOrderService.decode("not json"))
    }
}
