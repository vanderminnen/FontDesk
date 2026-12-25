import Combine
import Foundation

/// A server sign-in that the user saved. The password is never part of this
/// value and is never written to a FontDesk file. It lives in the macOS
/// Keychain under the server's `id`.
struct SavedServer: Identifiable, Codable, Hashable {
    var id: UUID
    var label: String
    var address: String
    var username: String

    /// Name shown in the list. Uses the label, or the server and share name.
    var displayName: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return serverName
    }

    /// Server and share without the scheme, for example server.local/fonts.
    var serverName: String {
        ServerAddress.parse(address)?.displayName ?? address
    }

    /// One line that shows the user name and the server.
    var summary: String {
        "\(username) @ \(serverName)"
    }

    /// Label for the Keychain item so it is easy to find in Keychain Access.
    var keychainLabel: String {
        "FontDesk server: \(displayName) (\(username))"
    }
}

/// UI state for the add or edit server sheet. `serverID` is nil for a new server.
struct SavedServerEditor: Identifiable {
    let id = UUID()
    let serverID: UUID?
}

enum SavedServerError: LocalizedError, Equatable {
    case missingAddress
    case badAddress
    case credentialsInAddress
    case missingUsername
    case missingPassword
    case duplicate
    case notFound
    case keychain(Int)
    case passwordMissing

    var errorDescription: String? {
        switch self {
        case .missingAddress:
            return "Enter the server address, for example smb://server-name/share-name."
        case .badAddress:
            return "That server address is not valid. Use a form like smb://server-name/share-name."
        case .credentialsInAddress:
            return "Do not put the user name or password in the server address. Use the user name and password fields."
        case .missingUsername:
            return "Enter the user name for this server."
        case .missingPassword:
            return "Enter the password for this server."
        case .duplicate:
            return "You already saved this user name for this server."
        case .notFound:
            return "This server is no longer in your saved list."
        case .keychain(let code):
            return "The password could not be saved in your Keychain (error \(code))."
        case .passwordMissing:
            return "There is no saved password for this server in your Keychain. Edit the server and enter the password again."
        }
    }
}

/// Holds the saved servers. Server names and addresses are written to
/// `server-logins.json`. Passwords are written only to the Keychain, and the
/// Keychain is always asked if a password exists, so the screen never shows a
/// password that is no longer there.
@MainActor
final class SavedServerStore: ObservableObject {
    @Published private(set) var servers: [SavedServer] = []

    private let storageURL: URL
    private let passwords: PasswordStoring

    init(storageDirectory: URL? = nil, passwords: PasswordStoring = KeychainPasswordStore()) {
        let directory = storageDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FontDesk", isDirectory: true)
        storageURL = directory.appendingPathComponent("server-logins.json", isDirectory: false)
        self.passwords = passwords
        load()
    }

    func server(_ id: UUID) -> SavedServer? {
        servers.first { $0.id == id }
    }

    /// Asks the Keychain if this server has a saved password.
    func hasSavedPassword(for id: UUID) -> Bool {
        (try? passwords.hasPassword(for: id)) == true
    }

    @discardableResult
    func add(label: String, address: String, username: String, password: String) throws -> SavedServer {
        let values = try validated(label: label, address: address, username: username, password: password, existingID: nil)
        let server = SavedServer(
            id: UUID(),
            label: values.label,
            address: values.address,
            username: values.username
        )
        try passwords.save(password: values.password, for: server.id, label: server.keychainLabel)
        servers.append(server)
        save()
        return server
    }

    @discardableResult
    func update(id: UUID, label: String, address: String, username: String, password: String) throws -> SavedServer {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { throw SavedServerError.notFound }
        let hasExistingPassword = hasSavedPassword(for: id)
        let values = try validated(
            label: label,
            address: address,
            username: username,
            password: password,
            existingID: id,
            requirePassword: !hasExistingPassword
        )
        var server = servers[index]
        server.label = values.label
        server.address = values.address
        server.username = values.username
        if !password.isEmpty {
            try passwords.save(password: password, for: id, label: server.keychainLabel)
        } else if hasExistingPassword {
            try? passwords.setLabel(server.keychainLabel, for: id)
        }
        servers[index] = server
        save()
        return server
    }

    func remove(_ id: UUID) {
        try? passwords.deletePassword(for: id)
        servers.removeAll { $0.id == id }
        save()
    }

    /// Reads the saved password for a connect attempt.
    func passwordForConnect(_ id: UUID) throws -> String {
        guard server(id) != nil else { throw SavedServerError.notFound }
        guard let password = try passwords.password(for: id), !password.isEmpty else {
            throw SavedServerError.passwordMissing
        }
        return password
    }

    /// If exactly one saved login matches the server in the address, returns
    /// it. Used by Connect to Server… so a saved password is used when the
    /// server is not ambiguous.
    func matchingLogin(for rawAddress: String) -> SavedServer? {
        guard let parsed = ServerAddress.parse(rawAddress) else { return nil }
        let key = serverKey(parsed.url.absoluteString)
        let matches = servers.filter { serverKey($0.address) == key }
        return matches.count == 1 ? matches.first : nil
    }

    // MARK: - Private

    private struct ValidatedServer {
        let label: String
        let address: String
        let username: String
        let password: String
    }

    private func validated(
        label: String,
        address: String,
        username: String,
        password: String,
        existingID: UUID?,
        requirePassword: Bool = true
    ) throws -> ValidatedServer {
        let cleanedAddress = try normalizedAddress(address)
        let cleanedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedUsername.isEmpty else { throw SavedServerError.missingUsername }
        if requirePassword, password.isEmpty { throw SavedServerError.missingPassword }
        let key = duplicateKey(address: cleanedAddress, username: cleanedUsername)
        if servers.contains(where: { $0.id != existingID && duplicateKey(address: $0.address, username: $0.username) == key }) {
            throw SavedServerError.duplicate
        }
        return ValidatedServer(
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            address: cleanedAddress,
            username: cleanedUsername,
            password: password
        )
    }

    private func normalizedAddress(_ raw: String) throws -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SavedServerError.missingAddress }
        if !text.contains("://") {
            text = "smb://" + text
        }
        guard let rawURL = URL(string: text) else { throw SavedServerError.badAddress }
        if rawURL.user != nil || rawURL.password != nil {
            throw SavedServerError.credentialsInAddress
        }
        guard let parsed = ServerAddress.parse(text) else { throw SavedServerError.badAddress }
        guard var components = URLComponents(url: parsed.url, resolvingAgainstBaseURL: false) else {
            throw SavedServerError.badAddress
        }
        let scheme = components.scheme?.lowercased()
        components.scheme = scheme
        guard let normalized = components.url?.absoluteString else { throw SavedServerError.badAddress }
        return normalized
    }

    private func serverKey(_ address: String) -> String {
        var scheme = URL(string: address)?.scheme?.lowercased() ?? ""
        if scheme == "cifs" { scheme = "smb" }
        let rawName = ServerAddress.parse(address)?.displayName.lowercased() ?? address.lowercased()
        let serverName = rawName.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(scheme)|\(serverName)"
    }

    private func duplicateKey(address: String, username: String) -> String {
        "\(serverKey(address))|\(username.lowercased())"
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([SavedServer].self, from: data) else { return }
        servers = decoded
    }

    private func save() {
        let directory = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(servers) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}

/// Checks whether an existing `/Volumes` folder is already mounted from the
/// same server as `parsed`. A share name alone is not enough: two servers can
/// both have a share with the same name.
enum MountedServerCheck {
    static func existingFolder(for parsed: ServerAddress, volumesRoot: URL = URL(fileURLWithPath: "/Volumes", isDirectory: true)) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: parsed.folder.path) else { return nil }
        let volumeRoot = volumesRoot.appendingPathComponent(parsed.shareName, isDirectory: true)
        guard let values = try? volumeRoot.resourceValues(forKeys: [.volumeURLForRemountingKey]),
              let remount = values.volumeURLForRemounting,
              let mountedHost = remount.host?.lowercased(),
              let wantedHost = parsed.url.host?.lowercased() else { return nil }
        return mountedHost == wantedHost ? parsed.folder : nil
    }
}
