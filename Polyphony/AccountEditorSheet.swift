import SwiftUI

struct AccountEditorRequest: Identifiable {
    enum Mode {
        case add
        case edit(Account)
    }

    let id = UUID()
    let mode: Mode
    let suggestedName: String
    let initialEmail: String?
}

struct AccountEditorSheet: View {
    let request: AccountEditorRequest
    let onSave: (AccountEditorRequest, String, String?) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var email: String
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    init(
        request: AccountEditorRequest,
        onSave: @escaping (AccountEditorRequest, String, String?) throws -> Void
    ) {
        self.request = request
        self.onSave = onSave
        _name = State(initialValue: request.suggestedName)
        _email = State(initialValue: request.initialEmail ?? "")
    }

    private var isEditing: Bool {
        if case .edit = request.mode {
            return true
        }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isEditing ? "アカウントを編集" : "アカウントを追加")
                .font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 5) {
                Text("表示名")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("例: アカウント 2", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("メール（任意）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("表示用。サイトからは取得しません", text: $email)
                    .textFieldStyle(.roundedBorder)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }

            HStack {
                Spacer()
                Button("キャンセル") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(isEditing ? "保存" : "追加") {
                    save()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            isNameFocused = true
        }
    }

    private func save() {
        do {
            try onSave(request, name, email.isEmpty ? nil : email)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
