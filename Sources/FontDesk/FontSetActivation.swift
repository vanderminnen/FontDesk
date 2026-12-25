import CoreText
import Foundation

/// Result of moving one font family from My Fonts to FontDesk's inactive store.
struct InactiveHoldResult {
    var moved = 0
    var failures: [String] = []
}

/// Result of moving one font family back from FontDesk's inactive store to My Fonts.
struct InactiveRestoreResult {
    var movedBack = 0
    var alreadyInMyFonts = 0
    var missing = 0
    var failures: [String] = []

    /// True when the font is in My Fonts after the restore, or was already there.
    var didRestore: Bool { movedBack > 0 || alreadyInMyFonts > 0 }
}

/// Keeps the files of fonts that FontDesk turned off. The files stay on this
/// Mac and move back to My Fonts when the font is turned on again. The list of
/// files is stored in `inactive.json` next to them. No font file is deleted:
/// held files only move between My Fonts and FontDesk's folder, and go to the
/// Trash only when the user removes the font.
struct InactiveFontStore {
    var userFontsDirectory: URL = FontScanner.userFontsDirectory
    var inactiveDirectory: URL = FontScanner.inactiveFontsDirectory
    var register: (URL) -> Bool = { url in
        var error: Unmanaged<CFError>?
        return CTFontManagerRegisterFontsForURL(url as CFURL, .user, &error)
    }
    var unregister: (URL) -> Void = { url in
        CTFontManagerUnregisterFontsForURL(url as CFURL, .user, nil)
    }
    var trash: (URL) throws -> Void = { url in
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    private var manifestURL: URL { inactiveDirectory.appendingPathComponent("inactive.json") }

    /// Family name -> stored file paths relative to the inactive folder, for
    /// example "Alpha/Alpha-Regular.ttf". Each family has its own folder so
    /// files with the same name from different families never overwrite.
    func manifest() -> [String: [String]] {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return decoded
    }

    func heldFamilyNames() -> Set<String> {
        Set(manifest().keys)
    }

    private static func familyFolderName(_ familyName: String) -> String {
        let cleaned = familyName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Font" : cleaned
    }

    /// File URL for a stored relative path. Returns nil for a path that leaves
    /// the inactive folder.
    private func storedURL(_ relative: String) -> URL? {
        guard !relative.isEmpty, !relative.hasPrefix("/") else { return nil }
        let parts = relative.split(separator: "/").map(String.init)
        guard !parts.isEmpty, !parts.contains(".."), !parts.contains(".") else { return nil }
        return parts.reduce(inactiveDirectory) { $0.appendingPathComponent($1) }
    }

    /// Family name -> stored file URLs, for the packager.
    func fileURLsByFamily() -> [String: [URL]] {
        var result: [String: [URL]] = [:]
        for (family, paths) in manifest() {
            let urls = paths.compactMap(storedURL).filter { FileManager.default.fileExists(atPath: $0.path) }
            if !urls.isEmpty { result[family] = urls }
        }
        return result
    }

    private func saveManifest(_ value: [String: [String]]) {
        let fm = FileManager.default
        if value.isEmpty {
            try? fm.removeItem(at: manifestURL)
            removeEmptyFolders()
            return
        }
        try? fm.createDirectory(at: inactiveDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(value) {
            try? data.write(to: manifestURL, options: .atomic)
        }
        removeEmptyFolders()
    }

    /// Removes empty family folders, then the inactive folder itself when empty.
    private func removeEmptyFolders() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: inactiveDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
        for item in items {
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory, let contents = try? fm.contentsOfDirectory(atPath: item.path), contents.isEmpty {
                try? fm.removeItem(at: item)
            }
        }
        if let items = try? fm.contentsOfDirectory(atPath: inactiveDirectory.path), items.isEmpty {
            try? fm.removeItem(at: inactiveDirectory)
        }
    }

    /// Moves the files of one font family from My Fonts to FontDesk's inactive
    /// folder. Files that fail stay in My Fonts.
    @discardableResult
    func hold(familyName: String, files: [URL]) -> InactiveHoldResult {
        var result = InactiveHoldResult()
        let fm = FileManager.default
        let userPath = userFontsDirectory.standardizedFileURL.path + "/"
        let candidates = files.filter { $0.standardizedFileURL.path.hasPrefix(userPath) }
        guard !candidates.isEmpty else {
            result.failures.append("The font files are not in My Fonts.")
            return result
        }
        let folderName = Self.familyFolderName(familyName)
        let familyDirectory = inactiveDirectory.appendingPathComponent(folderName, isDirectory: true)
        do {
            try fm.createDirectory(at: familyDirectory, withIntermediateDirectories: true)
        } catch {
            result.failures.append(error.localizedDescription)
            return result
        }
        var all = manifest()
        var stored = all[familyName] ?? []
        for url in candidates {
            let name = url.lastPathComponent
            let relative = "\(folderName)/\(name)"
            let destination = familyDirectory.appendingPathComponent(name)
            do {
                unregister(url)
                if fm.fileExists(atPath: destination.path) {
                    _ = try fm.replaceItemAt(destination, withItemAt: url)
                } else {
                    try fm.moveItem(at: url, to: destination)
                }
                if !stored.contains(relative) { stored.append(relative) }
                result.moved += 1
            } catch {
                if fm.fileExists(atPath: url.path) { _ = register(url) }
                result.failures.append("\(name): \(error.localizedDescription)")
            }
        }
        if !stored.isEmpty { all[familyName] = stored }
        saveManifest(all)
        return result
    }

    /// Moves the stored files of one font family back to My Fonts and
    /// registers them again. Entries whose stored files are missing stay in
    /// the manifest so they are not silently forgotten.
    @discardableResult
    func restore(familyName: String) -> InactiveRestoreResult {
        let fm = FileManager.default
        var result = InactiveRestoreResult()
        var all = manifest()
        guard let paths = all[familyName], !paths.isEmpty else { return result }
        try? fm.createDirectory(at: userFontsDirectory, withIntermediateDirectories: true)
        var remaining: [String] = []
        var missingPaths: [String] = []
        for relative in paths {
            guard let source = storedURL(relative), fm.fileExists(atPath: source.path) else {
                result.missing += 1
                missingPaths.append(relative)
                continue
            }
            let fileName = source.lastPathComponent
            let destination = userFontsDirectory.appendingPathComponent(fileName)
            if fm.fileExists(atPath: destination.path) {
                // The font is already in My Fonts. The stored copy is not needed.
                try? fm.removeItem(at: source)
                result.alreadyInMyFonts += 1
                continue
            }
            do {
                try fm.moveItem(at: source, to: destination)
                if register(destination) {
                    result.movedBack += 1
                } else {
                    try? fm.moveItem(at: destination, to: source)
                    remaining.append(relative)
                    result.failures.append("\(fileName) could not be registered.")
                }
            } catch {
                remaining.append(relative)
                result.failures.append("\(fileName): \(error.localizedDescription)")
            }
        }
        let kept = remaining + missingPaths
        if kept.isEmpty { all.removeValue(forKey: familyName) } else { all[familyName] = kept }
        saveManifest(all)
        return result
    }

    /// Removes a font from FontDesk's inactive store and moves its stored files
    /// to the Trash. Used when the user removes a font from My Fonts and no
    /// font set uses it any more.
    func discardToTrash(familyName: String) {
        let fm = FileManager.default
        var all = manifest()
        guard let paths = all.removeValue(forKey: familyName) else { return }
        for relative in paths {
            guard let url = storedURL(relative), fm.fileExists(atPath: url.path) else { continue }
            try? trash(url)
        }
        saveManifest(all)
    }
}

/// What happened when a font set was made active or inactive.
struct FontSetActivationOutcome {
    let setName: String
    /// State of the set after the action.
    var isActive: Bool
    let requestedDeactivate: Bool
    var turnedOn: [String] = []
    var turnedOff: [String] = []
    var alreadyOn: [String] = []
    var keptOnByOtherSet: [String] = []
    var notChanged: [String] = []
    var missing: [String] = []
    var failed: [String] = []

    init(setName: String, isActive: Bool, requestedDeactivate: Bool) {
        self.setName = setName
        self.isActive = isActive
        self.requestedDeactivate = requestedDeactivate
    }

    var summaryMessage: String {
        var lines: [String] = []
        lines.append("“\(setName)” is \(isActive ? "active" : "inactive").")
        if !requestedDeactivate {
            if !turnedOn.isEmpty {
                lines.append("Turned on \(fontCount(turnedOn.count)): \(turnedOn.joined(separator: ", ")).")
            }
            if !alreadyOn.isEmpty {
                lines.append(alreadyOn.count == 1 ? "1 font was already on in My Fonts." : "\(alreadyOn.count) fonts were already on in My Fonts.")
            }
            if !notChanged.isEmpty {
                let verb = notChanged.count == 1 ? "1 font stays" : "\(notChanged.count) fonts stay"
                lines.append("\(verb) as \(notChanged.count == 1 ? "it is" : "they are"): macOS, all-users and Adobe fonts are not changed by FontDesk. Adobe fonts turn on in Creative Cloud.")
            }
            if !missing.isEmpty {
                lines.append("Not installed on this Mac: \(missing.joined(separator: ", ")).")
            }
            if !failed.isEmpty {
                lines.append("Could not turn on: \(failed.joined(separator: "; ")).")
                if !isActive {
                    lines.append("The set stays inactive because no font was turned on.")
                }
            }
        } else {
            if !turnedOff.isEmpty {
                lines.append("Turned off \(fontCount(turnedOff.count)): \(turnedOff.joined(separator: ", ")). The files are kept in FontDesk, so you can turn them on again.")
            }
            if !keptOnByOtherSet.isEmpty {
                let pronoun = keptOnByOtherSet.count == 1 ? "it" : "them"
                lines.append("Kept on because another active set uses \(pronoun): \(keptOnByOtherSet.joined(separator: ", ")).")
            }
            if !notChanged.isEmpty {
                let verb = notChanged.count == 1 ? "1 font stays" : "\(notChanged.count) fonts stay"
                lines.append("\(verb) available: macOS, all-users and Adobe fonts are not changed by FontDesk. Adobe fonts turn off in Creative Cloud.")
            }
            if !missing.isEmpty {
                lines.append("Not installed on this Mac: \(missing.joined(separator: ", ")).")
            }
            if !failed.isEmpty {
                lines.append("Could not turn off: \(failed.joined(separator: "; ")).")
                if isActive {
                    lines.append("The set stays active because no font was turned off.")
                }
            }
            if turnedOff.isEmpty && keptOnByOtherSet.isEmpty && failed.isEmpty {
                lines.append("No My Fonts fonts in this set were turned off.")
            }
        }
        if turnedOn.isEmpty && turnedOff.isEmpty && alreadyOn.isEmpty && keptOnByOtherSet.isEmpty
            && notChanged.isEmpty && missing.isEmpty && failed.isEmpty {
            lines.append("This set has no fonts yet.")
        }
        return lines.joined(separator: "\n")
    }

    private func fontCount(_ count: Int) -> String {
        count == 1 ? "1 font" : "\(count) fonts"
    }
}

/// Turns the fonts of a font set on and off.
///
/// Only fonts in My Fonts can be turned on and off. Their files move between
/// ~/Library/Fonts and FontDesk's Inactive Fonts folder, so they are never
/// deleted. macOS, all-users and Adobe fonts stay as they are: macOS supplies
/// system fonts and Creative Cloud controls Adobe fonts.
@MainActor
enum FontSetActivator {
    static func activate(
        _ fontSet: FontSet,
        sets: FontSetStore,
        library: FontLibrary,
        store: InactiveFontStore = InactiveFontStore()
    ) -> FontSetActivationOutcome {
        var outcome = FontSetActivationOutcome(setName: fontSet.name, isActive: true, requestedDeactivate: false)
        let held = store.heldFamilyNames()
        for name in fontSet.families {
            if let family = library.families.first(where: { $0.name == name }) {
                if family.source == .user {
                    if held.contains(name) {
                        // A stored copy is left over from an earlier time. The font is
                        // already in My Fonts, so the stored copy is not needed.
                        _ = store.restore(familyName: name)
                    }
                    outcome.alreadyOn.append(name)
                } else {
                    outcome.notChanged.append(name)
                }
            } else if held.contains(name) {
                let result = store.restore(familyName: name)
                if result.movedBack > 0 {
                    outcome.turnedOn.append(name)
                } else if result.alreadyInMyFonts > 0 {
                    outcome.alreadyOn.append(name)
                } else if result.missing > 0 {
                    outcome.failed.append("\(name): the saved font files were not found.")
                }
                if !result.failures.isEmpty {
                    outcome.failed.append("\(name): \(result.failures.joined(separator: "; "))")
                }
            } else {
                outcome.missing.append(name)
            }
        }
        library.refresh()
        // If fonts had to turn on and all of them failed, the set stays as it was.
        if !(outcome.turnedOn.isEmpty && !outcome.failed.isEmpty) {
            sets.setActive(fontSet.id, true)
        }
        outcome.isActive = sets.set(fontSet.id)?.isActive ?? false
        return outcome
    }

    static func deactivate(
        _ fontSet: FontSet,
        sets: FontSetStore,
        library: FontLibrary,
        store: InactiveFontStore = InactiveFontStore()
    ) -> FontSetActivationOutcome {
        var outcome = FontSetActivationOutcome(setName: fontSet.name, isActive: false, requestedDeactivate: true)
        let otherActiveNames = Set(sets.sets.filter { $0.id != fontSet.id && $0.isActive }.flatMap(\.families))
        let heldNames = store.heldFamilyNames()
        for name in fontSet.families {
            if let family = library.families.first(where: { $0.name == name }) {
                switch family.source {
                case .user:
                    if otherActiveNames.contains(name) {
                        outcome.keptOnByOtherSet.append(name)
                    } else {
                        let result = store.hold(familyName: name, files: family.urls)
                        if result.moved > 0 { outcome.turnedOff.append(name) }
                        if !result.failures.isEmpty {
                            outcome.failed.append("\(name): \(result.failures.joined(separator: "; "))")
                        }
                    }
                case .system, .library, .adobe:
                    outcome.notChanged.append(name)
                }
            } else if heldNames.contains(name) {
                // This font is already off.
                continue
            } else {
                outcome.missing.append(name)
            }
        }
        if !outcome.turnedOff.isEmpty || !outcome.failed.isEmpty { library.refresh() }
        // Keep the set active when nothing was turned off and something failed.
        if outcome.turnedOff.isEmpty && !outcome.failed.isEmpty {
            // leave the set active
        } else {
            sets.setActive(fontSet.id, false)
        }
        outcome.isActive = sets.set(fontSet.id)?.isActive ?? false
        return outcome
    }

    /// Turns fonts on again when no font set holds them any more. Used after a
    /// set is deleted. Only fonts whose files really moved back are reported.
    @discardableResult
    static func restoreFontsNoLongerInAnySet(
        sets: FontSetStore,
        library: FontLibrary,
        store: InactiveFontStore = InactiveFontStore()
    ) -> [String] {
        let namesInSets = Set(sets.sets.flatMap(\.families))
        var restored: [String] = []
        var changed = false
        for name in store.heldFamilyNames().sorted() where !namesInSets.contains(name) {
            let result = store.restore(familyName: name)
            if result.movedBack > 0 { restored.append(name) }
            if result.didRestore { changed = true }
        }
        if changed { library.refresh() }
        return restored
    }

    /// If an inactive font is removed from its last set, turn it on again so
    /// its files do not stay hidden without a set. Returns true when the font
    /// is in My Fonts after the call.
    @discardableResult
    static func fontRemovedFromSet(
        named name: String,
        sets: FontSetStore,
        library: FontLibrary,
        store: InactiveFontStore = InactiveFontStore()
    ) -> Bool {
        let stillInSet = sets.sets.contains { $0.families.contains(name) }
        guard !stillInSet, store.heldFamilyNames().contains(name) else { return false }
        let result = store.restore(familyName: name)
        if result.didRestore { library.refresh() }
        return result.didRestore
    }
}

/// What happened when fonts were added to a font set.
struct FontSetAddResult {
    var added: [String] = []
    var alreadyInSet: [String] = []
    var notAvailable: [String] = []
    var turnedOn: [String] = []
    var turnedOff: [String] = []
}

/// Adds fonts to a font set and matches each My Fonts font to the state of the
/// set. Used by drag and drop and by the Google Fonts browser.
@MainActor
enum FontSetMembership {
    static func add(
        _ names: [String],
        to fontSetID: UUID,
        sets: FontSetStore,
        library: FontLibrary,
        store: InactiveFontStore = InactiveFontStore()
    ) -> FontSetAddResult {
        var result = FontSetAddResult()
        for name in names {
            guard let current = sets.set(fontSetID) else { break }
            if sets.contains(current.id, family: name) {
                if !result.alreadyInSet.contains(name) { result.alreadyInSet.append(name) }
                continue
            }
            let family = library.families.first { $0.name == name }
            let held = store.heldFamilyNames().contains(name)
            guard family != nil || held else {
                if !result.notAvailable.contains(name) { result.notAvailable.append(name) }
                continue
            }
            sets.add(name, to: current.id)
            result.added.append(name)
            if !current.isActive {
                let usedByActiveSet = sets.sets.contains { $0.id != current.id && $0.isActive && $0.families.contains(name) }
                if !usedByActiveSet, let family, family.source == .user {
                    let outcome = store.hold(familyName: name, files: family.urls)
                    if outcome.moved > 0 {
                        result.turnedOff.append(name)
                        library.refresh()
                    }
                }
            } else if family == nil && held {
                let outcome = store.restore(familyName: name)
                if outcome.didRestore {
                    result.turnedOn.append(name)
                    library.refresh()
                }
            }
        }
        return result
    }
}
