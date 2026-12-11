import WebKit
@testable import Polyphony

@MainActor
final class TestPopupPresenter: PopupPresenting {
    private(set) var presented: [PopupWebSession] = []
    private(set) var dismissed: [PopupWebSession] = []

    func present(_ session: PopupWebSession) {
        presented.append(session)
    }

    func dismiss(_ session: PopupWebSession) {
        dismissed.append(session)
    }
}

@MainActor
final class TestPopupHost: PopupHosting {
    let hostWebView = WKWebView()
    private(set) var popups: [UUID: PopupWebSession] = [:]

    func attachPopup(_ popup: PopupWebSession) {
        popups[popup.id] = popup
    }

    func detachPopup(_ popup: PopupWebSession) {
        popups.removeValue(forKey: popup.id)
    }

    func closeAllPopups(reason: PopupCloseReason) {
        let all = Array(popups.values)
        for popup in all {
            popup.close(reason: reason)
        }
    }
}
