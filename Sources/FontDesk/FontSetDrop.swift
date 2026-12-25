import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Type used for a font dragged from a FontDesk font list onto a font set.
    static let fontDeskDroppedFont = UTType(exportedAs: "local.fontdesk.dropped-font")
}

/// The fonts that travel with a drag. Fonts from the library carry a family
/// name. Fonts from a folder carry their file URLs, so FontDesk can copy them
/// into My Fonts before it adds them to the set.
struct FontDropPayload: Codable, Transferable, Sendable {
    var familyNames: [String] = []
    var fileURLs: [URL] = []

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .fontDeskDroppedFont)
    }
}

/// Collects the items of one drop. The item loaders can finish on any queue.
private final class DropCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var payloads: [FontDropPayload] = []
    private var files: [URL] = []

    func add(_ payload: FontDropPayload) {
        lock.lock()
        payloads.append(payload)
        lock.unlock()
    }

    func add(_ url: URL) {
        lock.lock()
        files.append(url)
        lock.unlock()
    }

    func take() -> ([FontDropPayload], [URL]) {
        lock.lock()
        defer { lock.unlock() }
        return (payloads, files)
    }
}

/// Handles drops on a font set row. It accepts fonts dragged from a FontDesk
/// font list and font files dragged from Finder.
final class FontSetDropDelegate: NSObject, DropDelegate, @unchecked Sendable {
    private let onDropFonts: (FontDropPayload) -> Bool
    private let onDropFiles: ([URL]) -> Bool
    private let setTargeted: (Bool) -> Void

    init(
        onDropFonts: @escaping (FontDropPayload) -> Bool,
        onDropFiles: @escaping ([URL]) -> Bool,
        setTargeted: @escaping (Bool) -> Void
    ) {
        self.onDropFonts = onDropFonts
        self.onDropFiles = onDropFiles
        self.setTargeted = setTargeted
    }

    func validateDrop(info: DropInfo) -> Bool {
        let ok = info.hasItemsConforming(to: [UTType.fontDeskDroppedFont, UTType.fileURL])
        if ok { setTargeted(true) }
        return ok
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) {
        setTargeted(false)
    }

    func performDrop(info: DropInfo) -> Bool {
        setTargeted(false)
        let providers = info.itemProviders(for: [UTType.fontDeskDroppedFont, UTType.fileURL])
        guard !providers.isEmpty else { return false }
        let collector = DropCollector()
        let group = DispatchGroup()
        let fontType = UTType.fontDeskDroppedFont.identifier
        let fileType = UTType.fileURL.identifier
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(fontType) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: fontType) { data, _ in
                    if let data, let payload = try? JSONDecoder().decode(FontDropPayload.self, from: data) {
                        collector.add(payload)
                    }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(fileType) {
                group.enter()
                provider.loadItem(forTypeIdentifier: fileType, options: nil) { item, _ in
                    if let url = Self.url(from: item) {
                        collector.add(url)
                    }
                    group.leave()
                }
            }
        }
        let delegate = self
        group.notify(queue: .main) {
            let (payloads, files) = collector.take()
            for payload in payloads {
                _ = delegate.onDropFonts(payload)
            }
            if !files.isEmpty {
                _ = delegate.onDropFiles(files)
            }
        }
        return true
    }

    private static func url(from item: NSSecureCoding?) -> URL? {
        if let url = item as? URL { return url }
        if let data = item as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        if let text = item as? String { return URL(string: text) }
        return nil
    }
}

/// Row for a font set in the sidebar. Drop fonts on the row to add them to
/// the set. The row shows a border while a drag is over it.
struct FontSetSidebarRow: View {
    let fontSet: FontSet
    let onDropFonts: (FontDropPayload) -> Bool
    let onDropFiles: ([URL]) -> Bool

    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 6) {
            Label {
                Text(fontSet.name)
                    .lineLimit(1)
            } icon: {
                Image(systemName: fontSet.isActive ? "bolt.fill" : "bolt.slash")
                    .foregroundStyle(fontSet.isActive ? Color.green : Color.secondary)
            }
            Spacer(minLength: 4)
            Text("\(fontSet.families.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isTargeted ? Color.accentColor.opacity(0.22) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(isTargeted ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .help(rowHelp)
        .tag(SidebarItem.set(fontSet.id))
        .contentShape(Rectangle())
        .onDrop(
            of: [UTType.fontDeskDroppedFont, UTType.fileURL],
            delegate: FontSetDropDelegate(
                onDropFonts: onDropFonts,
                onDropFiles: onDropFiles,
                setTargeted: { targeted in isTargeted = targeted }
            )
        )
    }

    private var rowHelp: String {
        let state = fontSet.isActive ? "Active font set" : "Inactive font set"
        return "\(state). Drag fonts here to add them to \"\(fontSet.name)\"."
    }
}

extension ContentView {
    // MARK: - Dragging fonts into font sets

    /// Adds fonts dropped on a font set in the sidebar. Fonts from a folder
    /// are copied into My Fonts first.
    @discardableResult
    func addDroppedFonts(_ payload: FontDropPayload, to fontSet: FontSet) -> Bool {
        var candidates: [String] = []
        for name in payload.familyNames where !candidates.contains(name) {
            candidates.append(name)
        }
        var errors: [String] = []
        let pending = candidates.filter { name in
            !sets.contains(fontSet.id, family: name)
                && !library.families.contains(where: { $0.name == name })
                && !inactiveFontNames.contains(name)
        }
        if !pending.isEmpty && !payload.fileURLs.isEmpty {
            do {
                _ = try library.addFontFiles(payload.fileURLs)
            } catch {
                errors.append(error.localizedDescription)
            }
            for name in userFamiliesMatching(payload.fileURLs).map(\.name) where !candidates.contains(name) {
                candidates.append(name)
            }
        }
        return finishDrop(candidates: candidates, errors: errors, into: fontSet)
    }

    /// Copies font files dropped from Finder into My Fonts and adds them to a font set.
    @discardableResult
    func addDroppedFontFiles(_ urls: [URL], to fontSet: FontSet) -> Bool {
        let allowed: Set<String> = ["otf", "ttf", "ttc", "otc"]
        let files = urls.filter { $0.isFileURL && allowed.contains($0.pathExtension.lowercased()) }
        guard !files.isEmpty else {
            alertInfo = InfoAlert(
                title: "Could Not Add Files",
                message: "Drop font files with the endings .otf, .ttf, .ttc or .otc on a font set. FontDesk copies them into My Fonts."
            )
            return true
        }
        var errors: [String] = []
        do {
            _ = try library.addFontFiles(files)
        } catch {
            errors.append(error.localizedDescription)
        }
        let names = userFamiliesMatching(files).map(\.name)
        return finishDrop(candidates: names, errors: errors, into: fontSet)
    }

    /// Families in My Fonts that use one of the given files.
    func userFamiliesMatching(_ urls: [URL]) -> [FontFamily] {
        let names = Set(urls.map(\.lastPathComponent))
        let directory = FontScanner.userFontsDirectory.standardizedFileURL.path + "/"
        return library.families.filter { family in
            family.source == .user && family.urls.contains { url in
                url.standardizedFileURL.path.hasPrefix(directory) && names.contains(url.lastPathComponent)
            }
        }
    }

    /// Adds the fonts to the set with FontSetMembership, then shows one
    /// summary when something happened.
    @discardableResult
    func finishDrop(candidates: [String], errors: [String], into fontSet: FontSet) -> Bool {
        guard sets.set(fontSet.id) != nil else { return false }
        let result = FontSetMembership.add(candidates, to: fontSet.id, sets: sets, library: library)
        refreshInactiveFontNames()
        guard !result.added.isEmpty || !result.notAvailable.isEmpty || !errors.isEmpty else { return true }
        var lines: [String] = []
        if !result.added.isEmpty {
            let count = result.added.count == 1 ? "1 font" : "\(result.added.count) fonts"
            lines.append("Added \(count): \(result.added.joined(separator: ", ")).")
        }
        if !result.turnedOff.isEmpty {
            lines.append("Turned off because this set is inactive: \(result.turnedOff.joined(separator: ", ")). The files are kept in FontDesk, so you can turn them on again.")
        }
        if !result.turnedOn.isEmpty {
            lines.append("Turned on because this set is active: \(result.turnedOn.joined(separator: ", ")).")
        }
        if !result.notAvailable.isEmpty {
            lines.append("Not in My Fonts, so not added: \(result.notAvailable.joined(separator: ", ")).")
        }
        lines.append(contentsOf: errors)
        let title = result.added.isEmpty ? "Could Not Add Fonts" : "Added to \"\(fontSet.name)\""
        alertInfo = InfoAlert(title: title, message: lines.joined(separator: "\n"))
        return true
    }
}
