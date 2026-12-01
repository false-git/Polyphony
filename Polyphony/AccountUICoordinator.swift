import Combine
import Foundation

/// メニュー・タブバー・ContentView で共有するアカウント UI の状態。
@MainActor
final class AccountUICoordinator: ObservableObject {
    @Published var editorRequest: AccountEditorRequest?
    @Published var pendingDeletion: Account?

    func beginAdd(accountsCount: Int) {
        editorRequest = AccountEditorRequest(
            mode: .add,
            suggestedName: "アカウント \(accountsCount + 1)",
            initialEmail: nil
        )
    }

    func beginEdit(_ account: Account) {
        editorRequest = AccountEditorRequest(
            mode: .edit(account),
            suggestedName: account.displayName,
            initialEmail: account.email
        )
    }

    func beginDelete(_ account: Account) {
        pendingDeletion = account
    }
}
