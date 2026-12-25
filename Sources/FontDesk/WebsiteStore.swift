import Combine
import Foundation

/// A font website that the user adds as a source. FontDesk does not download
/// fonts from these websites. It opens them in the browser and can search the
/// site when the user gives a search address with a {query} placeholder.
struct FontWebsite: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    /// Normalized website address, for example https://example.com
    var address: String
    /// Optional search address with {query} where the font name goes.
    var searchTemplate: String?
    var addedAt: Date

    var openURL: URL? { URL(string: address) }

    var canSearch: Bool { searchTemplate != nil }

    /// Builds the search address for a font name. Returns nil when the website
    /// has no search address or the query is empty.
    func searchURL(for query: String) -> URL? {
        guard let template = searchTemplate else { return nil }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed
        return URL(string: template.replacingOccurrences(of: WebsiteAddress.queryPlaceholder, with: encoded))
    }
}

enum WebsiteStoreError: LocalizedError, Equatable {
    case missingName
    case badAddress
    case badSearchAddress
    case duplicateAddress
    case notFound

    var errorDescription: String? {
        switch self {
        case .missingName:
            return "Give this website a name."
        case .badAddress:
            return "That website address is not valid. Use an address like https://example.com."
        case .badSearchAddress:
            return "The search address must start with http:// or https:// and include {query} where the font name goes, for example https://example.com/search?q={query}."
        case .duplicateAddress:
            return "You already added this website."
        case .notFound:
            return "This website is no longer in your list."
        }
    }
}

enum WebsiteAddress {
    static let queryPlaceholder = "{query}"

    /// Adds https:// when no scheme is given and checks that the result is an
    /// http or https address with a host.
    static func normalizeWebsite(_ raw: String) -> String? {
        guard let candidate = candidateAddress(raw, requirePlaceholder: false) else { return nil }
        return URL(string: candidate)?.absoluteString
    }

    /// Returns nil for a blank value or a value that is not a valid search
    /// address. A valid search address is an http or https address that
    /// contains {query}.
    static func normalizeSearchTemplate(_ raw: String) -> String? {
        candidateAddress(raw, requirePlaceholder: true)
    }

    /// Key used to find duplicate entries. The scheme, letter case of the host
    /// and trailing slashes do not make a different website.
    static func duplicateKey(_ address: String) -> String {
        guard let url = URL(string: address), let host = url.host?.lowercased() else {
            return address.lowercased()
        }
        var path = url.path
        while path.hasSuffix("/") { path.removeLast() }
        let query = url.query.map { "?\($0)" } ?? ""
        return host + path + query
    }

    private static func candidateAddress(_ raw: String, requirePlaceholder: Bool) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var candidate = text
        if let range = candidate.range(of: "://") {
            let scheme = candidate[..<range.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else { return nil }
        } else {
            candidate = "https://" + candidate
        }
        if requirePlaceholder, !candidate.contains(queryPlaceholder) {
            return nil
        }
        let test = candidate.replacingOccurrences(of: queryPlaceholder, with: "test")
        guard !test.contains(" "),
              let url = URL(string: test),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else { return nil }
        return candidate
    }
}

@MainActor
final class WebsiteStore: ObservableObject {
    @Published private(set) var websites: [FontWebsite] = []

    private let storageURL: URL

    init(storageDirectory: URL? = nil) {
        let directory = storageDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FontDesk", isDirectory: true)
        storageURL = directory.appendingPathComponent("websites.json", isDirectory: false)
        load()
    }

    func website(_ id: UUID) -> FontWebsite? {
        websites.first { $0.id == id }
    }

    @discardableResult
    func add(name: String, address: String, searchAddress: String) throws -> FontWebsite {
        let values = try validated(name: name, address: address, searchAddress: searchAddress)
        let key = WebsiteAddress.duplicateKey(values.address)
        if websites.contains(where: { WebsiteAddress.duplicateKey($0.address) == key }) {
            throw WebsiteStoreError.duplicateAddress
        }
        let website = FontWebsite(
            id: UUID(),
            name: values.name,
            address: values.address,
            searchTemplate: values.searchTemplate,
            addedAt: Date()
        )
        websites.append(website)
        save()
        return website
    }

    @discardableResult
    func update(id: UUID, name: String, address: String, searchAddress: String) throws -> FontWebsite {
        guard let index = websites.firstIndex(where: { $0.id == id }) else { throw WebsiteStoreError.notFound }
        let values = try validated(name: name, address: address, searchAddress: searchAddress)
        let key = WebsiteAddress.duplicateKey(values.address)
        if websites.contains(where: { $0.id != id && WebsiteAddress.duplicateKey($0.address) == key }) {
            throw WebsiteStoreError.duplicateAddress
        }
        websites[index].name = values.name
        websites[index].address = values.address
        websites[index].searchTemplate = values.searchTemplate
        save()
        return websites[index]
    }

    func remove(_ id: UUID) {
        websites.removeAll { $0.id == id }
        save()
    }

    private func validated(name: String, address: String, searchAddress: String) throws -> (name: String, address: String, searchTemplate: String?) {
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty else { throw WebsiteStoreError.missingName }
        guard let normalizedAddress = WebsiteAddress.normalizeWebsite(address) else { throw WebsiteStoreError.badAddress }
        let trimmedSearch = searchAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let template: String?
        if trimmedSearch.isEmpty {
            template = nil
        } else if let normalizedSearch = WebsiteAddress.normalizeSearchTemplate(trimmedSearch) {
            template = normalizedSearch
        } else {
            throw WebsiteStoreError.badSearchAddress
        }
        return (cleanedName, normalizedAddress, template)
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([FontWebsite].self, from: data) else { return }
        websites = decoded
    }

    private func save() {
        let directory = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(websites) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
