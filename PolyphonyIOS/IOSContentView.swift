import Combine
import SwiftUI
import UIKit

struct IOSContentView: View {
    @ObservedObject var store: AccountStore
    @ObservedObject var browserTabs: BrowserTabStore
    @ObservedObject var tabSelection: TabSelectionStore
    @ObservedObject var ui: AccountUICoordinator
    @ObservedObject var enterNewlineSetting: EnterNewlineSetting

    @State private var accountSessionStore = AccountSessionStore()
    @State private var browserSessionStore = BrowserSessionStore()
    @State private var popupPresenter = IOSPopupPresenter()
    @StateObject private var downloadCoordinator = IOSDownloadCoordinator()
    @State private var didSetup = false
    @State private var didRunMaintenance = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            IOSTabBar(
                store: store,
                browserTabs: browserTabs,
                activeTab: tabSelection.active,
                enterNewlineEnabled: $enterNewlineSetting.isEnabled,
                onAddAccount: presentAddAccount,
                onSelectAccount: selectAccount,
                onSelectBrowserTab: selectBrowserTab,
                onCloseBrowserTab: closeBrowserTab,
                onRenameAccount: presentEditAccount
            )

            Divider()

            content
                .sheet(
                    item: $downloadCoordinator.request,
                    onDismiss: { downloadCoordinator.sheetDidDismiss() }
                ) { request in
                    IOSActivityView(fileURL: request.fileURL) {
                        downloadCoordinator.complete(request)
                    }
                }
        }
        .background(Color(uiColor: .systemBackground))
        .onAppear {
            setup()
        }
        .onDisappear {
            flushSessions()
            accountSessionStore.closeAllPopups(reason: .parentClosed)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)) { _ in
            accountSessionStore.closeAllPopups(reason: .parentClosed)
        }
        .onChange(of: enterNewlineSetting.isEnabled) { _, enabled in
            accountSessionStore.setEnterNewlineEnabled(enabled)
            browserSessionStore.setEnterNewlineEnabled(enabled)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                flushSessions()
            }
        }
        .sheet(item: $ui.editorRequest) { request in
            IOSAccountEditorView(request: request) { request, name, email in
                try save(request: request, name: name, email: email)
            }
        }
        .task {
            await runMaintenanceOnce()
        }
    }

    @ViewBuilder
    private var content: some View {
        if let active = tabSelection.active {
            switch active {
            case .account(let id):
                if store.accounts.contains(where: { $0.id == id }) {
                    let session = accountSessionStore.session(for: id)
                    IOSAccountWebView(
                        model: session.model,
                        onDownloadCompleted: downloadCoordinator.handle
                    )
                    .id(session.id)
                } else {
                    IOSEmptyView(
                        onAddAccount: presentAddAccount,
                        onAddBrowserTab: addBrowserTab
                    )
                }

            case .browser(let id):
                if browserTabs.tabs.contains(where: { $0.id == id }) {
                    let session = browserSessionStore.session(for: id)
                    IOSBrowserWebView(
                        model: session.model,
                        onAddTab: addBrowserTab,
                        onDownloadCompleted: downloadCoordinator.handle
                    )
                    .id(ObjectIdentifier(session.model))
                } else {
                    IOSEmptyView(
                        onAddAccount: presentAddAccount,
                        onAddBrowserTab: addBrowserTab
                    )
                }
            }
        } else {
            IOSEmptyView(
                onAddAccount: presentAddAccount,
                onAddBrowserTab: addBrowserTab
            )
        }
    }

    private func setup() {
        guard !didSetup else { return }
        didSetup = true

        // onAppear / body 評価中に ObservableObject を更新すると SwiftUI の
        // "Publishing changes from within view updates" になるため、
        // 次の main actor ターンへ遅延する。
        Task { @MainActor in
            await Task.yield()
            setupState()
        }
    }

    private func setupState() {
        accountSessionStore.setEnterNewlineEnabled(enterNewlineSetting.isEnabled)
        browserSessionStore.setEnterNewlineEnabled(enterNewlineSetting.isEnabled)
        browserSessionStore.setTitleChangeHandler { [browserTabs] id, title in
            browserTabs.updateTitle(title, for: id)
        }

        let opener = BrowserTabOpener(
            browserTabs: browserTabs,
            browserSessionStore: browserSessionStore,
            tabSelection: tabSelection
        )
        accountSessionStore.setOpenInBrowserTabHandler { url in
            opener.open(url)
        }
        accountSessionStore.setPopupPresenter(popupPresenter)

        browserTabs.ensureAtLeastOneTab()
        reconcileTabSelection()
    }

    private func flushSessions() {
        accountSessionStore.flushAll()
        browserSessionStore.flushAll()
    }

    private func presentAddAccount() {
        guard store.canAddAccount else { return }
        ui.beginAdd(accountsCount: store.accounts.count)
    }

    private func presentEditAccount(_ account: Account) {
        ui.beginEdit(account)
    }

    private func addBrowserTab() {
        let tab = browserTabs.add()
        tabSelection.select(.browser(tab.id))
    }

    private func selectAccount(_ account: Account) {
        store.select(id: account.id)
        tabSelection.select(.account(account.id))
    }

    private func selectBrowserTab(_ tab: BrowserTab) {
        browserTabs.select(id: tab.id)
        tabSelection.select(.browser(tab.id))
    }

    private func closeBrowserTab(_ tab: BrowserTab) {
        let wasActive = tabSelection.active == .browser(tab.id)
        let session = browserSessionStore.removeSession(for: tab.id)
        session?.model.webView.stopLoading()
        session?.model.webView.removeFromSuperview()

        switch browserTabs.close(id: tab.id) {
        case .notFound:
            return
        case .replacedWithEmpty(let replacement):
            tabSelection.select(.browser(replacement.id))
        case .removed:
            if wasActive, let next = browserTabs.currentTab {
                tabSelection.select(.browser(next.id))
            } else {
                reconcileTabSelection()
            }
        }
    }

    private func save(request: AccountEditorRequest, name: String, email: String?) throws {
        switch request.mode {
        case .add:
            let account = try store.add(displayName: name, email: email)
            tabSelection.select(.account(account.id))
        case .edit(let account):
            try store.update(id: account.id, displayName: name, email: email)
        }
    }

    private func reconcileTabSelection() {
        tabSelection.reconcile(
            accounts: store.accounts,
            selectedAccountID: store.selectedAccountID,
            browserTabs: browserTabs.tabs,
            selectedBrowserTabID: browserTabs.selectedTabID
        )

        switch tabSelection.active {
        case .account(let id):
            store.select(id: id)
        case .browser(let id):
            browserTabs.select(id: id)
        case nil:
            break
        }
    }

    private func runMaintenanceOnce() async {
        guard !didRunMaintenance else { return }
        didRunMaintenance = true

        guard store.didLoadAccountsSuccessfully, !store.accounts.isEmpty else {
            return
        }
        await AccountOrphanCleaner.removeOrphans(
            keeping: Set(store.accounts.map(\.id))
        )
    }
}

private struct IOSEmptyView: View {
    let onAddAccount: () -> Void
    let onAddBrowserTab: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.on.rectangle")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text("タブがありません")
                .font(.title3.weight(.semibold))

            Text("Muse アカウントまたはブラウザタブを追加して開始します。")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Museアカウントを追加", action: onAddAccount)
                .buttonStyle(.borderedProminent)

            Button("ブラウザタブを追加", action: onAddBrowserTab)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}
