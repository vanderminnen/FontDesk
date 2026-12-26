import Foundation

/// Which font is selected. A font is either an installed family from the main
/// library or a family found inside one of the scanned folders.
enum FontReference: Hashable {
    case library(String)
    case folder(UUID, String)
}

/// Shared preview state. The main window and the separate preview window both
/// read and write it, so selecting a font, changing its style or typing sample
/// text stays in sync in both places. The values are saved in UserDefaults, so
/// FontDesk opens with the same font, style, text and size after a relaunch.
@MainActor
final class PreviewModel: ObservableObject {
    static let sampleText = "The quick brown fox jumps over the lazy dog."
    static let defaultSize: Double = 56
    static let minSize: Double = 18
    static let maxSize: Double = 144

    private enum Keys {
        static let selection = "preview.selection"
        static let faceID = "preview.faceID"
        static let text = "preview.text"
        static let size = "preview.size"
    }

    private struct StoredSelection: Codable {
        var folderID: UUID?
        var family: String
    }

    private let defaults: UserDefaults

    @Published var selection: FontReference? { didSet { saveSelection() } }
    @Published var faceID: String? { didSet { saveFaceID() } }
    @Published var text: String = PreviewModel.sampleText { didSet { saveText() } }
    @Published var size: Double = PreviewModel.defaultSize { didSet { saveSize() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        restore()
    }

    func useSampleText() {
        text = PreviewModel.sampleText
    }

    // MARK: - Persistence

    private func restore() {
        if let data = defaults.data(forKey: Keys.selection),
           let stored = try? JSONDecoder().decode(StoredSelection.self, from: data) {
            if let folderID = stored.folderID {
                selection = .folder(folderID, stored.family)
            } else {
                selection = .library(stored.family)
            }
        }
        if let savedFace = defaults.string(forKey: Keys.faceID), !savedFace.isEmpty {
            faceID = savedFace
        }
        if let savedText = defaults.string(forKey: Keys.text) {
            text = savedText
        }
        let savedSize = defaults.double(forKey: Keys.size)
        if savedSize >= Self.minSize && savedSize <= Self.maxSize {
            size = savedSize
        }
    }

    private func saveSelection() {
        guard let selection else {
            defaults.removeObject(forKey: Keys.selection)
            return
        }
        let stored: StoredSelection
        switch selection {
        case .library(let family):
            stored = StoredSelection(folderID: nil, family: family)
        case .folder(let id, let family):
            stored = StoredSelection(folderID: id, family: family)
        }
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Keys.selection)
        }
    }

    private func saveFaceID() {
        if let faceID, !faceID.isEmpty {
            defaults.set(faceID, forKey: Keys.faceID)
        } else {
            defaults.removeObject(forKey: Keys.faceID)
        }
    }

    private func saveText() {
        defaults.set(text, forKey: Keys.text)
    }

    private func saveSize() {
        defaults.set(size, forKey: Keys.size)
    }
}
