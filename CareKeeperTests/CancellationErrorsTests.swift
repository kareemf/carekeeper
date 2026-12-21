@testable import CareKeeper
import CloudKit
import XCTest

final class CancellationErrorsTests: XCTestCase {
    func testSwiftCancellationErrorIsCancellation() {
        XCTAssertTrue(CancellationErrors.isCancellation(CancellationError()))
    }

    func testCloudKitOperationCancelledIsCancellation() {
        XCTAssertTrue(CancellationErrors.isCancellation(CKError(.operationCancelled)))
    }

    func testCloudKitOperationCancelledAsNSErrorIsCancellation() {
        let error = NSError(domain: CKError.errorDomain, code: CKError.Code.operationCancelled.rawValue)
        XCTAssertTrue(CancellationErrors.isCancellation(error))
    }

    func testURLCancelledIsCancellation() {
        XCTAssertTrue(CancellationErrors.isCancellation(URLError(.cancelled)))
    }

    func testUnderlyingCancellationIsCancellation() {
        let wrapped = NSError(
            domain: "Wrapper",
            code: 1,
            userInfo: [NSUnderlyingErrorKey: CKError(.operationCancelled)]
        )
        XCTAssertTrue(CancellationErrors.isCancellation(wrapped))
    }

    func testOtherCloudKitErrorsAreNotCancellation() {
        XCTAssertFalse(CancellationErrors.isCancellation(CKError(.networkFailure)))
        XCTAssertFalse(CancellationErrors.isCancellation(CKError(.serverRecordChanged)))
        XCTAssertFalse(CancellationErrors.isCancellation(CKError(.notAuthenticated)))
    }

    func testAppErrorsAreNotCancellation() {
        XCTAssertFalse(CancellationErrors.isCancellation(AppError.saveFailed("Operation was cancelled")))
    }

    func testOtherURLErrorsAreNotCancellation() {
        XCTAssertFalse(CancellationErrors.isCancellation(URLError(.timedOut)))
    }
}
