import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct AccountTabBar: View {
    @ObservedObject var store: AccountStore
    @ObservedObject var browserTabs: BrowserTabStore
    @Binding var enterNewlineEnabled: Bool
    let activeTab: AppTab?
    let onAddAccount: () -> Void
    let onAddBrowserTab: () -> Void
    let onSelectAccount: (Account) -> Void
    let onSelectBrowserTab: (BrowserTab) -> Void
    let onRename: (Account) -> Void
    let onDelete: (Account) -> Void
    let onReloadBrowserTab: (BrowserTab) -> Void
    let onCloseBrowserTab: (BrowserTab) -> Void

    @State private var dragState = AccountDragState()

    private var isAccountActive: Bool {
        if case .account = activeTab {
            return true
        }
        return false
    }

    var body: some View {
        HStack(spacing: 6) {
            Toggle("Enterで改行", isOn: $enterNewlineEnabled)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.caption)
                .fixedSize()
                .padding(.leading, 10)
                .help("オン: Enterで改行、Ctrl+Enterで送信。オフ: Web既定")
                .accessibilityLabel("Enterで改行")
                .accessibilityValue(enterNewlineEnabled ? "オン" : "オフ")
                .accessibilityHint("オンでEnter改行、Ctrl+Enter送信。オフでWeb既定の動作")
                .accessibilityIdentifier("enterNewlineToggle")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(store.accounts) { account in
                        AccountTab(
                            account: account,
                            isSelected: activeTab == .account(account.id),
                            action: { onSelectAccount(account) },
                            onRename: { onRename(account) },
                            onDelete: { onDelete(account) }
                        )
                        .onDrag {
                            dragState.accountID = account.id
                            return NSItemProvider(object: account.id.uuidString as NSString)
                        }
                        .onDrop(
                            of: [.text],
                            delegate: AccountTabDropDelegate(
                                targetID: account.id,
                                store: store,
                                dragState: dragState
                            )
                        )
                    }

                    ForEach(browserTabs.tabs) { tab in
                        BrowserTabButton(
                            tab: tab,
                            title: browserTitle(for: tab),
                            isSelected: activeTab == .browser(tab.id),
                            action: { onSelectBrowserTab(tab) },
                            onReload: { onReloadBrowserTab(tab) },
                            onClose: { onCloseBrowserTab(tab) }
                        )
                    }
                }
                .padding(.horizontal, 10)
            }

            Text("アカウント \(store.accounts.count) / \(AccountStore.maxAccounts)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.trailing, 2)
                .accessibilityIdentifier("accountCount")

            Menu {
                Button("Museアカウント…") {
                    onAddAccount()
                }
                .disabled(!store.canAddAccount)

                Button("ブラウザタブ") {
                    onAddBrowserTab()
                }
            } label: {
                Image(systemName: "plus")
                    .frame(width: 22, height: 22)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(store.canAddAccount ? "タブを追加" : "ブラウザタブを追加できます（Museアカウントは 5 件まで）")
            .accessibilityLabel("タブを追加")
            .accessibilityIdentifier("addTabMenu")

            Button {
                if let current = store.currentAccount {
                    onRename(current)
                }
            } label: {
                Image(systemName: "pencil")
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .disabled(!isAccountActive || store.currentAccount == nil)
            .help("現在のアカウントの名前を変更")
            .accessibilityRepresentation {
                Button("現在のアカウントの名前を変更") {
                    if let current = store.currentAccount {
                        onRename(current)
                    }
                }
                .accessibilityValue(store.currentAccount?.displayName ?? "なし")
                .accessibilityIdentifier("renameAccountButton")
                .disabled(!isAccountActive || store.currentAccount == nil)
            }

            Button {
                if let current = store.currentAccount {
                    onDelete(current)
                }
            } label: {
                Image(systemName: "trash")
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .disabled(!isAccountActive || store.currentAccount == nil)
            .help("現在のアカウントを削除")
            .accessibilityRepresentation {
                Button("現在のアカウントを削除") {
                    if let current = store.currentAccount {
                        onDelete(current)
                    }
                }
                .accessibilityValue(store.currentAccount?.displayName ?? "なし")
                .accessibilityIdentifier("deleteAccountButton")
                .disabled(!isAccountActive || store.currentAccount == nil)
            }
        }
        .padding(.vertical, 6)
        .padding(.trailing, 10)
        .background(.bar)
    }

    private func browserTitle(for tab: BrowserTab) -> String {
        let index = browserTabs.tabs.firstIndex(where: { $0.id == tab.id }) ?? 0
        return "ブラウザ \(index + 1)"
    }
}

private struct AccountTab: View {
    let account: Account
    let isSelected: Bool
    let action: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(account.displayName)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)

                if let email = account.email, !email.isEmpty {
                    Text(email)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(minWidth: 64, maxWidth: 180, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(
                        isSelected ? Color.accentColor.opacity(0.55) : Color.clear,
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(account.displayName)
        .accessibilityRepresentation {
            Button(account.displayName, action: action)
                .accessibilityValue(isSelected ? "選択中" : "未選択")
                .accessibilityHint("クリックでこのアカウントに切り替えます。ドラッグで並べ替えできます")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("accountTab.\(account.id.uuidString)")
        }
        .contextMenu {
            Button("名前を変更…", action: onRename)
            Divider()
            Button("削除…", role: .destructive, action: onDelete)
        }
    }
}

private struct BrowserTabButton: View {
    let tab: BrowserTab
    let title: String
    let isSelected: Bool
    let action: () -> Void
    let onReload: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: action) {
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                        .font(.system(size: 11))

                    Text(title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(title)
            .accessibilityRepresentation {
                Button(title, action: action)
                    .accessibilityValue(isSelected ? "選択中" : "未選択")
                    .accessibilityHint("クリックでこのブラウザタブに切り替えます")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("browserTab.\(tab.id.uuidString)")
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("タブを閉じる")
            .accessibilityLabel("\(title)を閉じる")
            .accessibilityIdentifier("browserTabClose.\(tab.id.uuidString)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(minWidth: 64, maxWidth: 180, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(
                    isSelected ? Color.accentColor.opacity(0.55) : Color.clear,
                    lineWidth: 1
                )
        )
        .contextMenu {
            Button("タブを再読み込み（WebView 再生成）", action: onReload)
            Divider()
            Button("タブを閉じる", role: .destructive, action: onClose)
        }
    }
}

private final class AccountDragState {
    var accountID: UUID?
}

private struct AccountTabDropDelegate: DropDelegate {
    let targetID: UUID
    let store: AccountStore
    let dragState: AccountDragState

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { dragState.accountID = nil }

        guard let draggedID = dragState.accountID,
              draggedID != targetID,
              let sourceIndex = store.accounts.firstIndex(where: { $0.id == draggedID }),
              let targetIndex = store.accounts.firstIndex(where: { $0.id == targetID }) else {
            return false
        }

        return store.moveAccount(from: sourceIndex, to: targetIndex)
    }
}
