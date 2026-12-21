@testable import CareKeeper
import XCTest

/// A drag of activity types: a shared caree's new order is the user's personal order; an owned
/// caree's is saved to the shared `listOrder` as before.
@MainActor
final class ActivityTypeOrderSaverTests: XCTestCase {
    private var personalSaves: [[UUID]] = []
    private var ownedSaves: [(name: String, order: Int)] = []

    private func makeSaver(
        failOn failingName: String? = nil,
        cancelAfter cancellingName: String? = nil
    ) -> ActivityTypeOrderSaver {
        ActivityTypeOrderSaver(
            savePersonal: { [unowned self] ids in
                personalSaves.append(ids)
            },
            saveOwned: { [unowned self] type, order in
                if type.name == failingName { throw AppError.saveFailed("boom") }
                ownedSaves.append((type.name, order))
                if type.name == cancellingName { withUnsafeCurrentTask { $0?.cancel() } }
            }
        )
    }

    /// Types as displayed, with owner `listOrder` values 10, 11, 12...
    private func types(_ names: String...) -> [CareKeeper.ActivityType] {
        names.enumerated().map { index, name in
            let type = CareKeeper.ActivityType(name: name)
            type.listOrder = 10 + index
            return type
        }
    }

    // MARK: Shared caree

    func testSharedDragSavesThePersonalOrder() {
        let shown = types("Feed", "Nap", "Walk")
        let updates = makeSaver().applyMove(shown, fromOffsets: [2], toOffset: 0, isShared: true)

        XCTAssertEqual(personalSaves, [[shown[2].id, shown[0].id, shown[1].id]])
        XCTAssertTrue(updates.isEmpty, "nothing is left to save to the shared records")
    }

    func testSharedDragLeavesListOrderUntouched() {
        let shown = types("Feed", "Nap", "Walk")
        _ = makeSaver().applyMove(shown, fromOffsets: [2], toOffset: 0, isShared: true)

        XCTAssertEqual(shown.map(\.listOrder), [10, 11, 12], "the owner's order must not change")
    }

    func testSharedDragMakesNoOwnedSave() async throws {
        let saver = makeSaver()
        let updates = saver.applyMove(types("Feed", "Nap"), fromOffsets: [1], toOffset: 0, isShared: true)
        _ = try await saver.saveOwnedOrder(updates)

        XCTAssertTrue(ownedSaves.isEmpty)
    }

    // MARK: Owned caree

    func testOwnedDragSetsListOrderAtOnceAndReturnsTheUpdates() {
        let shown = types("Feed", "Nap", "Walk")
        let updates = makeSaver().applyMove(shown, fromOffsets: [2], toOffset: 0, isShared: false)

        XCTAssertEqual(shown.map(\.listOrder), [1, 2, 0])
        XCTAssertEqual(updates.map(\.0.name), ["Walk", "Feed", "Nap"])
        XCTAssertEqual(updates.map(\.1), [0, 1, 2])
        XCTAssertTrue(personalSaves.isEmpty, "an owner's drag sets the shared order, not a personal one")
    }

    func testOwnedSaveWritesEachTypeInOrder() async throws {
        let saver = makeSaver()
        let updates = saver.applyMove(types("Feed", "Nap"), fromOffsets: [1], toOffset: 0, isShared: false)
        let finished = try await saver.saveOwnedOrder(updates)

        XCTAssertTrue(finished)
        XCTAssertEqual(ownedSaves.map(\.name), ["Nap", "Feed"])
        XCTAssertEqual(ownedSaves.map(\.order), [0, 1])
    }

    func testOwnedSaveStopsWhenCancelledAndReportsUnfinished() async throws {
        let saver = makeSaver(cancelAfter: "Feed")
        let updates = saver.applyMove(types("Feed", "Nap", "Walk"), fromOffsets: [], toOffset: 0, isShared: false)
        let finished = try await saver.saveOwnedOrder(updates)

        XCTAssertFalse(finished)
        XCTAssertEqual(ownedSaves.map(\.name), ["Feed"], "a newer drag replaces the rest")
    }

    func testOwnedSaveStopsAndThrowsOnFailure() async {
        let saver = makeSaver(failOn: "Nap")
        let updates = saver.applyMove(types("Feed", "Nap", "Walk"), fromOffsets: [], toOffset: 0, isShared: false)
        do {
            _ = try await saver.saveOwnedOrder(updates)
            XCTFail("expected the save to throw")
        } catch {
            XCTAssertEqual(ownedSaves.map(\.name), ["Feed"])
        }
    }
}
