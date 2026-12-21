import Foundation

/// The activity type order a screen shows: the owner's order (`listOrder`), with the user's
/// personal order applied on shared carees only. Owned carees never use the personal order.
enum ActivityTypeDisplayOrder {
    static func displayed<T>(_ ownerOrdered: [T], isShared: Bool, personal: [UUID], id: (T) -> UUID) -> [T] {
        guard isShared else { return ownerOrdered }
        return CareeOrdering.ordered(ownerOrdered, by: personal, id: id)
    }
}

extension ActivityTypeOrderService {
    /// The caree's activity types in the order to show; for an owned caree this is exactly
    /// `caree.sortedActivityTypes`.
    func sortedActivityTypes(for caree: Caree) -> [ActivityType] {
        ActivityTypeDisplayOrder.displayed(
            caree.sortedActivityTypes,
            isShared: caree.isShared,
            personal: caree.isShared ? order(for: caree.id) : [],
            id: \.id
        )
    }
}
