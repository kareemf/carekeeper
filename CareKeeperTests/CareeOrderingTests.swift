import XCTest

/// Pure ordering and move rules for the personal caree order.
final class CareeOrderingTests: XCTestCase {
    private struct Item: Equatable, Identifiable {
        let id: UUID
        let name: String
    }

    private let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()

    private func items(_ ids: [UUID]) -> [Item] {
        ids.map { Item(id: $0, name: name(of: $0)) }
    }

    private func name(of id: UUID) -> String {
        [a: "a", b: "b", c: "c", d: "d", e: "e"][id] ?? "?"
    }

    private func names(_ ids: [UUID]) -> String {
        ids.map(name(of:)).joined()
    }

    private func names(_ items: [Item]) -> String {
        items.map(\.name).joined()
    }

    // MARK: - Displayed order

    func testEmptyPersonalOrderKeepsDefaultOrder() {
        let result = CareeOrdering.ordered(items([a, b, c]), by: [], id: \.id)
        XCTAssertEqual(names(result), "abc", "A user who never reordered sees today's list")
    }

    func testPersonalOrderAppliedAndUnplacedAppendedInDefaultOrder() {
        let result = CareeOrdering.ordered(items([a, b, c, d]), by: [c, a], id: \.id)
        XCTAssertEqual(names(result), "cabd")
    }

    func testIDsNotLoadedAreSkipped() {
        // Identifiable overload (no id: argument), as the views and the watch call it.
        let result = CareeOrdering.ordered(items([a, b]), by: [e, b, d, a])
        XCTAssertEqual(names(result), "ba")
    }

    func testNewCareeAppearsAtTheEnd() {
        let result = CareeOrdering.ordered(items([a, b, c, e]), by: [c, b, a], id: \.id)
        XCTAssertEqual(names(result), "cbae")
    }

    func testEveryItemIsReturnedExactlyOnce() {
        // Duplicate IDs in the stored order, and a duplicate loaded item, must not drop or repeat carees.
        let loaded = items([a, b, c]) + [Item(id: a, name: "a2")]
        let result = CareeOrdering.ordered(loaded, by: [b, a, b, a, a], id: \.id)
        XCTAssertEqual(result.count, loaded.count)
        XCTAssertEqual(Set(result.map(\.name)), Set(loaded.map(\.name)))
        XCTAssertEqual(names(result), "baa2c")
    }

    func testEmptyLoadedListReturnsEmpty() {
        XCTAssertEqual(CareeOrdering.ordered([Item](), by: [a, b], id: \.id), [])
    }

    // MARK: - Offset move (same semantics as SwiftUI's move(fromOffsets:toOffset:))

    func testMoveFirstDown() {
        XCTAssertEqual(names(CareeOrdering.move([a, b, c, d], fromOffsets: [0], toOffset: 3)), "bcad")
    }

    func testMoveLastToTop() {
        XCTAssertEqual(names(CareeOrdering.move([a, b, c, d], fromOffsets: [3], toOffset: 0)), "dabc")
    }

    func testMoveToEnd() {
        XCTAssertEqual(names(CareeOrdering.move([a, b, c, d], fromOffsets: [1], toOffset: 4)), "acdb")
    }

    func testMoveSeveral() {
        XCTAssertEqual(names(CareeOrdering.move([a, b, c, d], fromOffsets: [0, 2], toOffset: 4)), "bdac")
    }

    func testMoveOntoItselfIsNoChange() {
        XCTAssertEqual(names(CareeOrdering.move([a, b, c], fromOffsets: [1], toOffset: 1)), "abc")
        XCTAssertEqual(names(CareeOrdering.move([a, b, c], fromOffsets: [1], toOffset: 2)), "abc")
    }

    func testMoveIgnoresOutOfRangeOffsets() {
        XCTAssertEqual(names(CareeOrdering.move([a, b, c], fromOffsets: [7], toOffset: 0)), "abc")
        XCTAssertEqual(names(CareeOrdering.move([a, b, c], fromOffsets: [0], toOffset: 9)), "bca")
    }

    // MARK: - New personal order after a drag

    func testMoveWithEverythingLoaded() {
        let result = CareeOrdering.personalOrder(
            afterMoving: [0], to: 3, displayed: [a, b, c], current: [a, b, c]
        )
        XCTAssertEqual(names(result), "bca")
    }

    func testFirstMoveWithNoStoredOrderStoresWholeDisplayedList() {
        let result = CareeOrdering.personalOrder(
            afterMoving: [2], to: 0, displayed: [a, b, c], current: []
        )
        XCTAssertEqual(names(result), "cab")
    }

    func testUnloadedIDStaysAnchoredAfterItsPredecessor() {
        // Stored order a, d, b, c — d (a shared caree) has not loaded yet; displayed is a, b, c.
        // Moving c to the top must keep d right after a, not drop it.
        let result = CareeOrdering.personalOrder(
            afterMoving: [2], to: 0, displayed: [a, b, c], current: [a, d, b, c]
        )
        XCTAssertEqual(names(result), "cadb")
    }

    func testUnloadedIDsAtTheHeadStayAtTheHead() {
        let result = CareeOrdering.personalOrder(
            afterMoving: [0], to: 2, displayed: [a, b], current: [d, e, a, b]
        )
        XCTAssertEqual(names(result), "deba")
    }

    func testMovedCareeCarriesItsAnchoredFollowers() {
        // d follows b in the stored order; when b moves, d keeps following b.
        let result = CareeOrdering.personalOrder(
            afterMoving: [1], to: 0, displayed: [a, b, c], current: [a, b, d, c]
        )
        XCTAssertEqual(names(result), "bdac")
    }

    func testDisplayedCareeNotYetInStoredOrderIsPlacedWhereItIsDropped() {
        // e is new (not stored yet), shown last; the user drags it to the top.
        let result = CareeOrdering.personalOrder(
            afterMoving: [3], to: 0, displayed: [b, a, c, e], current: [b, a, c]
        )
        XCTAssertEqual(names(result), "ebac")
    }

    func testNoUnloadedIDIsEverDropped() {
        let current = [d, a, e, b, c]
        let result = CareeOrdering.personalOrder(
            afterMoving: [0, 2], to: 1, displayed: [a, b, c], current: current
        )
        XCTAssertEqual(Set(result), Set(current))
        XCTAssertEqual(result.count, current.count)
    }

    // MARK: - Removal

    func testRemovingDropsOnlyTheGivenIDs() {
        XCTAssertEqual(names(CareeOrdering.removing([b, e], from: [a, b, c, d])), "acd")
    }
}
