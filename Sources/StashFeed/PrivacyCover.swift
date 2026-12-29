import UIKit

/// A blank window above everything, sheets included, while the app isn't in use: that is what the
/// app switcher shows.
@MainActor
final class PrivacyCover {
    private var window: UIWindow?

    nonisolated init() {}

    func show() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIViewController()
        window.rootViewController?.view.backgroundColor = .white
        window.isHidden = false
        self.window = window
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }
}
