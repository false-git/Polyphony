import SwiftUI
import UIKit

struct IOSTabBar: View {
    @ObservedObject var store: AccountStore
    @ObservedObject var browserTabs: BrowserTabStore
    let activeTab: AppTab?
    @Binding var enterNewlineEnabled: Bool
    let onAddAccount: () -> Void
    let onSelectAccount: (Account) -> Void
    let onSelectBrowserTab: (BrowserTab) -> Void
    let onCloseBrowserTab: (BrowserTab) -> Void
    let onRenameAccount: (Account) -> Void

    @State private var availableWidth: CGFloat = 0

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                if EnterNewlineLabelPolicy.shouldShowEnterNewlineLabel(width: availableWidth) {
                    Text("Enterで改行")
                        .font(.caption)
                        .fixedSize()
                        .accessibilityHidden(true)
                }

                Toggle("", isOn: $enterNewlineEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .fixedSize()
                    .accessibilityLabel("Enterで改行")
                    .accessibilityValue(enterNewlineEnabled ? "オン" : "オフ")
            }
            .fixedSize()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.accounts) { account in
                        IOSAccountTabButton(
                            account: account,
                            isSelected: activeTab == .account(account.id),
                            action: { onSelectAccount(account) },
                            onRename: { onRenameAccount(account) }
                        )
                    }

                    ForEach(browserTabs.tabs) { tab in
                        IOSBrowserTabButton(
                            tab: tab,
                            title: browserTitle(for: tab),
                            isSelected: activeTab == .browser(tab.id),
                            action: { onSelectBrowserTab(tab) },
                            onClose: { onCloseBrowserTab(tab) }
                        )
                    }
                }
                .padding(.vertical, 2)
            }

            Button(action: onAddAccount) {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .disabled(!store.canAddAccount)
            .accessibilityLabel("Museアカウントを追加")
            .accessibilityValue(store.canAddAccount ? "追加できます" : "上限です")
            .accessibilityIdentifier("iosAddAccountButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(uiColor: .secondarySystemBackground))
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            if abs(availableWidth - width) > 0.5 {
                availableWidth = width
            }
        }
    }

    private func browserTitle(for tab: BrowserTab) -> String {
        let index = browserTabs.tabs.firstIndex(where: { $0.id == tab.id }) ?? 0
        return tab.displayTitle(fallbackIndex: index)
    }
}

private struct IOSAccountTabButton: View {
    let account: Account
    let isSelected: Bool
    let action: () -> Void
    let onRename: () -> Void

    var body: some View {
        Button(action: action) {
            Text(account.displayName)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(minWidth: 64, maxWidth: 150, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(
                            isSelected ? Color.accentColor.opacity(0.55) : Color.clear,
                            lineWidth: 1
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(account.displayName)
        .accessibilityValue(isSelected ? "選択中" : "未選択")
        .accessibilityIdentifier("iosAccountTab.\(account.id.uuidString)")
        .contextMenu {
            Button("名前を変更…", action: onRename)
        }
    }
}

private struct IOSBrowserTabButton: View {
    let tab: BrowserTab
    let title: String
    let isSelected: Bool
    let action: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                        .font(.system(size: 11))

                    Text(title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isSelected ? "選択中" : "未選択")
            .accessibilityIdentifier("iosBrowserTab.\(tab.id.uuidString)")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title)を閉じる")
            .accessibilityIdentifier("iosBrowserTabClose.\(tab.id.uuidString)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .frame(minWidth: 76, maxWidth: 180, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    isSelected ? Color.accentColor.opacity(0.55) : Color.clear,
                    lineWidth: 1
                )
        )
    }
}
