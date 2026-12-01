import SwiftUI

struct AccountCommands: Commands {
    @ObservedObject var store: AccountStore
    @ObservedObject var tabSelection: TabSelectionStore
    @ObservedObject var ui: AccountUICoordinator
    @ObservedObject var enterNewline: EnterNewlineSetting

    var body: some Commands {
        CommandMenu("アカウント") {
            Button("アカウントを追加…") {
                ui.beginAdd(accountsCount: store.accounts.count)
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(!store.canAddAccount)

            Button("名前を変更…") {
                if let current = store.currentAccount {
                    ui.beginEdit(current)
                }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(!tabSelection.isAccountActive || store.currentAccount == nil)

            Button("現在のアカウントを削除…", role: .destructive) {
                if let current = store.currentAccount {
                    ui.beginDelete(current)
                }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift, .control])
            .disabled(!tabSelection.isAccountActive || store.currentAccount == nil)

            Divider()

            Toggle("Enterで改行", isOn: $enterNewline.isEnabled)
                .keyboardShortcut("e", modifiers: [.command, .control])

            Divider()

            if store.accounts.isEmpty {
                Text("アカウントがありません")
            } else {
                ForEach(0..<min(store.accounts.count, 9), id: \.self) { index in
                    if let account = store.account(at: index) {
                        Button {
                            store.select(id: account.id)
                            tabSelection.select(.account(account.id))
                        } label: {
                            if tabSelection.active == .account(account.id) {
                                Label(account.displayName, systemImage: "checkmark")
                            } else {
                                Text(account.displayName)
                            }
                        }
                        .keyboardShortcut(
                            KeyEquivalent(Character(String(index + 1))),
                            modifiers: .command
                        )
                    }
                }
            }
        }
    }
}
