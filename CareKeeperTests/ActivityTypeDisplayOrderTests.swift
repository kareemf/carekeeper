@testable import CareKeeper
import XCTest

/// Which activity type order a screen shows: the owner's order, with a participant's personal
/// order applied on shared carees only.
final class ActivityTypeDisplayOrderTests: XCTestCase {
    private struct Item: Equatable {
        let id: UUID
        let name: String
    }

    private let feed = Item(id: UUID(), name: "Feed")
    private let nap = Item(id: UUID(), name: "Nap")
    private let walk = Item(id: UUID(), name: "Walk")

    private func names(_ items: [Item]) -> [String] {
        items.map(\.name)
    }

    func testOwnedCareeIgnoresAnyPersonalOrder() {
        let shown = ActivityTypeDisplayOrder.displayed(
            [feed, nap, walk], isShared: false, personal: [walk.id, feed.id], id: \.id
        )
        XCTAssertEqual(names(shown), ["Feed", "Nap", "Walk"])
    }

    func testSharedCareeWithoutPersonalOrderShowsTheOwnersOrder() {
        let shown = ActivityTypeDisplayOrder.displayed([feed, nap, walk], isShared: true, personal: [], id: \.id)
        XCTAssertEqual(names(shown), ["Feed", "Nap", "Walk"])
    }

    func testSharedCareeShowsThePersonalOrder() {
        let shown = ActivityTypeDisplayOrder.displayed(
            [feed, nap, walk], isShared: true, personal: [walk.id, feed.id, nap.id], id: \.id
        )
        XCTAssertEqual(names(shown), ["Walk", "Feed", "Nap"])
    }

    func testTypesMissingFromThePersonalOrderFollowItInTheOwnersOrder() {
        let shown = ActivityTypeDisplayOrder.displayed(
            [feed, nap, walk], isShared: true, personal: [walk.id], id: \.id
        )
        XCTAssertEqual(names(shown), ["Walk", "Feed", "Nap"])
    }

    func testDeletedTypesInThePersonalOrderAreIgnored() {
        let shown = ActivityTypeDisplayOrder.displayed(
            [feed, nap], isShared: true, personal: [UUID(), nap.id, feed.id], id: \.id
        )
        XCTAssertEqual(names(shown), ["Nap", "Feed"])
    }
}
