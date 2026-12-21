@testable import CareKeeper
import XCTest

/// `DeepLinkTarget` exists twice here: Shared/Services compiles into this bundle as well as the
/// app. The resolver is app code, so these tests build the app's copy (`CareKeeper.DeepLinkTarget`).
@MainActor
final class DeepLinkActivityResolverTests: XCTestCase {
    private let careeID = UUID()
    private let activityID = UUID()

    /// Records which refreshes ran and lets a test decide when the activity "appears".
    private final class Spy {
        var cached: Set<UUID> = []
        var kind: DeepLinkActivityResolver.CareeKind = .owned
        var refreshes: [String] = []
        var appearOnRefresh: UUID?
    }

    private func makeResolver(_ spy: Spy) -> DeepLinkActivityResolver {
        DeepLinkActivityResolver(
            isActivityCached: { spy.cached.contains($0) },
            careeKind: { _ in spy.kind },
            refreshShared: {
                spy.refreshes.append("shared")
                if let id = spy.appearOnRefresh { spy.cached.insert(id) }
            },
            refreshOwned: {
                spy.refreshes.append("owned")
                if let id = spy.appearOnRefresh { spy.cached.insert(id) }
            }
        )
    }

    func testCachedActivityResolvesWithoutRefresh() async {
        let spy = Spy()
        spy.cached = [activityID]

        let result = await makeResolver(spy).resolve(CareKeeper.DeepLinkTarget(careeID: careeID, activityID: activityID))

        XCTAssertEqual(result, activityID)
        XCTAssertEqual(spy.refreshes, [])
    }

    func testTargetWithoutActivityResolvesToNilWithoutRefresh() async {
        let spy = Spy()

        let result = await makeResolver(spy).resolve(CareKeeper.DeepLinkTarget(careeID: careeID, activityID: nil))

        XCTAssertNil(result)
        XCTAssertEqual(spy.refreshes, [])
    }

    func testMissingActivityOnSharedCareeRefreshesSharedOnceThenResolves() async {
        let spy = Spy()
        spy.kind = .shared
        spy.appearOnRefresh = activityID

        let result = await makeResolver(spy).resolve(CareKeeper.DeepLinkTarget(careeID: careeID, activityID: activityID))

        XCTAssertEqual(result, activityID)
        XCTAssertEqual(spy.refreshes, ["shared"])
    }

    func testMissingActivityOnOwnedCareeRefreshesOwnedOnceThenResolves() async {
        let spy = Spy()
        spy.kind = .owned
        spy.appearOnRefresh = activityID

        let result = await makeResolver(spy).resolve(CareKeeper.DeepLinkTarget(careeID: careeID, activityID: activityID))

        XCTAssertEqual(result, activityID)
        XCTAssertEqual(spy.refreshes, ["owned"])
    }

    func testUnknownCareeRefreshesBoth() async {
        let spy = Spy()
        spy.kind = .unknown
        spy.appearOnRefresh = activityID

        let result = await makeResolver(spy).resolve(CareKeeper.DeepLinkTarget(careeID: careeID, activityID: activityID))

        XCTAssertEqual(result, activityID)
        XCTAssertEqual(spy.refreshes, ["shared", "owned"])
    }

    func testStillMissingAfterRefreshResolvesToNil() async {
        let spy = Spy()
        spy.kind = .shared

        let result = await makeResolver(spy).resolve(CareKeeper.DeepLinkTarget(careeID: careeID, activityID: activityID))

        XCTAssertNil(result, "A missing activity must leave the user on the caree detail")
        XCTAssertEqual(spy.refreshes, ["shared"], "Refresh exactly once")
    }
}
