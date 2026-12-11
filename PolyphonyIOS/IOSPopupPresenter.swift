import os
import UIKit

private let popupLogger = Logger(subsystem: "net.wizard-limit.polyphony", category: "popup")

/// アカウントタブのポップアップを iOS のページシートとして表示する。
///
/// モーダルは最上位のビューコントローラから出す。既にポップアップが
/// 表示されている場合はその最上位から出すため、自然にネストする。
@MainActor
final class IOSPopupPresenter: NSObject, PopupPresenting {
    private var viewControllers: [UUID: PopupViewController] = [:]
    private var navigationControllers: [UUID: UINavigationController] = [:]

    func present(_ session: PopupWebSession) {
        guard let topViewController = Self.topViewController() else {
            popupLogger.error(
                "ios_presenter_missing depth=\(session.depth) host=\(session.hostDisplay ?? "-", privacy: .public)"
            )
            return
        }

        let viewController = PopupViewController(session: session)
        let navigationController = UINavigationController(rootViewController: viewController)
        navigationController.modalPresentationStyle = .pageSheet
        navigationController.sheetPresentationController?.prefersGrabberVisible = true

        viewControllers[session.id] = viewController
        navigationControllers[session.id] = navigationController

        topViewController.present(navigationController, animated: true)

        popupLogger.info(
            "window_open platform=ios depth=\(session.depth) host=\(session.hostDisplay ?? "-", privacy: .public)"
        )
    }

    func dismiss(_ session: PopupWebSession) {
        viewControllers.removeValue(forKey: session.id)
        guard let navigationController = navigationControllers.removeValue(forKey: session.id) else {
            return
        }

        navigationController.presentationController?.delegate = nil
        if navigationController.presentingViewController != nil {
            navigationController.dismiss(animated: true)
        }

        popupLogger.info(
            "window_close platform=ios depth=\(session.depth) host=\(session.hostDisplay ?? "-", privacy: .public)"
        )
    }
}

extension IOSPopupPresenter {
    private static func topViewController() -> UIViewController? {
        guard let scene = activeWindowScene() else { return nil }
        let window = scene.keyWindow ?? scene.windows.first(where: { !$0.isHidden })
        guard let rootViewController = window?.rootViewController else { return nil }
        return topViewController(from: rootViewController)
    }

    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first
    }

    private static func topViewController(from rootViewController: UIViewController) -> UIViewController {
        var current = rootViewController
        while true {
            if let presented = current.presentedViewController, presented !== current {
                current = presented
                continue
            }
            if let navigationController = current as? UINavigationController,
               let visible = navigationController.visibleViewController,
               visible !== navigationController {
                current = visible
                continue
            }
            if let tabBarController = current as? UITabBarController,
               let selected = tabBarController.selectedViewController,
               selected !== tabBarController {
                current = selected
                continue
            }
            return current
        }
    }
}
