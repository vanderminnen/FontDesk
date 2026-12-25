import Foundation

struct FontSet: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var families: [String]
    var createdAt: Date
    /// Active sets keep their My Fonts fonts turned on. Inactive sets have
    /// their My Fonts fonts turned off and kept in FontDesk's inactive folder.
    var isActive: Bool

    init(id: UUID, name: String, families: [String], createdAt: Date, isActive: Bool = true) {
        self.id = id
        self.name = name
        self.families = families
        self.createdAt = createdAt
        self.isActive = isActive
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case families
        case createdAt
        case isActive
    }

    /// Sets saved by older versions have no `isActive` value. Their fonts are
    /// installed, so they load as active.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        families = try container.decode([String].self, forKey: .families)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
    }
}

@MainActor
final class FontSetStore: ObservableObject {
    @Published private(set) var sets: [FontSet] = []

    private let fileURL: URL

    init(storageDirectory: URL? = nil) {
        let directory: URL
        if let storageDirectory {
            directory = storageDirectory
        } else {
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("FontDesk", isDirectory: true)
        }
        fileURL = directory.appendingPathComponent("sets.json")
        load()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([FontSet].self, from: data) else { return }
        sets = decoded
    }

    private func save() {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(sets) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - Queries

    func set(_ id: UUID) -> FontSet? {
        sets.first { $0.id == id }
    }

    func contains(_ setID: UUID, family: String) -> Bool {
        sets.first { $0.id == setID }?.families.contains(family) ?? false
    }

    /// Names of fonts that belong to at least one active set.
    var activeFamilyNames: Set<String> {
        Set(sets.filter(\.isActive).flatMap(\.families))
    }

    // MARK: - Changes

    @discardableResult
    func createSet(named name: String) -> FontSet {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let newSet = FontSet(
            id: UUID(),
            name: cleaned.isEmpty ? "Untitled Set" : cleaned,
            families: [],
            createdAt: Date(),
            isActive: true
        )
        sets.append(newSet)
        save()
        return newSet
    }

    func rename(_ id: UUID, to name: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let index = sets.firstIndex(where: { $0.id == id }) else { return }
        sets[index].name = cleaned
        save()
    }

    func setActive(_ id: UUID, _ active: Bool) {
        guard let index = sets.firstIndex(where: { $0.id == id }), sets[index].isActive != active else { return }
        sets[index].isActive = active
        save()
    }

    func delete(_ id: UUID) {
        sets.removeAll { $0.id == id }
        save()
    }

    func add(_ family: String, to setID: UUID) {
        guard let index = sets.firstIndex(where: { $0.id == setID }) else { return }
        guard !sets[index].families.contains(family) else { return }
        sets[index].families.append(family)
        save()
    }

    func remove(_ family: String, from setID: UUID) {
        guard let index = sets.firstIndex(where: { $0.id == setID }) else { return }
        sets[index].families.removeAll { $0 == family }
        save()
    }

    /// Removes a font from every set, used when the font is removed from disk.
    func removeFamily(_ family: String) {
        var changed = false
        for index in sets.indices {
            if sets[index].families.contains(family) {
                sets[index].families.removeAll { $0 == family }
                changed = true
            }
        }
        if changed { save() }
    }
}
