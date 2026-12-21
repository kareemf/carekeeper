import CloudKit
import Foundation

/// Recognizes errors that mean "this work was cancelled on purpose", so they are not shown
/// to the user as failures.
///
/// A cancelled CloudKit save surfaces in different shapes depending on where the cancel
/// lands: Swift's `CancellationError` (for example from a retry's `Task.sleep`), CloudKit's
/// `operationCancelled`, or a cancelled URL load, possibly wrapped as an underlying error.
enum CancellationErrors {
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }

        let nsError = error as NSError
        if nsError.domain == CKError.errorDomain, nsError.code == CKError.Code.operationCancelled.rawValue {
            return true
        }
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return true
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            return isCancellation(underlying)
        }
        return false
    }
}
