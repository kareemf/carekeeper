import Foundation

/// Saves a new activity-type order one type at a time, through the save path that matches
/// the caree: an owned caree writes only the list order to the private database; a shared
/// caree saves the type through the shared database (the owned path refuses shared records).
@MainActor
struct ActivityTypeOrderSaver {
    /// Writes `listOrder` for an activity type on an owned caree.
    let saveOwned: (ActivityType, Int) async throws -> Void
    /// Saves an activity type on a shared caree; reads the order from `listOrder`.
    let saveShared: (ActivityType) async throws -> Void

    /// Sets each type's `listOrder` and saves it. Returns false when the task was cancelled
    /// (a newer drag replaces this save); throws the first save error.
    func save(_ updates: [(ActivityType, Int)], caree: Caree) async throws -> Bool {
        for (activityType, order) in updates {
            if Task.isCancelled { return false }
            activityType.listOrder = order
            if activityType.caree?.isShared ?? caree.isShared {
                try await saveShared(activityType)
            } else {
                try await saveOwned(activityType, order)
            }
        }
        return !Task.isCancelled
    }
}
