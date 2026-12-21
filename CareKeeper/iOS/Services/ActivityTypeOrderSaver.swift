import SwiftUI

/// Applies a drag of a caree's activity types.
///
/// - A **shared** caree (this user is a participant): the new order is the user's personal
///   order. It goes to `savePersonal`; the shared records and their `listOrder` are never
///   touched, so the owner and other participants keep their order.
/// - An **owned** caree: the types get their new `listOrder` at once and are saved to the
///   owner's records one by one, as before.
@MainActor
struct ActivityTypeOrderSaver {
    /// Saves a participant's personal order (activity type IDs, as now shown).
    let savePersonal: ([UUID]) -> Void
    /// Writes `listOrder` for an activity type on an owned caree.
    let saveOwned: (ActivityType, Int) async throws -> Void

    /// Applies the move to `displayed`, the list exactly as the screen shows it. Returns the
    /// owned updates still to be saved with `saveOwnedOrder`; empty for a shared caree.
    func applyMove(
        _ displayed: [ActivityType],
        fromOffsets source: IndexSet,
        toOffset destination: Int,
        isShared: Bool
    ) -> [(ActivityType, Int)] {
        var reordered = displayed
        reordered.move(fromOffsets: source, toOffset: destination)

        if isShared {
            savePersonal(reordered.map(\.id))
            return []
        }

        for (index, activityType) in reordered.enumerated() {
            activityType.listOrder = index
        }
        return reordered.map { ($0, $0.listOrder) }
    }

    /// Saves an owned caree's new order. Returns false when the task was cancelled (a newer
    /// drag replaces this save); throws the first save error.
    func saveOwnedOrder(_ updates: [(ActivityType, Int)]) async throws -> Bool {
        for (activityType, order) in updates {
            if Task.isCancelled { return false }
            activityType.listOrder = order
            try await saveOwned(activityType, order)
        }
        return !Task.isCancelled
    }
}
