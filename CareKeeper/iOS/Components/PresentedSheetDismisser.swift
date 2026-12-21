import UIKit

/// Dismisses whatever is presented over the active window (sheets, alerts) before a deep
/// link navigates.
///
/// SwiftUI silently drops a sheet presented from an ancestor while a descendant's sheet is
/// up, so a notification tap must clear the presentation stack first.
@MainActor
enum PresentedSheetDismisser {
    static func dismissAll() async {
        guard let root = activeRootViewController(), root.presentedViewController != nil else { return }
        await withCheckedContinuation { continuation in
            root.dismiss(animated: true) {
                continuation.resume()
            }
        }
    }

    private static func activeRootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
        let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        return window?.rootViewController
    }
}
