import AppKit
import Security
import SwiftUI
import UniformTypeIdentifiers

// MARK: - WhatFontIs

/// One font match from WhatFontIs.com. The API returns these in order, from
/// the closest match to the least close.
struct IdentifiedFont: Decodable, Identifiable, Hashable {
    let title: String
    let url: String?
    let image: String?
    let type: String?
    let site: String?

    var id: String { "\(title)|\(url ?? "")" }
    var pageURL: URL? { url.flatMap { URL(string: $0) } }
    var previewURL: URL? { image.flatMap { URL(string: $0) } }
}

enum FindFontError: LocalizedError, Equatable {
    case unreadableImage
    case missingKey
    case rejectedKey
    case dailyLimit
    case noTextFound
    case imageTooLarge
    case unsupportedImage
    case serviceDown
    case badResponse
    case network
    case server(Int, String)
    case keychain(Int)

    var errorDescription: String? {
        switch self {
        case .unreadableImage:
            return "FontDesk could not read this picture. Use a PNG or JPEG image."
        case .missingKey:
            return "Add your WhatFontIs API key first."
        case .rejectedKey:
            return "WhatFontIs did not accept this API key. Check the key in your WhatFontIs account and save it again."
        case .dailyLimit:
            return "This API key reached its limit of 200 checks for today. Try again tomorrow."
        case .noTextFound:
            return "No letters were found in the picture. Use a close crop of the text with clear contrast."
        case .imageTooLarge:
            return "The picture is too large for WhatFontIs. Use a smaller picture."
        case .unsupportedImage:
            return "WhatFontIs could not read this picture type. Use a PNG or JPEG image."
        case .serviceDown:
            return "WhatFontIs is down right now (error 420). Try again later."
        case .badResponse:
            return "WhatFontIs sent an answer that FontDesk could not read. Try again."
        case .network:
            return "Could not reach WhatFontIs.com. Check your internet connection and try again."
        case .server(let code, let message):
            let detail = message.isEmpty ? "" : " \(message)"
            return "WhatFontIs could not check this picture (error \(code)).\(detail)"
        case .keychain(let code):
            return "The API key could not be saved in your Keychain (error \(code))."
        }
    }
}

/// Sends a picture to WhatFontIs.com and reads the list of matching fonts.
/// Free WhatFontIs accounts can make 200 checks a day with an API key.
enum WhatFontIsService {
    static let homeURL = URL(string: "https://www.whatfontis.com/")!
    static let endpoint = URL(string: "https://www.whatfontis.com/api2/")!

    private static func formEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
    }

    static func identify(
        imageData: Data,
        apiKey: String,
        limit: Int = 10,
        mode: String = "fast"
    ) async throws -> [IdentifiedFont] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw FindFontError.missingKey }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let body = [
            "API_KEY=\(formEncode(key))",
            "IMAGEBASE64=1",
            "urlimagebase64=\(formEncode(imageData.base64EncodedString()))",
            "limit=\(limit)",
            "mode=\(formEncode(mode))"
        ].joined(separator: "&")
        request.httpBody = Data(body.utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw FindFontError.network
        }
        guard let http = response as? HTTPURLResponse else { throw FindFontError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw error(for: http.statusCode, body: String(data: data, encoding: .utf8) ?? "")
        }
        do {
            return try JSONDecoder().decode([IdentifiedFont].self, from: data)
        } catch {
            throw FindFontError.badResponse
        }
    }

    private static func error(for status: Int, body: String) -> FindFontError {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        switch status {
        case 409:
            return .rejectedKey
        case 429:
            return .dailyLimit
        case 420:
            return .serviceDown
        case 422:
            if lower.contains("textbox") || lower.contains("character") { return .noTextFound }
            if lower.contains("size") { return .imageTooLarge }
            if lower.contains("type") { return .unsupportedImage }
            return .server(status, firstLine(text))
        default:
            return .server(status, firstLine(text))
        }
    }

    private static func firstLine(_ text: String) -> String {
        let line = text.components(separatedBy: .newlines).first ?? text
        return String(line.prefix(160))
    }

    /// Reads a picture and makes a JPEG copy for WhatFontIs. The copy has no
    /// more than 1600 pixels on its longest side, so the upload stays small.
    @MainActor
    static func prepareImage(from url: URL) throws -> Data {
        guard let raw = try? Data(contentsOf: url),
              let image = NSImage(data: raw),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw FindFontError.unreadableImage
        }
        let pixelWidth = cg.width
        let pixelHeight = cg.height
        guard pixelWidth > 0, pixelHeight > 0 else { throw FindFontError.unreadableImage }

        let maxSide: CGFloat = 1600
        let scale = min(1, maxSide / CGFloat(max(pixelWidth, pixelHeight)))
        let width = max(1, Int((CGFloat(pixelWidth) * scale).rounded()))
        let height = max(1, Int((CGFloat(pixelHeight) * scale).rounded()))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else {
            throw FindFontError.unreadableImage
        }
        rep.size = NSSize(width: width, height: height)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        image.draw(
            in: NSRect(x: 0, y: 0, width: width, height: height),
            from: .zero,
            operation: .sourceOver,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()

        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else {
            throw FindFontError.unreadableImage
        }
        return jpeg
    }
}

/// Stores the WhatFontIs API key as a generic password in the macOS Keychain.
struct WhatFontIsKeyStore {
    var service = "FontDesk WhatFontIs API Key"
    private let account = "whatfontis"

    func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else { return nil }
        return key
    }

    func save(_ rawKey: String) throws {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw FindFontError.missingKey }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let changes: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrLabel as String: "FontDesk WhatFontIs API key"
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var item = query
            item.merge(changes) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw FindFontError.keychain(Int(addStatus)) }
        } else if updateStatus != errSecSuccess {
            throw FindFontError.keychain(Int(updateStatus))
        }
    }
}

// MARK: - Sheet

/// Sheet that uploads a picture of text to WhatFontIs.com and lists the fonts
/// that look like it. The user can open an installed match, or search the
/// match name in the Google Fonts and Adobe Fonts windows.
struct FindFontFromImageSheet: View {
    @EnvironmentObject private var library: FontLibrary

    let onClose: () -> Void
    let onSearchGoogle: (String) -> Void
    let onSearchAdobe: (String) -> Void
    let onShowFamily: (String) -> Void

    @State private var keyLoaded = false
    @State private var apiKey = ""
    @State private var editingKey = false
    @State private var keyDraft = ""
    @State private var keyError: String?

    @State private var imageData: Data?
    @State private var imageName: String?
    @State private var imageError: String?
    @State private var isDropTarget = false

    @State private var isSearching = false
    @State private var didSearch = false
    @State private var matches: [IdentifiedFont] = []
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?

    private var hasKey: Bool { !apiKey.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !keyLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !hasKey || editingKey {
                keyView
            } else {
                finderView
            }
            Divider()
            footer
        }
        .frame(width: 960, height: 680)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            apiKey = WhatFontIsKeyStore().load() ?? ""
            keyLoaded = true
        }
        .onDisappear {
            searchTask?.cancel()
        }
    }

    // MARK: Header and footer

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "text.viewfinder")
                .font(.title2)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Find Font from Image")
                    .font(.title2.weight(.bold))
                Text("Upload a picture of text. FontDesk lists fonts that look like it and checks if they are on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Link("Font matches by WhatFontIs.com", destination: WhatFontIsService.homeURL)
                .font(.caption)
            Spacer()
            if keyLoaded && hasKey && !editingKey {
                Button("Change API Key…") {
                    keyDraft = ""
                    keyError = nil
                    editingKey = true
                }
                .controlSize(.small)
                .help("Paste a different WhatFontIs API key")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    // MARK: API key

    private var keyView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label("Connect WhatFontIs", systemImage: "key.fill")
                    .font(.headline)
                Text("FontDesk uses WhatFontIs.com to find fonts that match your picture. WhatFontIs has a free API key for personal use. An API key is a private code that lets FontDesk send pictures to WhatFontIs for you.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Open WhatFontIs.com and sign up for a free account.")
                    Text("2. Open your account menu, then MCP & Credits → API Keys & Credits.")
                    Text("3. Click Generate primary key and paste the key here.")
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    SecureField("WhatFontIs API key", text: $keyDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { saveKey() }
                    Button("Save Key") { saveKey() }
                        .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .frame(maxWidth: 560)
                if let keyError {
                    Text(keyError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Button {
                        NSWorkspace.shared.open(WhatFontIsService.homeURL)
                    } label: {
                        Label("Open WhatFontIs.com", systemImage: "safari")
                    }
                    if hasKey {
                        Button("Cancel") {
                            keyDraft = ""
                            keyError = nil
                            editingKey = false
                        }
                    }
                }
                Text("Free accounts get 200 checks a day. FontDesk saves the key in your Mac's Keychain and does not write it to a FontDesk file.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Picture and matches

    private var finderView: some View {
        VStack(alignment: .leading, spacing: 12) {
            dropZone
            HStack(spacing: 10) {
                Button {
                    findFonts()
                } label: {
                    Label("Find Fonts", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(imageData == nil || isSearching)
                .help("Send the picture to WhatFontIs.com and list the closest fonts")
                if isSearching {
                    ProgressView()
                        .controlSize(.small)
                    Text("Looking for matches…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let imageError {
                    Label(imageError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            if let searchError {
                Label(searchError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            resultsSection
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var dropZone: some View {
        VStack(spacing: 8) {
            if let imageData, let picture = NSImage(data: imageData) {
                Image(nsImage: picture)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                Text("Drag a picture of text here, or choose one.")
                    .font(.callout)
                Text("A clear picture of one line of text works best.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("Choose Image…") { chooseImage() }
                    .controlSize(.small)
                if let imageName {
                    Text(imageName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isDropTarget ? Color.accentColor : Color(nsColor: .separatorColor),
                    style: StrokeStyle(lineWidth: isDropTarget ? 2 : 1, dash: imageData == nil ? [6, 4] : [])
                )
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTarget) { providers in
            loadDropped(providers)
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        if didSearch {
            VStack(alignment: .leading, spacing: 6) {
                Text(matchCountTitle)
                    .font(.headline)
                if matches.isEmpty {
                    Text("No font came close to your picture. Try a sharper, tighter crop of one line of text.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(matches) { match in
                                FindFontMatchRow(
                                    match: match,
                                    installedFamily: installedFamily(for: match),
                                    onShowFamily: onShowFamily,
                                    onSearchGoogle: onSearchGoogle,
                                    onSearchAdobe: onSearchAdobe
                                )
                                Divider()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var matchCountTitle: String {
        if matches.isEmpty { return "No Matches" }
        return matches.count == 1 ? "1 Match" : "\(matches.count) Matches"
    }

    // MARK: Actions

    private func installedFamily(for match: IdentifiedFont) -> FontFamily? {
        let wanted = Self.normalizedName(match.title)
        guard !wanted.isEmpty else { return nil }
        return library.families.first { Self.normalizedName($0.name) == wanted }
    }

    private static func normalizedName(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func saveKey() {
        let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try WhatFontIsKeyStore().save(key)
            apiKey = key
            keyDraft = ""
            keyError = nil
            editingKey = false
            resetResults()
        } catch {
            keyError = errorMessage(error)
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Picture of Text"
        panel.message = "Pick a picture that shows the text you want to identify."
        panel.prompt = "Use Picture"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadImage(url)
    }

    private func loadDropped(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let itemURL = item as? URL {
                url = itemURL
            }
            guard let url else { return }
            DispatchQueue.main.async {
                loadImage(url)
            }
        }
        return true
    }

    private func loadImage(_ url: URL) {
        do {
            let data = try WhatFontIsService.prepareImage(from: url)
            imageData = data
            imageName = url.lastPathComponent
            imageError = nil
            resetResults()
        } catch {
            imageError = errorMessage(error)
        }
    }

    private func resetResults() {
        searchTask?.cancel()
        searchTask = nil
        isSearching = false
        didSearch = false
        matches = []
        searchError = nil
    }

    private func findFonts() {
        guard let imageData else { return }
        let key = apiKey
        guard !key.isEmpty else {
            editingKey = true
            return
        }
        resetResults()
        isSearching = true
        searchTask = Task { @MainActor in
            do {
                let found = try await WhatFontIsService.identify(imageData: imageData, apiKey: key)
                guard !Task.isCancelled else { return }
                matches = found
                didSearch = true
                isSearching = false
            } catch is CancellationError {
                // The sheet closed or the picture changed.
            } catch {
                guard !Task.isCancelled else { return }
                matches = []
                didSearch = false
                searchError = errorMessage(error)
                isSearching = false
            }
        }
    }

    private func errorMessage(_ error: Error) -> String {
        if let findError = error as? FindFontError {
            return findError.errorDescription ?? "Something went wrong."
        }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

/// One match row. Shows a preview of the font, its name, and the actions the
/// user can take next.
private struct FindFontMatchRow: View {
    let match: IdentifiedFont
    let installedFamily: FontFamily?
    let onShowFamily: (String) -> Void
    let onSearchGoogle: (String) -> Void
    let onSearchAdobe: (String) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            AsyncImage(url: match.previewURL) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "character.cursor.ibeam")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 130, height: 44)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            VStack(alignment: .leading, spacing: 2) {
                Text(match.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let installedFamily {
                    Label("On this Mac: \(installedFamily.name)", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let installedFamily {
                Button("Show in FontDesk") { onShowFamily(installedFamily.id) }
                    .controlSize(.small)
                    .help("Open this font in FontDesk")
            }
            Button("Google Fonts") { onSearchGoogle(match.title) }
                .controlSize(.small)
                .help("Search this name in Google Fonts inside FontDesk")
            Button("Adobe Fonts") { onSearchAdobe(match.title) }
                .controlSize(.small)
                .help("Search this name in Adobe Fonts inside FontDesk")
            if let url = match.pageURL {
                Link("WhatFontIs", destination: url)
                    .controlSize(.small)
                    .help("Open this font on WhatFontIs.com in your default web browser")
            }
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        [match.type, match.site]
            .compactMap { value -> String? in
                guard let value, !value.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                return value
            }
            .joined(separator: " · ")
    }
}
