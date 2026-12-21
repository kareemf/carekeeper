import Foundation

/// Decides whether a deep link's activity can be opened, refreshing the cache once if needed.
///
/// The activity sheet is only presented once the activity is confirmed in the cache, because
/// `ActivityDetailView`'s not-found state has no way out. A missing activity triggers one
/// refresh (shared or owned, by the caree it belongs to); if it is still missing, the caller
/// stays on the caree detail.
@MainActor
struct DeepLinkActivityResolver {
    enum CareeKind {
        case owned
        case shared
        /// Not in the cache yet (e.g. cold launch before the first load).
        case unknown
    }

    let isActivityCached: (UUID) -> Bool
    let careeKind: (UUID) -> CareeKind
    let refreshShared: () async -> Void
    let refreshOwned: () async -> Void

    /// Returns the activity ID to present, or `nil` to stop at the caree.
    func resolve(_ target: DeepLinkTarget) async -> UUID? {
        guard let activityID = target.activityID else { return nil }
        if isActivityCached(activityID) { return activityID }

        switch careeKind(target.careeID) {
        case .shared:
            await refreshShared()
        case .owned:
            await refreshOwned()
        case .unknown:
            await refreshShared()
            await refreshOwned()
        }

        return isActivityCached(activityID) ? activityID : nil
    }
}
