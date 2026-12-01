import SwiftUI

struct IOSAccountEditorView: View {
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
        NavigationStack {
            Form {
                Section("表示名") {
                    TextField("例: アカウント 2", text: $name)
                        .focused($isNameFocused)
                }

                Section("メール（任意）") {
                    TextField("表示用。サイトからは取得しません", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isEditing ? "アカウントを編集" : "アカウントを追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "保存" : "追加") {
                        save()
                    }
                }
            }
            .onAppear {
                isNameFocused = true
            }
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
