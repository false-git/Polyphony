import AppKit
import Combine
import SwiftUI

struct ContentView: View {
    @ObservedObject var store: AccountStore
    @ObservedObject var ui: AccountUICoordinator
    @ObservedObject var enterNewlineSetting: EnterNewlineSetting
    @State private var sessionStore = AccountSessionStore()
    @State private var deletingAccountID: UUID?
    @State private var deletionError: String?
    @State private var didRunMaintenance = false
    @State private var keyMonitor: Any?

    var body: some View {
        VStack(spacing: 0) {
            AccountTabBar(
                store: store,
                enterNewlineEnabled: $enterNewlineSetting.isEnabled,
                onAdd: presentAdd,
                onRename: presentEdit,
                onDelete: requestDelete
            )
            .disabled(deletingAccountID != nil)

            Divider()

            if let account = store.currentAccount {
                if deletingAccountID == account.id {
                    DeletingAccountView()
                } else {
                    let session = sessionStore.session(for: account.id)
                    AccountWebView(model: session.model)
                        .id(session.id)
                }
            } else {
                EmptyAccountsView(onAdd: presentAdd)
            }
        }
        .frame(minWidth: 720, minHeight: 480)
        .background(WindowFrameAccessor())
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            sessionStore.flushAll()
        }
        .onAppear {
            sessionStore.setEnterNewlineEnabled(enterNewlineSetting.isEnabled)
            installDeleteShortcutMonitor()
        }
        .onDisappear {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
                self.keyMonitor = nil
            }
        }
        .onChange(of: enterNewlineSetting.isEnabled) { _, enabled in
            sessionStore.setEnterNewlineEnabled(enabled)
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

    private func presentAdd() {
        guard store.canAddAccount else { return }
        ui.beginAdd(accountsCount: store.accounts.count)
    }

    private func presentEdit(_ account: Account) {
        ui.beginEdit(account)
    }

    private func requestDelete(_ account: Account) {
        guard deletingAccountID == nil else { return }
        ui.beginDelete(account)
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
            } catch {
                deletingAccountID = nil
                deletionError = error.localizedDescription
            }
        }
    }

    private func save(request: AccountEditorRequest, name: String, email: String?) throws {
        switch request.mode {
        case .add:
            try store.add(displayName: name, email: email)
        case .edit(let account):
            try store.update(id: account.id, displayName: name, email: email)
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

private struct EmptyAccountsView: View {
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text("アカウントがありません")
                .font(.title3.weight(.semibold))

            Text("Muse のアカウントを追加して開始します。")
                .foregroundStyle(.secondary)

            Button("アカウントを追加", action: onAdd)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}
