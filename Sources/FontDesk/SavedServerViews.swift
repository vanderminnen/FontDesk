import SwiftUI

/// Holds the fields for the Add or Edit Server Login sheet so ContentView only
/// has to present the sheet. The password lives here only while the sheet is
/// open and is cleared when the sheet closes.
@MainActor
final class ServerLoginForm: ObservableObject {
    @Published var editor: SavedServerEditor?
    @Published var label = ""
    @Published var address = ""
    @Published var username = ""
    @Published var password = ""
    @Published var errorMessage: String?
    @Published var hadSavedPassword = false

    func startAdd() {
        errorMessage = nil
        label = ""
        address = ""
        username = ""
        password = ""
        hadSavedPassword = false
        editor = SavedServerEditor(serverID: nil)
    }

    func startEdit(_ server: SavedServer, store: SavedServerStore) {
        errorMessage = nil
        label = server.label
        address = server.address
        username = server.username
        password = ""
        hadSavedPassword = store.hasSavedPassword(for: server.id)
        editor = SavedServerEditor(serverID: server.id)
    }

    func save(editor: SavedServerEditor, store: SavedServerStore) {
        do {
            if let id = editor.serverID {
                _ = try store.update(id: id, label: label, address: address, username: username, password: password)
            } else {
                _ = try store.add(label: label, address: address, username: username, password: password)
            }
            errorMessage = nil
            password = ""
            self.editor = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearPassword() {
        password = ""
    }
}

/// Sheet for adding or editing a saved server login. The password goes to the
/// Keychain and is cleared from the form when the sheet closes.
struct SavedServerEditorSheet: View {
    let serverID: UUID?
    @Binding var label: String
    @Binding var address: String
    @Binding var username: String
    @Binding var password: String
    let hasSavedPassword: Bool
    let errorMessage: String?
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?

    private enum Field {
        case label
        case address
        case username
        case password
    }

    private var isNew: Bool { serverID == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "Add Server Login" : "Edit Server Login")
                .font(.headline)
            Text("FontDesk saves the password in your Mac's Keychain. It does not write the password to a FontDesk file.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                Text("Name (optional)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("For example Design Server", text: $label)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .label)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Server address")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("smb://server-name/share-name", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .address)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("User name")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("User name", text: $username)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .username)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Password")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SecureField(hasSavedPassword && !isNew ? "Leave blank to keep the saved password" : "Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .password)
                    .onSubmit { onSave() }
                if hasSavedPassword && !isNew {
                    Text("A password is saved for this server. Leave this field blank to keep it.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add Server" : "Save") { onSave() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { focusedField = isNew ? .address : .username }
    }
}
