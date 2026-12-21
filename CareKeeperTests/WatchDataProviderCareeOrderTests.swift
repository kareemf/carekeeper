@testable import CareKeeper
import XCTest

/// The watch shows carees in the user's personal order (read only; the phone writes it).
@MainActor
final class WatchDataProviderCareeOrderTests: XCTestCase {
    private actor FixedStore: CareeOrderStore {
        let remote: [UUID]?
        let error: Error?

        init(remote: [UUID]? = nil, error: Error? = nil) {
            self.remote = remote
            self.error = error
        }

        func fetchOrder() async throws -> [UUID]? {
            if let error { throw error }
            return remote
        }

        func saveOrder(_ ids: [UUID]) async throws {
            XCTFail("The watch must never write the personal order")
        }
    }

    private var suites: [String] = []

    override func tearDown() {
        for name in suites {
            UserDefaults().removePersistentDomain(forName: name)
        }
        suites = []
        super.tearDown()
    }

    private func makeDefaults() -> UserDefaults {
        let name = "WatchDataProviderCareeOrderTests.\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    private let alpha = CareeSnapshot(
        id: UUID(),
        name: "Alpha",
        imageData: Data([1]),
        isShared: false,
        listOrder: 0,
        dateCreated: Date()
    )
    private let bravo = CareeSnapshot(
        id: UUID(),
        name: "Bravo",
        imageData: Data([1]),
        isShared: false,
        listOrder: 1,
        dateCreated: Date()
    )
    private let charlie = CareeSnapshot(
        id: UUID(),
        name: "Charlie",
        imageData: Data([1]),
        isShared: true,
        listOrder: 0,
        dateCreated: Date()
    )

    /// Service default order: owned by listOrder, then shared.
    private var fetched: [CareeSnapshot] { [alpha, bravo, charlie] }

    private func makeProvider(
        order: [UUID],
        store: CareeOrderStore? = nil,
        cache: WatchCacheService? = nil
    ) -> WatchDataProvider {
        let selective = MockSelectiveCloudKitService()
        selective.allCarees = fetched
        let orderDefaults = makeDefaults()
        orderDefaults.set(order.map(\.uuidString), forKey: CareeOrderService.defaultsKey)
        let careeOrder = CareeOrderService(defaults: orderDefaults, store: store, saveDelay: .zero)
        return WatchDataProvider(
            cacheService: cache ?? WatchCacheService(userDefaults: makeDefaults()),
            selectiveService: selective,
            reminderMetadataStore: MockReminderMetadataStore(),
            careeOrder: careeOrder
        )
    }

    private func names(_ carees: [CareeSnapshot]) -> [String] {
        carees.map(\.name)
    }

    /// loadCarees runs its work in a task; wait for the provider to settle.
    private func load(_ provider: WatchDataProvider) async {
        provider.carees = []
        await provider.loadCarees(force: true)
        for _ in 0 ..< 300 {
            if provider.carees.count == 3, !provider.isRefreshingCarees { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        // Allow the order refresh at the end of loadCarees to finish.
        try? await Task.sleep(for: .milliseconds(50))
    }

    func testNoPersonalOrderKeepsFetchedOrder() async {
        let provider = makeProvider(order: [])
        await load(provider)
        XCTAssertEqual(names(provider.carees), ["Alpha", "Bravo", "Charlie"])
    }

    func testPersonalOrderIsApplied() async {
        let provider = makeProvider(order: [charlie.id, alpha.id])
        await load(provider)
        XCTAssertEqual(names(provider.carees), ["Charlie", "Alpha", "Bravo"])
    }

    func testCareeMissingFromOrderIsNeverDropped() async {
        let provider = makeProvider(order: [UUID(), UUID()])
        await load(provider)
        XCTAssertEqual(names(provider.carees), ["Alpha", "Bravo", "Charlie"], "Every caree must still be shown")
    }

    func testOrderFetchedAtEndOfLoadIsApplied() async {
        let store = FixedStore(remote: [bravo.id, charlie.id, alpha.id])
        let provider = makeProvider(order: [], store: store)
        await load(provider)
        XCTAssertEqual(names(provider.carees), ["Bravo", "Charlie", "Alpha"])
    }

    func testFailedOrderFetchKeepsLastKnownOrder() async {
        let store = FixedStore(error: URLError(.notConnectedToInternet))
        let provider = makeProvider(order: [charlie.id, bravo.id, alpha.id], store: store)
        await load(provider)
        XCTAssertEqual(names(provider.carees), ["Charlie", "Bravo", "Alpha"])
    }

    func testCacheIsSavedInPersonalOrderForColdStart() async throws {
        let cache = WatchCacheService(userDefaults: makeDefaults())
        try XCTSkipUnless(cache.isAppGroupAvailable, "App group container unavailable in this test host")
        let provider = makeProvider(order: [charlie.id, bravo.id], cache: cache)
        await load(provider)
        XCTAssertEqual(names(cache.loadCarees()), ["Charlie", "Bravo", "Alpha"])
    }
}
