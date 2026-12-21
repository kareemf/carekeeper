@testable import CareKeeper
import XCTest

/// Saving a new activity-type order picks the save path that matches the caree.
@MainActor
final class ActivityTypeOrderSaverTests: XCTestCase {
    private var ownedSaves: [(name: String, order: Int)] = []
    private var sharedSaves: [(name: String, order: Int)] = []

    private func makeSaver(
        failOn failingName: String? = nil,
        cancelAfter cancellingName: String? = nil
    ) -> ActivityTypeOrderSaver {
        ActivityTypeOrderSaver(
            saveOwned: { [unowned self] type, order in
                if type.name == failingName { throw AppError.saveFailed("boom") }
                ownedSaves.append((type.name, order))
                if type.name == cancellingName { withUnsafeCurrentTask { $0?.cancel() } }
            },
            saveShared: { [unowned self] type in
                if type.name == failingName { throw AppError.saveFailed("boom") }
                sharedSaves.append((type.name, type.listOrder))
                if type.name == cancellingName { withUnsafeCurrentTask { $0?.cancel() } }
            }
        )
    }

    private func types(_ names: String...) -> [CareKeeper.ActivityType] {
        names.enumerated().map { index, name in
            let type = CareKeeper.ActivityType(name: name)
            type.listOrder = 10 + index
            return type
        }
    }

    private func caree(shared: Bool) -> CareKeeper.Caree {
        let caree = CareKeeper.Caree(name: "Caree")
        caree.isShared = shared
        return caree
    }

    func testSharedCareeSavesThroughTheSharedPath() async throws {
        let feed = types("Feed", "Nap")
        let finished = try await makeSaver().save([(feed[1], 0), (feed[0], 1)], caree: caree(shared: true))

        XCTAssertTrue(finished)
        XCTAssertTrue(ownedSaves.isEmpty, "a shared caree must not use the owned-only save")
        XCTAssertEqual(sharedSaves.map(\.name), ["Nap", "Feed"])
        XCTAssertEqual(sharedSaves.map(\.order), [0, 1], "the shared save reads the new order from the type")
    }

    func testOwnedCareeSavesOnlyTheOrderThroughTheOwnedPath() async throws {
        let feed = types("Feed", "Nap")
        let finished = try await makeSaver().save([(feed[1], 0), (feed[0], 1)], caree: caree(shared: false))

        XCTAssertTrue(finished)
        XCTAssertTrue(sharedSaves.isEmpty)
        XCTAssertEqual(ownedSaves.map(\.name), ["Nap", "Feed"])
        XCTAssertEqual(ownedSaves.map(\.order), [0, 1])
    }

    func testSetsEachTypesListOrder() async throws {
        let feed = types("Feed", "Nap")
        _ = try await makeSaver().save([(feed[1], 0), (feed[0], 1)], caree: caree(shared: false))

        XCTAssertEqual(feed[1].listOrder, 0)
        XCTAssertEqual(feed[0].listOrder, 1)
    }

    func testStopsWhenCancelledAndReportsUnfinished() async throws {
        let feed = types("Feed", "Nap", "Walk")
        let saver = makeSaver(cancelAfter: "Feed")
        let finished = try await saver.save([(feed[0], 0), (feed[1], 1), (feed[2], 2)], caree: caree(shared: true))

        XCTAssertFalse(finished)
        XCTAssertEqual(sharedSaves.map(\.name), ["Feed"], "a newer drag replaces the rest")
    }

    func testAFailedSaveStopsAndThrows() async {
        let feed = types("Feed", "Nap", "Walk")
        do {
            _ = try await makeSaver(failOn: "Nap")
                .save([(feed[0], 0), (feed[1], 1), (feed[2], 2)], caree: caree(shared: true))
            XCTFail("expected the save to throw")
        } catch {
            XCTAssertEqual(sharedSaves.map(\.name), ["Feed"])
        }
    }
}
