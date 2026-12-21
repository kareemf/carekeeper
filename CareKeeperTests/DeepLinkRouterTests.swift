import XCTest

@MainActor
final class DeepLinkRouterTests: XCTestCase {
    private let careeID = UUID()
    private let activityID = UUID()

    func testStartsWithNoPendingTarget() {
        let router = DeepLinkRouter()

        XCTAssertNil(router.pendingTarget)
        XCTAssertNil(router.take())
    }

    func testHoldsTargetUntilTaken() {
        let router = DeepLinkRouter()
        let target = DeepLinkTarget(careeID: careeID, activityID: activityID)

        router.open(target)

        XCTAssertEqual(router.pendingTarget, target)
        XCTAssertEqual(router.pendingTarget, target, "Reading the target must not consume it")
    }

    func testTakeReturnsTargetOnceThenNil() {
        let router = DeepLinkRouter()
        let target = DeepLinkTarget(careeID: careeID, activityID: activityID)
        router.open(target)

        XCTAssertEqual(router.take(), target)
        XCTAssertNil(router.take(), "A second take must find nothing, so only one window navigates")
        XCTAssertNil(router.pendingTarget)
    }

    func testNewerTapReplacesUntakenTarget() {
        let router = DeepLinkRouter()
        let first = DeepLinkTarget(careeID: careeID, activityID: activityID)
        let second = DeepLinkTarget(careeID: UUID(), activityID: UUID())

        router.open(first)
        router.open(second)

        XCTAssertEqual(router.take(), second)
        XCTAssertNil(router.take())
    }

    func testTargetWithoutActivityIsHeld() {
        let router = DeepLinkRouter()
        let target = DeepLinkTarget(careeID: careeID, activityID: nil)

        router.open(target)

        XCTAssertEqual(router.take(), target)
    }

    func testPublishesWhenTargetIsOpened() {
        let router = DeepLinkRouter()
        let target = DeepLinkTarget(careeID: careeID, activityID: activityID)
        var received: [DeepLinkTarget?] = []
        let cancellable = router.$pendingTarget.dropFirst().sink { received.append($0) }

        router.open(target)
        _ = router.take()

        XCTAssertEqual(received, [target, nil])
        cancellable.cancel()
    }

    func testTakeOnEmptyRouterDoesNotPublish() {
        let router = DeepLinkRouter()
        var publishCount = 0
        let cancellable = router.$pendingTarget.dropFirst().sink { _ in publishCount += 1 }

        _ = router.take()

        XCTAssertEqual(publishCount, 0)
        cancellable.cancel()
    }
}
