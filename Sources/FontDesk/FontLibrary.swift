import AppKit
import Combine
import CoreText
import Foundation

enum FontSource: String, Codable, Sendable {
    case system
    case library
    case user
    case adobe

    var label: String {
        switch self {
        case .system: return "System"
        case .library: return "All Users"
        case .user: return "My Fonts"
        case .adobe: return "Adobe Fonts"
        }
    }

    var iconName: String {
        switch self {
        case .system: return "apple.logo"
        case .library: return "building.2"
        case .user: return "person"
        case .adobe: return "cloud"
        }
    }
}

struct FontFace: Identifiable, Hashable, Sendable {
    let id: String
    let style: String
    let postScriptName: String
    let url: URL?
    let source: FontSource
}

struct FontFamily: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let faces: [FontFace]
    let source: FontSource
    let urls: [URL]

    var stylesText: String {
        faces.count == 1 ? "1 style" : "\(faces.count) styles"
    }

    /// A good default face for showing the family name: Regular when available.
    var regularFaceName: String {
        if let regular = faces.first(where: { $0.style.caseInsensitiveCompare("Regular") == .orderedSame }) {
            return regular.postScriptName
        }
        if let book = faces.first(where: { $0.style.caseInsensitiveCompare("Book") == .orderedSame }) {
            return book.postScriptName
        }
        return faces.first?.postScriptName ?? name
    }
}

enum FontScanner {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    static var userFontsDirectory: URL {
        home.appendingPathComponent("Library/Fonts", isDirectory: true)
    }

    /// FontDesk keeps the files of inactive fonts here, outside ~/Library/Fonts,
    /// so other apps do not see them until they are turned on again.
    static var inactiveFontsDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("FontDesk", isDirectory: true)
            .appendingPathComponent("Inactive Fonts", isDirectory: true)
    }

    /// Font files in Adobe's Creative Cloud cache are controlled by Creative Cloud.
    static func isAdobeManaged(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return path.contains("/CoreSync/plugins/livetype/") || path.contains("/Application Support/Adobe/Fonts/")
    }

    static func source(for url: URL?) -> FontSource {
        guard let url else { return .system }
        let path = url.standardizedFileURL.path
        if isAdobeManaged(url) {
            return .adobe
        }
        if path.hasPrefix(userFontsDirectory.standardizedFileURL.path + "/") {
            return .user
        }
        if path.hasPrefix("/Library/Fonts/") {
            return .library
        }
        return .system
    }

    static func scan() -> [FontFamily] {
        let collection = CTFontCollectionCreateFromAvailableFonts(nil)
        guard let descriptors = CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor] else {
            return []
        }

        var facesByFamily: [String: [FontFace]] = [:]
        for descriptor in descriptors {
            guard let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String,
                  !family.isEmpty else { continue }

            let psName = (CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String) ?? family
            let style = (CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute) as? String) ?? "Regular"
            let url = CTFontDescriptorCopyAttribute(descriptor, kCTFontURLAttribute) as? URL

            if facesByFamily[family]?.contains(where: { $0.id == psName }) == true { continue }
            let face = FontFace(id: psName, style: style, postScriptName: psName, url: url, source: source(for: url))
            facesByFamily[family, default: []].append(face)
        }

        let priority: [FontSource: Int] = [.system: 0, .library: 1, .adobe: 2, .user: 3]

        return facesByFamily.map { family, faces in
            let sortedFaces = faces.sorted { $0.style.localizedStandardCompare($1.style) == .orderedAscending }
            let best = sortedFaces.max { (priority[$0.source] ?? 0) < (priority[$1.source] ?? 0) }
            var seen = Set<String>()
            let urls = sortedFaces.compactMap { $0.url }.filter { seen.insert($0.standardizedFileURL.path).inserted }
            return FontFamily(
                id: family,
                name: family,
                faces: sortedFaces,
                source: best?.source ?? .system,
                urls: urls
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

@MainActor
final class FontLibrary: ObservableObject {
    @Published private(set) var families: [FontFamily] = []

    private let scanner: () -> [FontFamily]

    init(scanner: @escaping () -> [FontFamily] = FontScanner.scan) {
        self.scanner = scanner
    }

    enum FontError: LocalizedError {
        case noValidFonts
        case notRemovable
        case operationFailed(String)

        var errorDescription: String? {
            switch self {
            case .noValidFonts:
                return "No supported font files were chosen. Use .otf, .ttf, .ttc or .otc files."
            case .notRemovable:
                return "This font is not a font from My Fonts. It cannot be removed here."
            case .operationFailed(let message):
                return message
            }
        }
    }

    var adobeCount: Int { families.filter { $0.source == .adobe }.count }
    var userCount: Int { families.filter { $0.source == .user }.count }
    var systemCount: Int { families.filter { $0.source == .system || $0.source == .library }.count }

    func refresh() {
        families = scanner()
    }

    private static let allowedExtensions: Set<String> = ["otf", "ttf", "ttc", "otc"]

    /// Copies font files you own into ~/Library/Fonts and registers them for your user.
    @discardableResult
    func addFontFiles(_ urls: [URL]) throws -> Int {
        let fm = FileManager.default
        let fontDir = FontScanner.userFontsDirectory
        try fm.createDirectory(at: fontDir, withIntermediateDirectories: true)

        var added = 0
        var failures: [String] = []
        var skipped: [String] = []

        for url in urls {
            guard Self.allowedExtensions.contains(url.pathExtension.lowercased()) else { continue }
            let destination = fontDir.appendingPathComponent(url.lastPathComponent)
            if fm.fileExists(atPath: destination.path) {
                skipped.append("\(url.lastPathComponent) is already in My Fonts.")
                continue
            }
            do {
                try fm.copyItem(at: url, to: destination)
                var cfError: Unmanaged<CFError>?
                let ok = CTFontManagerRegisterFontsForURL(destination as CFURL, .user, &cfError)
                if !ok {
                    let detail = cfError?.takeUnretainedValue().localizedDescription ?? "The font could not be registered."
                    try? fm.removeItem(at: destination)
                    failures.append("\(url.lastPathComponent): \(detail)")
                    continue
                }
                added += 1
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        refresh()

        if added == 0 {
            let messages = failures + skipped
            if messages.isEmpty { throw FontError.noValidFonts }
            throw FontError.operationFailed(messages.joined(separator: "\n"))
        }
        return added
    }

    /// Unregisters and moves a font from ~/Library/Fonts to the Trash.
    func removeUserFont(_ family: FontFamily) throws {
        guard family.source == .user else { throw FontError.notRemovable }
        let fm = FileManager.default
        let fontDirPath = FontScanner.userFontsDirectory.standardizedFileURL.path + "/"
        let targets = family.urls.filter { $0.standardizedFileURL.path.hasPrefix(fontDirPath) }
        guard !targets.isEmpty else { throw FontError.notRemovable }

        var failures: [String] = []
        for url in targets {
            CTFontManagerUnregisterFontsForURL(url as CFURL, .user, nil)
            do {
                try fm.trashItem(at: url, resultingItemURL: nil)
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        refresh()

        if !failures.isEmpty {
            throw FontError.operationFailed(failures.joined(separator: "\n"))
        }
    }
}
