import AppKit
import Combine
import SwiftUI

struct ContentView: View {
    @ObservedObject var store: AccountStore
    @ObservedObject var browserTabs: BrowserTabStore
    @ObservedObject var tabSelection: TabSelectionStore
    @ObservedObject var ui: AccountUICoordinator
    @ObservedObject var enterNewlineSetting: EnterNewlineSetting
    @State private var sessionStore = AccountSessionStore()
    @State private var browserSessionStore = BrowserSessionStore()
    @State private var popupPresenter = MacPopupPresenter()
    @State private var deletingAccountID: UUID?
    @State private var deletionError: String?
    @State private var didRunMaintenance = false
    @State private var didScheduleSetup = false
    @State private var keyMonitor: Any?

    var body: some View {
        VStack(spacing: 0) {
            AccountTabBar(
                store: store,
                browserTabs: browserTabs,
                enterNewlineEnabled: $enterNewlineSetting.isEnabled,
                activeTab: tabSelection.active,
                onAddAccount: presentAddAccount,
                onSelectAccount: selectAccount,
                onSelectBrowserTab: selectBrowserTab,
                onRename: presentEdit,
                onDelete: requestDelete,
                onReloadBrowserTab: reloadBrowserTab,
                onCloseBrowserTab: closeBrowserTab
            )
            .disabled(deletingAccountID != nil)

            Divider()

            content
        }
        .frame(minWidth: 720, minHeight: 480)
        .background(
            WindowFrameAccessor {
                sessionStore.closeAllPopups(reason: .mainWindowClosed)
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            sessionStore.flushAll()
            browserSessionStore.flushAll()
        }
        .onAppear {
            sessionStore.setEnterNewlineEnabled(enterNewlineSetting.isEnabled)
            browserSessionStore.setEnterNewlineEnabled(enterNewlineSetting.isEnabled)
            installDeleteShortcutMonitor()
            scheduleSetup()
        }
        .onDisappear {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
                self.keyMonitor = nil
            }
            sessionStore.closeAllPopups(reason: .parentClosed)
        }
        .onChange(of: enterNewlineSetting.isEnabled) { _, enabled in
            sessionStore.setEnterNewlineEnabled(enabled)
            browserSessionStore.setEnterNewlineEnabled(enabled)
        }
        .sheet(item: $ui.editorRequest) { request in
            AccountEditorSheet(request: request) { request, name, email in
                try save(request: request, name: name, email: email)
            }
        }
        .confirmationDialog(
            "アカウントを削除しますか？",
            isPresented: Binding(
                get: { ui.pendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        ui.pendingDeletion = nil
                    }
                }
            ),
            presenting: ui.pendingDeletion
        ) { account in
            Button("削除", role: .destructive) {
                delete(account)
            }
            Button("キャンセル", role: .cancel) {
                ui.pendingDeletion = nil
            }
        } message: { account in
            Text("「\(account.displayName)」のログイン情報とサイトデータを削除します。元に戻せません。")
        }
        .alert(
            "削除できませんでした",
            isPresented: Binding(
                get: { deletionError != nil },
                set: { isPresented in
                    if !isPresented {
                        deletionError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                deletionError = nil
            }
        } message: {
            Text(deletionError ?? "")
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
                if let account = store.accounts.first(where: { $0.id == id }) {
                    if deletingAccountID == account.id {
                        DeletingAccountView()
                    } else {
                        let session = sessionStore.session(for: account.id)
                        AccountWebView(model: session.model)
                            .id(session.id)
                    }
                } else {
                    EmptyTabsView(
                        onAddAccount: presentAddAccount,
                        onAddBrowserTab: addBrowserTab
                    )
                }

            case .browser(let id):
                if browserTabs.tabs.contains(where: { $0.id == id }) {
                    let session = browserSessionStore.session(for: id)
                    BrowserWebView(model: session.model, onAddTab: addBrowserTab)
                        .id(ObjectIdentifier(session.model))
                } else {
                    EmptyTabsView(
                        onAddAccount: presentAddAccount,
                        onAddBrowserTab: addBrowserTab
                    )
                }
            }
        } else {
            EmptyTabsView(
                onAddAccount: presentAddAccount,
                onAddBrowserTab: addBrowserTab
            )
        }
    }

    private func presentAddAccount() {
        guard store.canAddAccount else { return }
        ui.beginAdd(accountsCount: store.accounts.count)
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

    private func presentEdit(_ account: Account) {
        ui.beginEdit(account)
    }

    private func requestDelete(_ account: Account) {
        guard deletingAccountID == nil else { return }
        ui.beginDelete(account)
    }

    private func reloadBrowserTab(_ tab: BrowserTab) {
        let url = browserSessionStore.currentURL(for: tab.id)
        _ = browserSessionStore.recreateSession(for: tab.id, url: url)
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

    private func delete(_ account: Account) {
        ui.pendingDeletion = nil
        guard deletingAccountID == nil else { return }

        deletingAccountID = account.id
        Task { @MainActor in
            let session = sessionStore.removeSession(for: account.id)
            session?.model.webView.stopLoading()
            session?.model.webView.removeFromSuperview()

            do {
                try await AccountDataStoreMaintenance.deleteDataStore(for: account.id)
                session?.clearLastURL()
                store.removeFromList(id: account.id)
                deletingAccountID = nil
                reconcileTabSelection()
            } catch {
                deletingAccountID = nil
                deletionError = error.localizedDescription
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

    private func scheduleSetup() {
        guard !didScheduleSetup else { return }
        didScheduleSetup = true

        // onAppear / body 評価中に ObservableObject を更新すると SwiftUI の
        // "Publishing changes from within view updates" になるため、
        // 次の main actor ターンへ遅延する。
        Task { @MainActor in
            await Task.yield()
            browserSessionStore.setTitleChangeHandler { [browserTabs] id, title in
                browserTabs.updateTitle(title, for: id)
            }

            let opener = BrowserTabOpener(
                browserTabs: browserTabs,
                browserSessionStore: browserSessionStore,
                tabSelection: tabSelection
            )
            sessionStore.setOpenInBrowserTabHandler { url in
                opener.open(url)
            }
            sessionStore.setPopupPresenter(popupPresenter)

            browserTabs.ensureAtLeastOneTab()
            reconcileTabSelection()
        }
    }

    private func reconcileTabSelection() {
        tabSelection.reconcile(
            accounts: store.accounts,
            selectedAccountID: store.selectedAccountID,
            browserTabs: browserTabs.tabs,
            selectedBrowserTabID: browserTabs.selectedTabID
        )

        // アクティブタブと各ストアの選択状態を揃える。
        switch tabSelection.active {
        case .account(let id):
            store.select(id: id)
        case .browser(let id):
            browserTabs.select(id: id)
        case nil:
            break
        }
    }

    /// WebView がフォーカスを持っていても削除ショートカットを受けられるようにする。
    /// Web の標準ショートカットと衝突しないよう ⌃⇧⌘D を使う。
    private func installDeleteShortcutMonitor() {
        guard keyMonitor == nil else { return }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags == [.command, .shift, .control],
                  event.charactersIgnoringModifiers?.lowercased() == "d",
                  ui.editorRequest == nil,
                  ui.pendingDeletion == nil,
                  tabSelection.isAccountActive,
                  let current = store.currentAccount else {
                return event
            }

            ui.beginDelete(current)
            return nil
        }
    }

    private func runMaintenanceOnce() async {
        guard !didRunMaintenance else { return }
        didRunMaintenance = true

        // 一覧の読み込みに失敗した場合や空の場合は、孤児掃除を行わない。
        guard store.didLoadAccountsSuccessfully, !store.accounts.isEmpty else {
            return
        }
        await AccountOrphanCleaner.removeOrphans(
            keeping: Set(store.accounts.map(\.id))
        )
    }
}

private struct DeletingAccountView: View {
    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text("アカウントを削除しています…")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
    }
}

private struct EmptyTabsView: View {
    let onAddAccount: () -> Void
    let onAddBrowserTab: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.on.rectangle")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text("タブがありません")
                .font(.title3.weight(.semibold))

            Text("Muse アカウントまたはブラウザタブを追加して開始します。")
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button("Museアカウントを追加", action: onAddAccount)
                    .buttonStyle(.borderedProminent)
                Button("ブラウザタブを追加", action: onAddBrowserTab)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}
