import Combine
import CoreText
import Foundation

enum FolderLocation: String {
    case thisMac
    case externalDrive
    case server
    case unknown

    var label: String {
        switch self {
        case .thisMac: return "This Mac"
        case .externalDrive: return "External Drive"
        case .server: return "Server"
        case .unknown: return "Folder"
        }
    }

    var iconName: String {
        switch self {
        case .thisMac: return "folder"
        case .externalDrive: return "externaldrive"
        case .server: return "network"
        case .unknown: return "folder"
        }
    }
}

struct FontFolder: Identifiable, Codable, Hashable {
    var id: UUID
    var path: String
    var name: String
    var addedAt: Date
}

struct FolderFontFace: Identifiable {
    let id: String
    let style: String
    let postScriptName: String
    let fileURL: URL
    let descriptor: CTFontDescriptor

    var fontSource: PreviewFontSource { .file(descriptor) }
}

extension FolderFontFace: Hashable {
    static func == (lhs: FolderFontFace, rhs: FolderFontFace) -> Bool {
        lhs.id == rhs.id && lhs.fileURL.standardizedFileURL == rhs.fileURL.standardizedFileURL
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(fileURL.standardizedFileURL)
    }
}

struct FolderFont: Identifiable, Hashable {
    let id: String
    let family: String
    let faces: [FolderFontFace]

    var stylesText: String {
        faces.count == 1 ? "1 style" : "\(faces.count) styles"
    }

    var regularFace: FolderFontFace? {
        faces.first { $0.style.caseInsensitiveCompare("Regular") == .orderedSame }
            ?? faces.first { $0.style.caseInsensitiveCompare("Book") == .orderedSame }
            ?? faces.first
    }

    var fileURLs: [URL] {
        var seen = Set<String>()
        return faces.map(\.fileURL).filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    /// Font files in Adobe's Creative Cloud font cache are managed by Creative
    /// Cloud, so FontDesk never copies or installs them.
    var isAdobeManaged: Bool {
        faces.contains { FontScanner.isAdobeManaged($0.fileURL) }
    }
}

struct FolderScanResult {
    let fonts: [FolderFont]
    let filesScanned: Int
    let unreadableFiles: Int
    let location: FolderLocation
}

enum FolderState {
    case scanning
    case loaded(FolderScanResult)
    case unavailable(String)
}

enum FontFolderError: Error {
    case unavailable

    var message: String {
        switch self {
        case .unavailable:
            return "The folder cannot be opened. If it is on a server or an external drive, connect it first, then scan again."
        }
    }
}

// MARK: - Scanner

enum FontFolderScanner {
    static let fontExtensions: Set<String> = ["otf", "ttf", "ttc", "otc"]

    /// Walks a folder and reads the font files it finds. The files are only
    /// read, never copied, changed or installed.
    static func scan(directory: URL) -> Result<FolderScanResult, FontFolderError> {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .failure(.unavailable)
        }

        let values = try? directory.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsInternalKey])
        let isLocal = values?.volumeIsLocal ?? true
        let isInternal = values?.volumeIsInternal ?? false
        let location: FolderLocation = !isLocal ? .server : (isInternal ? .thisMac : .externalDrive)

        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey]
        let options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]

        var filesScanned = 0
        var unreadable = 0
        var facesByFamily: [String: [FolderFontFace]] = [:]

        if let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: options,
            errorHandler: { _, _ in true }
        ) {
            for case let fileURL as URL in enumerator {
                guard fontExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
                filesScanned += 1

                let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fileURL as CFURL) as? [CTFontDescriptor] ?? []
                if descriptors.isEmpty {
                    unreadable += 1
                    continue
                }

                for descriptor in descriptors {
                    guard let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String,
                          !family.isEmpty else { continue }
                    let psName = (CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String) ?? family
                    let style = (CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute) as? String) ?? "Regular"
                    if facesByFamily[family]?.contains(where: { $0.id == psName }) == true { continue }
                    facesByFamily[family, default: []].append(
                        FolderFontFace(id: psName, style: style, postScriptName: psName, fileURL: fileURL, descriptor: descriptor)
                    )
                }
            }
        }

        let fonts: [FolderFont] = facesByFamily.map { family, faces in
            FolderFont(
                id: family,
                family: family,
                faces: faces.sorted { $0.style.localizedStandardCompare($1.style) == .orderedAscending }
            )
        }
        .sorted { $0.family.localizedStandardCompare($1.family) == .orderedAscending }

        return .success(FolderScanResult(
            fonts: fonts,
            filesScanned: filesScanned,
            unreadableFiles: unreadable,
            location: location
        ))
    }
}

// MARK: - Store

@MainActor
final class FontFolderStore: ObservableObject {
    @Published private(set) var folders: [FontFolder] = []
    @Published private(set) var states: [UUID: FolderState] = [:]
    /// Goes up each time a scan finishes, so views can react to new results.
    @Published private(set) var scanGeneration = 0

    private let fileURL: URL
    private var scanTokens: [UUID: UUID] = [:]

    init(storageDirectory: URL? = nil) {
        let directory: URL
        if let storageDirectory {
            directory = storageDirectory
        } else {
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("FontDesk", isDirectory: true)
        }
        fileURL = directory.appendingPathComponent("folders.json")
        load()
        rescanAll()
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([FontFolder].self, from: data) else { return }
        folders = decoded
    }

    private func save() {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(folders) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: Queries

    func folder(_ id: UUID) -> FontFolder? {
        folders.first { $0.id == id }
    }

    func state(for id: UUID) -> FolderState? {
        states[id]
    }

    func result(for id: UUID) -> FolderScanResult? {
        if case .loaded(let result)? = states[id] { return result }
        return nil
    }

    func fonts(for id: UUID) -> [FolderFont] {
        result(for: id)?.fonts ?? []
    }

    func font(folderID: UUID, family: String) -> FolderFont? {
        fonts(for: folderID).first { $0.family == family }
    }

    func isDuplicate(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return folders.contains { URL(fileURLWithPath: $0.path).standardizedFileURL.path == path }
    }

    // MARK: Changes

    /// Adds a folder to the list and starts a scan. Returns nil when the URL is
    /// not a folder or the folder is already in the list.
    @discardableResult
    func addFolder(url: URL) -> FontFolder? {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
        guard !isDuplicate(url) else { return nil }

        let standardized = url.standardizedFileURL
        let name = standardized.lastPathComponent.isEmpty ? standardized.path : standardized.lastPathComponent
        let folder = FontFolder(id: UUID(), path: standardized.path, name: name, addedAt: Date())
        folders.append(folder)
        save()
        rescan(folder.id)
        return folder
    }

    func removeFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        states[id] = nil
        scanTokens[id] = nil
        save()
    }

    func rescan(_ id: UUID) {
        guard let folder = folders.first(where: { $0.id == id }) else { return }
        let token = UUID()
        scanTokens[id] = token
        states[id] = .scanning
        let url = URL(fileURLWithPath: folder.path, isDirectory: true)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = FontFolderScanner.scan(directory: url)
            DispatchQueue.main.async {
                self?.finishScan(folderID: id, token: token, outcome: outcome)
            }
        }
    }

    func rescanAll() {
        for folder in folders {
            rescan(folder.id)
        }
    }

    private func finishScan(folderID: UUID, token: UUID, outcome: Result<FolderScanResult, FontFolderError>) {
        // Ignore a result when a newer scan for the same folder has started.
        guard scanTokens[folderID] == token, folders.contains(where: { $0.id == folderID }) else { return }
        switch outcome {
        case .success(let result):
            states[folderID] = .loaded(result)
        case .failure(let error):
            states[folderID] = .unavailable(error.message)
        }
        scanGeneration += 1
    }
}

// MARK: - Server address

/// Turns a server address like `smb://server/share/fonts` into the place where
/// macOS mounts that share (for example `/Volumes/share/fonts`).
struct ServerAddress: Equatable {
    let url: URL
    let folder: URL
    let displayName: String
    let shareName: String
    let subpath: [String]

    static let supportedSchemes: Set<String> = ["smb", "cifs", "afp", "nfs", "webdav", "webdavs"]

    static func parse(_ raw: String) -> ServerAddress? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            text = "smb://" + text
        }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              supportedSchemes.contains(scheme),
              let host = url.host,
              !host.isEmpty else { return nil }

        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let share = parts.first else { return nil }
        let subpath = Array(parts.dropFirst())

        var folder = URL(fileURLWithPath: "/Volumes", isDirectory: true).appendingPathComponent(share, isDirectory: true)
        for part in subpath {
            folder.appendPathComponent(part, isDirectory: true)
        }
        return ServerAddress(
            url: url,
            folder: folder,
            displayName: "\(host)/\(parts.joined(separator: "/"))",
            shareName: share,
            subpath: subpath
        )
    }

    /// Finds the mounted folder after Finder connects. macOS may mount the
    /// share under a different name (for example `Fonts 1`) when the name is
    /// already in use, so new volumes are checked first. After a short wait,
    /// volumes with a similar name are accepted as well.
    func mountedFolder(
        existingVolumes: Set<String>,
        includeSimilarNames: Bool,
        volumesRoot: URL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
    ) -> URL? {
        let fm = FileManager.default
        guard let volumes = try? fm.contentsOfDirectory(atPath: volumesRoot.path) else { return nil }
        var candidates = volumes.filter { !existingVolumes.contains($0) }
        if includeSimilarNames {
            candidates += volumes.filter { volume in
                existingVolumes.contains(volume)
                    && (volume == shareName || volume.hasPrefix(shareName + " ") || volume.hasPrefix(shareName + "-"))
            }
        }
        for volume in candidates {
            var candidate = volumesRoot.appendingPathComponent(volume, isDirectory: true)
            for part in subpath {
                candidate.appendPathComponent(part, isDirectory: true)
            }
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }
}
