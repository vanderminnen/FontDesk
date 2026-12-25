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
        .dropDestination(for: FontDropPayload.self) { items, _ in
            var handled = false
            for item in items where onDropFonts(item) {
                handled = true
            }
            return handled
        } isTargeted: { targeted in
            isTargeted = targeted
        }
        .dropDestination(for: URL.self) { urls, _ in
            onDropFiles(urls)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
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
        var added: [String] = []
        var alreadyInSet: [String] = []
        var notAvailable: [String] = []
        var errors: [String] = []
        var pending: [String] = []

        for name in payload.familyNames {
            if sets.contains(fontSet.id, family: name) {
                if !alreadyInSet.contains(name) { alreadyInSet.append(name) }
            } else if library.families.contains(where: { $0.name == name }) || inactiveFontNames.contains(name) {
                sets.add(name, to: fontSet.id)
                added.append(name)
            } else if !pending.contains(name) {
                pending.append(name)
            }
        }

        if !pending.isEmpty && !payload.fileURLs.isEmpty {
            do {
                _ = try library.addFontFiles(payload.fileURLs)
            } catch {
                errors.append(error.localizedDescription)
            }
            let matched = Set(userFamiliesMatching(payload.fileURLs).map(\.name))
            for name in pending {
                let available = matched.contains(name)
                    || library.families.contains(where: { $0.name == name })
                    || inactiveFontNames.contains(name)
                if available {
                    if sets.contains(fontSet.id, family: name) {
                        if !alreadyInSet.contains(name) { alreadyInSet.append(name) }
                    } else {
                        sets.add(name, to: fontSet.id)
                        added.append(name)
                    }
                } else {
                    notAvailable.append(name)
                }
            }
        } else {
            notAvailable.append(contentsOf: pending)
        }

        refreshInactiveFontNames()
        showDropSummary(added: added, alreadyInSet: alreadyInSet, notAvailable: notAvailable, errors: errors, set: fontSet)
        return true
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
        var added: [String] = []
        var alreadyInSet: [String] = []
        for family in userFamiliesMatching(files) {
            if sets.contains(fontSet.id, family: family.name) {
                if !alreadyInSet.contains(family.name) { alreadyInSet.append(family.name) }
            } else {
                sets.add(family.name, to: fontSet.id)
                added.append(family.name)
            }
        }
        showDropSummary(added: added, alreadyInSet: alreadyInSet, notAvailable: [], errors: errors, set: fontSet)
        return true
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

    func showDropSummary(added: [String], alreadyInSet: [String], notAvailable: [String], errors: [String], set fontSet: FontSet) {
        var lines: [String] = []
        if !added.isEmpty {
            let count = added.count == 1 ? "1 font" : "\(added.count) fonts"
            lines.append("Added \(count): \(added.joined(separator: ", ")).")
        }
        if !alreadyInSet.isEmpty {
            lines.append(alreadyInSet.count == 1
                ? "Already in this set: \(alreadyInSet[0])."
                : "Already in this set: \(alreadyInSet.joined(separator: ", ")).")
        }
        if !notAvailable.isEmpty {
            lines.append("Not in My Fonts, so not added: \(notAvailable.joined(separator: ", ")).")
        }
        lines.append(contentsOf: errors)
        guard !lines.isEmpty else { return }
        let title: String
        if !added.isEmpty {
            title = "Added to \"\(fontSet.name)\""
        } else if !alreadyInSet.isEmpty && notAvailable.isEmpty && errors.isEmpty {
            title = "Already in \"\(fontSet.name)\""
        } else {
            title = "Could Not Add Fonts"
        }
        alertInfo = InfoAlert(title: title, message: lines.joined(separator: "\n"))
    }
}
