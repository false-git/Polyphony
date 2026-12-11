import UIKit
import WebKit

/// iOS のポップアップを表示する画面。子 WKWebView を全面に置き、
/// ナビゲーションバーにタイトル・ホスト・閉じるボタンを出す。
@MainActor
final class PopupViewController: UIViewController {
    let session: PopupWebSession

    init(session: PopupWebSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let webView = session.webView
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "閉じる",
            style: .plain,
            target: self,
            action: #selector(closeTapped)
        )

        session.onMetadataChange = { [weak self] in
            self?.updateChrome()
        }
        updateChrome()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // スワイプで閉じられたときもセッションを後始末する。
        navigationController?.presentationController?.delegate = self
    }

    @objc private func closeTapped() {
        session.close(reason: .user)
    }

    private func updateChrome() {
        navigationItem.title = session.pageTitle ?? "接続"
        navigationItem.prompt = session.hostDisplay
    }
}

extension PopupViewController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        session.close(reason: .user)
    }
}
