@testable import CareKeeper
import XCTest

/// The watch shows a shared caree's activity types in the user's personal order (read only;
/// the phone writes it). Owned carees keep the owner's order and never touch the store.
@MainActor
final class WatchDataProviderActivityTypeOrderTests: XCTestCase {
    /// Read-only stand-in for the per-caree CloudKit records; can hold one fetch open.
    private actor FixedStore: ActivityTypeOrderStore {
        var remote: [UUID: [UUID]]
        var fetchedCareeIDs: [UUID] = []
        private var holdFetch = false
        private var gate: CheckedContinuation<Void, Never>?

        init(remote: [UUID: [UUID]] = [:]) {
            self.remote = remote
        }

        func holdNextFetch() {
            holdFetch = true
        }

        func releaseFetch() {
            gate?.resume()
            gate = nil
        }

        func fetchOrder(careeID: UUID) async throws -> [UUID]? {
            fetchedCareeIDs.append(careeID)
            if holdFetch {
                holdFetch = false
                await withCheckedContinuation { gate = $0 }
            }
            return remote[careeID]
        }

        func saveOrder(_ ids: [UUID], careeID: UUID) async throws {
            XCTFail("The watch must never write the personal activity type order")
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
        let name = "WatchDataProviderActivityTypeOrderTests.\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    private let alpha = CareeSnapshot(
        id: UUID(), name: "Alpha", imageData: Data([1]), isShared: false, listOrder: 0, dateCreated: Date()
    )
    private let charlie = CareeSnapshot(
        id: UUID(), name: "Charlie", imageData: Data([1]), isShared: true, listOrder: 0, dateCreated: Date()
    )

    private lazy var feed = ActivityTypeSnapshot(name: "Feed", listOrder: 0, careeID: alpha.id)
    private lazy var nap = ActivityTypeSnapshot(name: "Nap", listOrder: 1, careeID: alpha.id)
    private lazy var meds = ActivityTypeSnapshot(name: "Meds", listOrder: 0, careeID: charlie.id)
    private lazy var bath = ActivityTypeSnapshot(name: "Bath", listOrder: 1, careeID: charlie.id)

    /// A personal order service whose local copy holds `local`.
    private func makeOrder(local: [UUID: [UUID]], store: ActivityTypeOrderStore?) -> ActivityTypeOrderService {
        let defaults = makeDefaults()
        let seed = ActivityTypeOrderService(defaults: defaults, store: nil)
        for (careeID, ids) in local {
            seed.setOrder(ids, for: careeID)
        }
        return ActivityTypeOrderService(defaults: defaults, store: store, saveDelay: .zero)
    }

    private func makeProvider(
        local: [UUID: [UUID]] = [:],
        store: FixedStore = FixedStore(),
        cache: WatchCacheService? = nil
    ) -> WatchDataProvider {
        let selective = MockSelectiveCloudKitService()
        selective.activityTypesByCaree = [alpha.id: [feed, nap], charlie.id: [meds, bath]] // owner's order
        let provider = WatchDataProvider(
            cacheService: cache ?? WatchCacheService(userDefaults: makeDefaults()),
            selectiveService: selective,
            reminderMetadataStore: MockReminderMetadataStore(),
            activityTypeOrder: makeOrder(local: local, store: store)
        )
        provider.carees = [alpha, charlie]
        return provider
    }

    private func names(_ provider: WatchDataProvider, _ caree: CareeSnapshot) -> [String]? {
        provider.activityTypesByCaree[caree.id]?.map(\.name)
    }

    func testSharedCareeWithoutPersonalOrderKeepsTheOwnersOrder() async {
        let provider = makeProvider()
        await provider.loadActivityTypes(for: charlie.id, force: true)
        XCTAssertEqual(names(provider, charlie), ["Meds", "Bath"])
    }

    func testSharedCareeShowsThePersonalOrder() async {
        let provider = makeProvider(local: [charlie.id: [bath.id, meds.id]])
        await provider.loadActivityTypes(for: charlie.id, force: true)
        XCTAssertEqual(names(provider, charlie), ["Bath", "Meds"])
    }

    func testTypesMissingFromThePersonalOrderAreNeverDropped() async {
        let provider = makeProvider(local: [charlie.id: [UUID()]])
        await provider.loadActivityTypes(for: charlie.id, force: true)
        XCTAssertEqual(names(provider, charlie), ["Meds", "Bath"])
    }

    func testOrderFetchedAfterTheLoadIsApplied() async {
        let store = FixedStore(remote: [charlie.id: [bath.id, meds.id]])
        let provider = makeProvider(store: store)
        await provider.loadActivityTypes(for: charlie.id, force: true)
        XCTAssertEqual(names(provider, charlie), ["Bath", "Meds"])
    }

    func testOwnedCareeIgnoresAnyPersonalOrderAndNeverFetchesIt() async {
        let store = FixedStore(remote: [alpha.id: [nap.id, feed.id]])
        let provider = makeProvider(local: [alpha.id: [nap.id, feed.id]], store: store)
        await provider.loadActivityTypes(for: alpha.id, force: true)

        XCTAssertEqual(names(provider, alpha), ["Feed", "Nap"])
        let fetched = await store.fetchedCareeIDs
        XCTAssertFalse(fetched.contains(alpha.id), "owned carees must not read the personal order")
    }

    func testThrottledReloadStillShowsThePersonalOrder() async {
        let provider = makeProvider(local: [charlie.id: [bath.id, meds.id]])
        await provider.loadActivityTypes(for: charlie.id, force: true)
        await provider.loadActivityTypes(for: charlie.id) // throttled: returns early
        XCTAssertEqual(names(provider, charlie), ["Bath", "Meds"])
    }

    func testOrderRefreshFinishingAfterTheCacheWasClearedDoesNotRepopulate() async {
        let store = FixedStore(remote: [charlie.id: [bath.id, meds.id]])
        await store.holdNextFetch()
        let provider = makeProvider(store: store)

        let load = Task { await provider.loadActivityTypes(for: charlie.id, force: true) }
        for _ in 0 ..< 200 where await store.fetchedCareeIDs.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        provider.clearUnusedCache(except: nil) // user left the caree while the fetch was open
        await store.releaseFetch()
        await load.value

        XCTAssertNil(provider.activityTypesByCaree[charlie.id])
    }

    func testCacheKeepsTheOwnersOrder() async throws {
        let cache = WatchCacheService(userDefaults: makeDefaults())
        try XCTSkipUnless(cache.isAppGroupAvailable, "App group container unavailable in this test host")
        let provider = makeProvider(local: [charlie.id: [bath.id, meds.id]], cache: cache)
        await provider.loadActivityTypes(for: charlie.id, force: true)

        XCTAssertEqual(names(provider, charlie), ["Bath", "Meds"])
        XCTAssertEqual(cache.loadActivityTypes(for: charlie.id).map(\.name), ["Meds", "Bath"])
    }

    func testLaunchPreloadFromCacheShowsThePersonalOrder() throws {
        let cache = WatchCacheService(userDefaults: makeDefaults())
        try XCTSkipUnless(cache.isAppGroupAvailable, "App group container unavailable in this test host")
        cache.saveCarees([alpha, charlie])
        cache.saveActivityTypes([meds, bath], for: charlie.id)
        cache.saveActivityTypes([feed, nap], for: alpha.id)

        let provider = WatchDataProvider(
            cacheService: cache,
            selectiveService: MockSelectiveCloudKitService(),
            reminderMetadataStore: MockReminderMetadataStore(),
            activityTypeOrder: makeOrder(
                local: [charlie.id: [bath.id, meds.id], alpha.id: [nap.id, feed.id]],
                store: nil
            )
        )

        XCTAssertEqual(names(provider, charlie), ["Bath", "Meds"])
        XCTAssertEqual(names(provider, alpha), ["Feed", "Nap"], "owned carees keep the owner's order")
    }
}
