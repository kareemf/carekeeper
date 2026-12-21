import Combine
import Foundation

/// Where a deep link (today, a tapped shared-activity notification) should take the user.
struct DeepLinkTarget: Equatable, Sendable {
    let careeID: UUID
    /// The activity to open inside the caree, or `nil` to stop at the caree.
    let activityID: UUID?
}

/// Holds a deep-link target until a view takes it.
///
/// A notification tap can arrive before any view exists (cold launch), so the target is
/// held rather than broadcast. `take()` hands it out once and clears it: with several
/// windows observing the same router, only the first to take it navigates. A newer tap
/// replaces a target nobody has taken yet.
///
/// Lives in `Shared/` so the watch can reuse it later; it must stay free of UIKit.
@MainActor
final class DeepLinkRouter: ObservableObject {
    @Published private(set) var pendingTarget: DeepLinkTarget?

    /// Records a new target, replacing any that has not been taken.
    func open(_ target: DeepLinkTarget) {
        pendingTarget = target
    }

    /// Returns the pending target and clears it, or `nil` if there is none.
    func take() -> DeepLinkTarget? {
        guard let target = pendingTarget else { return nil }
        pendingTarget = nil
        return target
    }
}
