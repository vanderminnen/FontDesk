import Combine
import CoreText
import Foundation

// MARK: - Models

/// One style of a Google font family, such as Regular (400) or Bold Italic (700i).
struct GoogleFontStyle: Identifiable, Hashable {
    let token: String
    let weight: Int
    let isItalic: Bool

    var id: String { token }

    var styleName: String {
        let base: String
        switch weight {
        case 100: base = "Thin"
        case 200: base = "ExtraLight"
        case 300: base = "Light"
        case 400: base = "Regular"
        case 500: base = "Medium"
        case 600: base = "SemiBold"
        case 700: base = "Bold"
        case 800: base = "ExtraBold"
        case 900: base = "Black"
        default: base = "Weight \(weight)"
        }
        if !isItalic { return base }
        return weight == 400 ? "Italic" : "\(base) Italic"
    }
}

/// One family from the Google Fonts catalog at fonts.google.com.
struct GoogleFont: Identifiable, Hashable {
    let name: String
    let category: String
    let styles: [GoogleFontStyle]
    let popularity: Int

    var id: String { name }

    var stylesText: String {
        styles.count == 1 ? "1 style" : "\(styles.count) styles"
    }

    /// A normal weight for previews. Regular is used when the family has it.
    var regularStyle: GoogleFontStyle? {
        styles.first { !$0.isItalic && $0.weight == 400 }
            ?? styles.first { !$0.isItalic }
            ?? styles.first
    }

    /// Query value for the Google Fonts CSS API, for example
    /// `Inter:ital,wght@0,400;0,700;1,400`.
    var cssQuery: String {
        Self.cssQuery(name: name, styles: styles)
    }

    static func cssQuery(name: String, styles: [GoogleFontStyle]) -> String {
        let normals = Array(Set(styles.filter { !$0.isItalic }.map(\.weight))).sorted()
        let italics = Array(Set(styles.filter { $0.isItalic }.map(\.weight))).sorted()
        if italics.isEmpty && normals == [400] {
            return name
        }
        let axes: [String]
        var tuples: [String] = []
        if !italics.isEmpty {
            axes = ["ital", "wght"]
            tuples = normals.map { "0,\($0)" } + italics.map { "1,\($0)" }
        } else {
            axes = ["wght"]
            tuples = normals.map { "\($0)" }
        }
        return "\(name):\(axes.joined(separator: ","))@\(tuples.joined(separator: ";"))"
    }

    /// Small query for downloading one style, used for the preview.
    static func cssQuery(name: String, style: GoogleFontStyle) -> String {
        if !style.isItalic && style.weight == 400 {
            return name
        }
        if style.isItalic {
            return "\(name):ital,wght@1,\(style.weight)"
        }
        return "\(name):wght@\(style.weight)"
    }
}

enum GoogleFontsError: LocalizedError {
    case network
    case badCatalog
    case badResponse
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .network:
            return "Could not reach fonts.google.com. Check your internet connection and try again."
        case .badCatalog:
            return "The Google Fonts list could not be read. Try again later."
        case .badResponse:
            return "Google Fonts did not return font files for this family."
        case .installFailed(let message):
            return message
        }
    }
}

// MARK: - Catalog parser

enum GoogleFontCatalogParser {
    /// Reads the catalog that fonts.google.com publishes at /metadata/fonts.
    static func parse(_ data: Data) throws -> [GoogleFont] {
        let jsonData = stripPrefix(data)
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let list = root["familyMetadataList"] as? [[String: Any]] else {
            throw GoogleFontsError.badCatalog
        }

        var fonts: [GoogleFont] = []
        fonts.reserveCapacity(list.count)
        for entry in list {
            guard let name = entry["family"] as? String, !name.isEmpty,
                  let fontDict = entry["fonts"] as? [String: Any] else { continue }
            var styles: [GoogleFontStyle] = []
            for key in fontDict.keys {
                if let style = style(fromToken: key) {
                    styles.append(style)
                }
            }
            if styles.isEmpty { continue }
            styles.sort { ($0.weight, $0.isItalic ? 1 : 0) < ($1.weight, $1.isItalic ? 1 : 0) }
            let category = (entry["category"] as? String) ?? "Font"
            let popularity = (entry["popularity"] as? Int) ?? Int.max
            fonts.append(GoogleFont(name: name, category: category, styles: styles, popularity: popularity))
        }
        guard !fonts.isEmpty else { throw GoogleFontsError.badCatalog }

        fonts.sort {
            if $0.popularity != $1.popularity { return $0.popularity < $1.popularity }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return fonts
    }

    /// Turns a metadata key like "400" or "700i" into a style. Keys that are
    /// not a common weight (100 to 900 in steps of 100) are not used.
    static func style(fromToken token: String) -> GoogleFontStyle? {
        var digits = token
        var italic = false
        if digits.hasSuffix("i") {
            italic = true
            digits.removeLast()
        }
        guard let weight = Int(digits), weight >= 100, weight <= 900, weight % 100 == 0 else { return nil }
        return GoogleFontStyle(token: "\(weight)\(italic ? "i" : "")", weight: weight, isItalic: italic)
    }

    /// Some Google endpoints start the JSON with the anti-hijack prefix )]}'
    static func stripPrefix(_ data: Data) -> Data {
        guard let text = String(data: data, encoding: .utf8) else { return data }
        let trimmed = text.drop { $0 == " " || $0 == "\n" || $0 == "\r" || $0 == "\t" }
        if trimmed.hasPrefix(")]}'") {
            return Data(trimmed.dropFirst(4).utf8)
        }
        return data
    }
}

// MARK: - CSS parser

struct GoogleCSSFace: Equatable {
    let style: String
    let weight: Int
    let url: URL
}

enum GoogleFontCSSParser {
    /// Reads the @font-face blocks that the Google Fonts CSS endpoint returns.
    static func parse(_ css: String) -> [GoogleCSSFace] {
        var faces: [GoogleCSSFace] = []
        for block in css.components(separatedBy: "@font-face").dropFirst() {
            guard let open = block.firstIndex(of: "{"),
                  let close = block[open...].firstIndex(of: "}") else { continue }
            let body = String(block[block.index(after: open)..<close])
            let style = value(of: "font-style", in: body) ?? "normal"
            let weight = Int(value(of: "font-weight", in: body) ?? "400") ?? 400
            guard let urlText = firstURL(in: body),
                  let url = URL(string: urlText),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else { continue }
            faces.append(GoogleCSSFace(style: style, weight: weight, url: url))
        }
        return faces
    }

    private static func value(of property: String, in body: String) -> String? {
        for part in body.split(separator: ";") {
            let pieces = part.split(separator: ":", maxSplits: 1)
            guard pieces.count == 2 else { continue }
            let key = pieces[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if key == property {
                return pieces[1].trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func firstURL(in body: String) -> String? {
        guard let range = body.range(of: "url(") else { return nil }
        let rest = body[range.upperBound...]
        guard let end = rest.firstIndex(of: ")") else { return nil }
        let raw = rest[..<end].trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        return raw.isEmpty ? nil : raw
    }
}

// MARK: - Network

enum GoogleFontsService {
    static let catalogURL = URL(string: "https://fonts.google.com/metadata/fonts")!
    static let websiteURL = URL(string: "https://fonts.google.com/")!

    /// The Google Fonts CSS endpoint returns TrueType file links for this
    /// user agent. Browsers get WOFF2 links instead, which macOS cannot install.
    static let cssUserAgent = "Mozilla/4.0"

    static func specimenURL(for familyName: String) -> URL? {
        let encoded = familyName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? familyName
        return URL(string: "https://fonts.google.com/specimen/\(encoded)")
    }

    static func cssURL(forQuery query: String) -> URL? {
        var components = URLComponents(string: "https://fonts.googleapis.com/css2")
        components?.queryItems = [URLQueryItem(name: "family", value: query)]
        return components?.url
    }

    static func fetchCatalogData() async throws -> Data {
        let request = URLRequest(url: catalogURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        return try await data(for: request)
    }

    static func fetchCSS(forQuery query: String) async throws -> [GoogleCSSFace] {
        guard let url = cssURL(forQuery: query) else { throw GoogleFontsError.badResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue(cssUserAgent, forHTTPHeaderField: "User-Agent")
        let data = try await data(for: request)
        let faces = GoogleFontCSSParser.parse(String(decoding: data, as: UTF8.self))
        guard !faces.isEmpty else { throw GoogleFontsError.badResponse }
        return faces
    }

    static func fetchFontFile(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        request.setValue(cssUserAgent, forHTTPHeaderField: "User-Agent")
        return try await data(for: request)
    }

    private static func data(for request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw GoogleFontsError.badResponse
            }
            return data
        } catch let error as GoogleFontsError {
            throw error
        } catch {
            throw GoogleFontsError.network
        }
    }
}

/// Network hooks for the Google Fonts store. Tests can replace them with stubs.
struct GoogleFontsNetwork {
    var fetchCatalog: () async throws -> Data
    var fetchCSS: (String) async throws -> [GoogleCSSFace]
    var fetchFont: (URL) async throws -> Data

    static let live = GoogleFontsNetwork(
        fetchCatalog: { try await GoogleFontsService.fetchCatalogData() },
        fetchCSS: { query in try await GoogleFontsService.fetchCSS(forQuery: query) },
        fetchFont: { url in try await GoogleFontsService.fetchFontFile(from: url) }
    )
}

// MARK: - Store

@MainActor
final class GoogleFontsStore: ObservableObject {
    enum CatalogState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    enum InstallState: Equatable {
        case working(String)
        case failed(String)
    }

    enum PreviewState {
        case loading
        case ready(PreviewFontSource)
        case failed
    }

    struct InstalledRecord: Codable, Hashable {
        let googleName: String
        var libraryFamilies: [String]
        let installedAt: Date
        /// Kept for a partial install so the browser can still show the warning
        /// after the app starts again.
        var notice: String?
    }

    static let catalogMaxAge: TimeInterval = 7 * 24 * 60 * 60

    @Published private(set) var catalog: [GoogleFont] = []
    @Published private(set) var catalogState: CatalogState = .idle
    @Published private(set) var catalogUpdatedAt: Date?
    @Published private(set) var catalogNote: String?
    @Published private(set) var isRefreshingCatalog = false
    @Published private(set) var installStates: [String: InstallState] = [:]
    @Published private(set) var installNotices: [String: String] = [:]
    @Published private(set) var previewStates: [String: PreviewState] = [:]
    @Published private(set) var installed: [InstalledRecord] = []

    private let storageDirectory: URL
    private let network: GoogleFontsNetwork
    private var previewTasks: [String: Task<Void, Never>] = [:]

    init(storageDirectory: URL? = nil, network: GoogleFontsNetwork = .live) {
        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else {
            self.storageDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("FontDesk", isDirectory: true)
        }
        self.network = network
        loadInstalled()
    }

    private var catalogFile: URL { storageDirectory.appendingPathComponent("google-fonts-catalog.json") }
    private var installedFile: URL { storageDirectory.appendingPathComponent("google-fonts-installed.json") }
    private var previewDirectory: URL { storageDirectory.appendingPathComponent("GoogleFontPreviews", isDirectory: true) }

    // MARK: Catalog

    private var cacheIsStale: Bool {
        guard let updated = catalogUpdatedAt else { return true }
        return Date().timeIntervalSince(updated) > Self.catalogMaxAge
    }

    /// Uses the saved list when it exists, then updates it from fonts.google.com
    /// when there is no saved list or the saved list is old.
    func prepareCatalog() async {
        loadCachedCatalog()
        if catalog.isEmpty || cacheIsStale {
            await refreshCatalog()
        }
    }

    func loadCachedCatalog() {
        guard catalog.isEmpty,
              let data = try? Data(contentsOf: catalogFile),
              let fonts = try? GoogleFontCatalogParser.parse(data),
              !fonts.isEmpty else { return }
        catalog = fonts
        catalogUpdatedAt = (try? catalogFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
        catalogState = .loaded
    }

    func refreshCatalog() async {
        guard !isRefreshingCatalog else { return }
        isRefreshingCatalog = true
        if catalog.isEmpty { catalogState = .loading }
        defer { isRefreshingCatalog = false }

        do {
            let data = try await network.fetchCatalog()
            let fonts = try GoogleFontCatalogParser.parse(data)
            catalog = fonts
            catalogUpdatedAt = Date()
            catalogState = .loaded
            catalogNote = nil
            try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            try? data.write(to: catalogFile, options: .atomic)
        } catch {
            if catalog.isEmpty {
                catalogState = .failed(Self.message(for: error))
            } else {
                catalogNote = "Could not refresh the list. Showing the saved list."
            }
        }
    }

    // MARK: Installed records

    private func loadInstalled() {
        guard let data = try? Data(contentsOf: installedFile) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        installed = (try? decoder.decode([InstalledRecord].self, from: data)) ?? []
    }

    private func saveInstalled() {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(installed) {
            try? data.write(to: installedFile, options: .atomic)
        }
    }

    private func recordInstalled(googleName: String, libraryFamilies: [String], notice: String?) {
        if let index = installed.firstIndex(where: { $0.googleName == googleName }) {
            installed[index].libraryFamilies = libraryFamilies
            installed[index].notice = notice
        } else {
            installed.append(InstalledRecord(googleName: googleName, libraryFamilies: libraryFamilies, installedAt: Date(), notice: notice))
        }
        saveInstalled()
    }

    // MARK: Queries

    func installedLibraryFamilies(for font: GoogleFont, in library: FontLibrary) -> [FontFamily] {
        guard let record = installed.first(where: { $0.googleName == font.name }) else { return [] }
        let names = Set(record.libraryFamilies)
        return library.families.filter { names.contains($0.id) && $0.source == .user }
    }

    func isInstalled(_ font: GoogleFont, in library: FontLibrary) -> Bool {
        !installedLibraryFamilies(for: font, in: library).isEmpty
    }

    /// Names of Google families that are installed in My Fonts right now.
    func installedGoogleNames(in library: FontLibrary) -> Set<String> {
        let present = Set(library.families.filter { $0.source == .user }.map(\.id))
        var names = Set<String>()
        for record in installed where record.libraryFamilies.contains(where: { present.contains($0) }) {
            names.insert(record.googleName)
        }
        return names
    }

    /// Library family names from this Google font that FontDesk turned off and
    /// keeps in its Inactive Fonts folder. Empty when the font is not held there.
    func turnedOffFamilyNames(for font: GoogleFont, store: InactiveFontStore = InactiveFontStore()) -> [String] {
        guard let record = installed.first(where: { $0.googleName == font.name }) else { return [] }
        let held = store.heldFamilyNames()
        return record.libraryFamilies.filter { held.contains($0) }
    }

    /// Google family names that FontDesk turned off and keeps in its Inactive
    /// Fonts folder.
    func turnedOffGoogleNames(store: InactiveFontStore = InactiveFontStore()) -> Set<String> {
        guard !installed.isEmpty else { return [] }
        let held = store.heldFamilyNames()
        guard !held.isEmpty else { return [] }
        var names = Set<String>()
        for record in installed where record.libraryFamilies.contains(where: { held.contains($0) }) {
            names.insert(record.googleName)
        }
        return names
    }

    /// The latest message for an installed family, also after a relaunch for a
    /// partial install.
    func installNotice(for font: GoogleFont) -> String? {
        installNotices[font.name] ?? installed.first { $0.googleName == font.name }?.notice
    }

    func isWorking(_ name: String) -> Bool {
        if case .working = installStates[name] { return true }
        return false
    }

    /// Library family names that came from Google Fonts and are still in My Fonts.
    func installedFamilyIDs(in library: FontLibrary) -> Set<String> {
        let present = Set(library.families.filter { $0.source == .user }.map(\.id))
        var ids = Set<String>()
        for record in installed {
            for id in record.libraryFamilies where present.contains(id) {
                ids.insert(id)
            }
        }
        return ids
    }

    func installedCount(in library: FontLibrary) -> Int {
        installedFamilyIDs(in: library).count
    }

    /// Returns the Google Fonts family name for an installed family in My Fonts.
    func googleName(forLibraryFamily id: String, in library: FontLibrary) -> String? {
        guard library.families.contains(where: { $0.id == id && $0.source == .user }) else { return nil }
        return installed.first { $0.libraryFamilies.contains(id) }?.googleName
    }

    /// Drops records for fonts that are no longer in My Fonts. Font ids in
    /// `keeping` are left alone, used for fonts that are inactive in FontDesk.
    func prune(with library: FontLibrary, keeping protected: Set<String> = []) {
        let present = Set(library.families.filter { $0.source == .user }.map(\.id))
        var changed = false
        var kept: [InstalledRecord] = []
        for var record in installed {
            let families = record.libraryFamilies.filter { present.contains($0) || protected.contains($0) }
            if families.count != record.libraryFamilies.count { changed = true }
            if !families.isEmpty {
                record.libraryFamilies = families
                kept.append(record)
            } else {
                changed = true
            }
        }
        guard changed else { return }
        installed = kept
        saveInstalled()
    }

    // MARK: Preview

    func previewState(for font: GoogleFont) -> PreviewState? {
        previewStates[font.name]
    }

    /// Fetches one style of the family into the preview cache so the browser
    /// can show the real typeface before the font is installed.
    func loadPreview(for font: GoogleFont) {
        guard previewStates[font.name] == nil else { return }
        guard let style = font.regularStyle else {
            previewStates[font.name] = .failed
            return
        }
        previewStates[font.name] = .loading
        let network = self.network
        let directory = self.previewDirectory
        previewTasks[font.name] = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let file = try await Self.previewFile(for: font, style: style, cacheDirectory: directory, network: network)
                guard !Task.isCancelled else { return }
                let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] ?? []
                guard let descriptor = descriptors.first else {
                    try? FileManager.default.removeItem(at: file)
                    self.previewStates[font.name] = .failed
                    return
                }
                self.previewStates[font.name] = .ready(.file(descriptor))
            } catch {
                if !Task.isCancelled { self.previewStates[font.name] = .failed }
            }
        }
    }

    /// Clears a failed or saved preview and tries again.
    func reloadPreview(for font: GoogleFont) {
        previewTasks[font.name]?.cancel()
        previewTasks[font.name] = nil
        previewStates[font.name] = nil
        if let style = font.regularStyle {
            try? FileManager.default.removeItem(at: previewCacheFile(for: font.name, style: style))
        }
        loadPreview(for: font)
    }

    private func previewCacheFile(for name: String, style: GoogleFontStyle) -> URL {
        previewDirectory.appendingPathComponent("\(Self.safeFileName(name))-\(style.token).ttf")
    }

    private static func previewFile(for font: GoogleFont, style: GoogleFontStyle, cacheDirectory: URL, network: GoogleFontsNetwork) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let file = cacheDirectory.appendingPathComponent("\(safeFileName(font.name))-\(style.token).ttf")

        if isValidFontFile(file) {
            // Mark as recently used so the cache cleanup keeps this file.
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return file
        }
        // Remove a broken or empty file from an earlier attempt.
        try? fm.removeItem(at: file)

        let faces = try await network.fetchCSS(GoogleFont.cssQuery(name: font.name, style: style))
        guard let face = faces.first else { throw GoogleFontsError.badResponse }
        let data = try await network.fetchFont(face.url)

        let temp = cacheDirectory.appendingPathComponent("download-\(UUID().uuidString).ttf")
        try data.write(to: temp, options: .atomic)
        guard isValidFontFile(temp) else {
            try? fm.removeItem(at: temp)
            throw GoogleFontsError.badResponse
        }
        if fm.fileExists(atPath: file.path) { try? fm.removeItem(at: file) }
        try fm.moveItem(at: temp, to: file)
        trimPreviewCache(in: cacheDirectory)
        return file
    }

    private static func isValidFontFile(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] else { return false }
        return !descriptors.isEmpty
    }

    /// Keeps the preview folder small by removing the least recently used files.
    private static func trimPreviewCache(in directory: URL, keeping limit: Int = 100) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]),
              files.count > limit else { return }
        let dated = files.map { url in
            (url, (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.1 < $1.1 }
        for (url, _) in dated.prefix(files.count - limit) {
            try? fm.removeItem(at: url)
        }
    }

    // MARK: Install

    /// Downloads all styles of a Google font from fonts.google.com and installs
    /// them into My Fonts (~/Library/Fonts).
    func install(_ font: GoogleFont, library: FontLibrary) async {
        if case .working = installStates[font.name] { return }
        installNotices[font.name] = nil
        installStates[font.name] = .working("Reading the style list…")

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("FontDesk-Google-\(UUID().uuidString)", isDirectory: true)

        do {
            let faces = try await network.fetchCSS(font.cssQuery)
            guard !faces.isEmpty else { throw GoogleFontsError.badResponse }
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tempDir) }

            var files: [URL] = []
            var psNames: [String] = []
            var seenNames = Set<String>()

            for (index, face) in faces.enumerated() {
                installStates[font.name] = .working("Downloading style \(index + 1) of \(faces.count)…")
                do {
                    let data = try await network.fetchFont(face.url)
                    let rawURL = tempDir.appendingPathComponent("download-\(index).ttf")
                    try data.write(to: rawURL)
                    let descriptors = CTFontManagerCreateFontDescriptorsFromURL(rawURL as CFURL) as? [CTFontDescriptor] ?? []
                    guard let descriptor = descriptors.first,
                          let psName = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
                          !psName.isEmpty else {
                        try? fm.removeItem(at: rawURL)
                        continue
                    }
                    if seenNames.contains(psName) {
                        try? fm.removeItem(at: rawURL)
                        continue
                    }
                    let dest = tempDir.appendingPathComponent(Self.safeFileName(psName) + ".ttf")
                    if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                    try fm.moveItem(at: rawURL, to: dest)
                    files.append(dest)
                    psNames.append(psName)
                    seenNames.insert(psName)
                } catch {
                    // Skip a style that could not be downloaded; install the rest.
                    continue
                }
            }

            guard !files.isEmpty else {
                throw GoogleFontsError.installFailed("Google Fonts did not return font files that macOS can use for \(font.name).")
            }

            installStates[font.name] = .working("Installing…")
            var added = 0
            var addError: Error?
            do {
                added = try library.addFontFiles(files)
            } catch {
                addError = error
            }

            let psSet = Set(psNames)
            let matched = library.families.filter { family in
                family.source == .user && family.faces.contains { psSet.contains($0.id) }
            }
            if let addError, matched.isEmpty {
                throw GoogleFontsError.installFailed(Self.message(for: addError))
            }
            guard !matched.isEmpty else {
                throw GoogleFontsError.installFailed("The font files were downloaded, but macOS did not add \(font.name) to My Fonts.")
            }

            let notice: String
            if added == 0 {
                notice = "Already in My Fonts."
            } else if added >= faces.count {
                notice = added == 1 ? "Added 1 style to My Fonts." : "Added \(added) styles to My Fonts."
            } else {
                notice = "Added \(added) of \(faces.count) styles to My Fonts."
            }
            // Keep a partial-install warning with the record so it is still
            // shown after the app starts again.
            let savedNotice = (added > 0 && added < faces.count) ? notice : nil
            recordInstalled(googleName: font.name, libraryFamilies: matched.map(\.id), notice: savedNotice)
            installStates[font.name] = nil
            installNotices[font.name] = notice
        } catch {
            try? fm.removeItem(at: tempDir)
            installStates[font.name] = .failed(Self.message(for: error))
        }
    }

    // MARK: Helpers

    private static func message(for error: Error) -> String {
        if let error = error as? GoogleFontsError {
            return error.localizedDescription
        }
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }

    /// Makes a file name that is safe on disk, keeping letters, digits, - and _.
    static func safeFileName(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        var result = ""
        for scalar in name.unicodeScalars {
            if allowed.contains(scalar) {
                result.unicodeScalars.append(scalar)
            } else {
                result.append("-")
            }
        }
        let trimmed = result.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "Font" : trimmed
    }
}
