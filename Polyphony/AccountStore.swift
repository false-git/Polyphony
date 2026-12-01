import Combine
import Foundation

struct Account: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var displayName: String
    var email: String?
    let createdAt: Date
}

enum AccountStoreError: LocalizedError, Equatable {
    case limitReached
    case emptyDisplayName
    case displayNameTooLong
    case displayNameContainsNewline
    case invalidEmail
    case accountNotFound

    var errorDescription: String? {
        switch self {
        case .limitReached:
            return "アカウントは 5 件までです。"
        case .emptyDisplayName:
            return "表示名を入力してください。"
        case .displayNameTooLong:
            return "表示名は 64 文字以内で入力してください。"
        case .displayNameContainsNewline:
            return "表示名に改行は使えません。"
        case .invalidEmail:
            return "メールアドレスの形式を確認してください。"
        case .accountNotFound:
            return "アカウントが見つかりません。"
        }
    }
}

/// アカウント一覧と選択状態を UserDefaults に保存する。
///
/// アカウントの UUID は追加時に生成し、以後は再生成しない。
/// 既存の `polyphony.accounts` があればそのまま読み、M1 のログインを引き継ぐ。
final class AccountStore: ObservableObject {
    enum Key {
        static let schemaVersion = "polyphony.schemaVersion"
        static let accounts = "polyphony.accounts"
        static let selectedAccountID = "polyphony.selectedAccountID"
        static let unreadableAccountsPrefix = "polyphony.accounts.unreadable."
    }

    static let currentSchemaVersion = 1
    static let defaultDisplayName = "アカウント 1"
    static let maxAccounts = 5

    @Published private(set) var accounts: [Account] = []
    @Published private(set) var selectedAccountID: UUID?

    /// 一覧の読み込みに成功したか。復号失敗時は false。
    /// 孤児ストアの掃除は true のときだけ行う。
    private(set) var didLoadAccountsSuccessfully = true

    private let defaults: UserDefaults

    var currentAccount: Account? {
        if let selectedAccountID,
           let selected = accounts.first(where: { $0.id == selectedAccountID }) {
            return selected
        }
        return accounts.first
    }

    var canAddAccount: Bool {
        accounts.count < Self.maxAccounts
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    @discardableResult
    func add(displayName: String, email: String?) throws -> Account {
        guard canAddAccount else {
            throw AccountStoreError.limitReached
        }

        let account = Account(
            id: UUID(),
            displayName: try validatedDisplayName(displayName),
            email: try validatedEmail(email),
            createdAt: Date()
        )
        accounts.append(account)
        selectedAccountID = account.id
        persist()
        return account
    }

    func update(id: UUID, displayName: String, email: String?) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else {
            throw AccountStoreError.accountNotFound
        }

        accounts[index].displayName = try validatedDisplayName(displayName)
        accounts[index].email = try validatedEmail(email)
        persistAccounts()
    }

    func select(id: UUID) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        guard selectedAccountID != id else { return }
        selectedAccountID = id
        persistSelection()
    }

    /// ⌘1〜⌘9 の対象になる、追加順のアカウント。
    func account(at index: Int) -> Account? {
        guard accounts.indices.contains(index) else { return nil }
        return accounts[index]
    }

    /// タブのドラッグ並べ替え。選択中の UUID は変えない。
    @discardableResult
    func moveAccount(from sourceIndex: Int, to destinationIndex: Int) -> Bool {
        guard accounts.indices.contains(sourceIndex),
              accounts.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return false
        }

        let account = accounts.remove(at: sourceIndex)
        accounts.insert(account, at: destinationIndex)
        persistAccounts()
        return true
    }

    /// 一覧からアカウントを除去する。
    ///
    /// データストアの削除が成功した後にだけ呼ぶ。選択中なら同じ位置の次、
    /// なければ直前のアカウントへ移る。空になった場合は選択なし。
    @discardableResult
    func removeFromList(id: UUID) -> Bool {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else {
            return false
        }

        let wasSelected = selectedAccountID == id
        accounts.remove(at: index)

        if wasSelected {
            if accounts.isEmpty {
                selectedAccountID = nil
            } else {
                selectedAccountID = accounts[min(index, accounts.count - 1)].id
            }
        }

        persist()
        return true
    }

    private func load() {
        if defaults.object(forKey: Key.schemaVersion) == nil {
            defaults.set(Self.currentSchemaVersion, forKey: Key.schemaVersion)
        }

        if defaults.object(forKey: Key.accounts) == nil {
            // 初回起動時だけ自動作成する。空配列が保存済みの場合は作成しない。
            let account = Account(
                id: UUID(),
                displayName: Self.defaultDisplayName,
                email: nil,
                createdAt: Date()
            )
            accounts = [account]
            selectedAccountID = account.id
            persist()
            return
        }

        if let data = defaults.data(forKey: Key.accounts) {
            if let decoded = try? JSONDecoder().decode([Account].self, from: data) {
                accounts = decoded
            } else {
                // 復号できないデータは上書きせず、退避して空で起動する。
                let backupKey = Key.unreadableAccountsPrefix + UUID().uuidString
                defaults.set(data, forKey: backupKey)
                accounts = []
                selectedAccountID = nil
                didLoadAccountsSuccessfully = false
                return
            }
        } else {
            accounts = []
            selectedAccountID = nil
            didLoadAccountsSuccessfully = false
            return
        }

        if accounts.isEmpty {
            selectedAccountID = nil
            persistSelection()
            return
        }

        if let raw = defaults.string(forKey: Key.selectedAccountID),
           let id = UUID(uuidString: raw),
           accounts.contains(where: { $0.id == id }) {
            selectedAccountID = id
        } else {
            selectedAccountID = accounts.first?.id
            persistSelection()
        }
    }

    private func validatedDisplayName(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AccountStoreError.emptyDisplayName }
        guard trimmed.count <= 64 else { throw AccountStoreError.displayNameTooLong }
        guard !trimmed.contains(where: \.isNewline) else {
            throw AccountStoreError.displayNameContainsNewline
        }
        return trimmed
    }

    private func validatedEmail(_ raw: String?) throws -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count <= 256,
              !trimmed.contains(where: \.isWhitespace),
              trimmed.filter({ $0 == "@" }).count == 1
        else {
            throw AccountStoreError.invalidEmail
        }
        return trimmed
    }

    private func persist() {
        persistAccounts()
        persistSelection()
    }

    private func persistAccounts() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        defaults.set(data, forKey: Key.accounts)
    }

    private func persistSelection() {
        if let selectedAccountID {
            defaults.set(selectedAccountID.uuidString, forKey: Key.selectedAccountID)
        } else {
            defaults.removeObject(forKey: Key.selectedAccountID)
        }
    }
}
