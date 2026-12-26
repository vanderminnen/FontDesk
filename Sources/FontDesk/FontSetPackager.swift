import Foundation

/// Text helpers for showing where a font file is on disk.
enum FontLocationText {
    /// Folders that hold the files, with no duplicates.
    static func folders(for urls: [URL]) -> [String] {
        var seen = Set<String>()
        var folders: [String] = []
        for url in urls {
            let folder = url.deletingLastPathComponent().path
            if seen.insert(folder).inserted {
                folders.append(folder)
            }
        }
        return folders
    }

    static func abbreviated(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }

    /// Short hover text: the file name and folder, or the folders and file count.
    static func tooltip(for urls: [URL]) -> String {
        guard !urls.isEmpty else { return "File location is not available." }
        let folders = folders(for: urls).map(abbreviated)
        if urls.count == 1, let folder = folders.first {
            return "\(urls[0].lastPathComponent) in \(folder)"
        }
        return "\(urls.count) files in " + folders.joined(separator: "\n")
    }
}

/// Result of packaging a font set into a folder on disk.
struct FontSetPackageResult {
    let folderURL: URL
    let manifestURL: URL
    let copiedFiles: [String]
    let notCopiedFamilies: [String]
    let creativeCloudFamilies: [String]
    let failedFiles: Int

    var summaryMessage: String {
        var lines: [String] = []
        if copiedFiles.isEmpty {
            lines.append("No font files were copied.")
        } else if copiedFiles.count == 1 {
            lines.append("Copied 1 font file.")
        } else {
            lines.append("Copied \(copiedFiles.count) font files.")
        }
        if failedFiles == 1 {
            lines.append("1 file could not be copied. The package is not complete.")
        } else if failedFiles > 1 {
            lines.append("\(failedFiles) files could not be copied. The package is not complete.")
        }
        if creativeCloudFamilies.count == 1 {
            lines.append("1 font needs Creative Cloud activation with a valid paid Adobe account: \(creativeCloudFamilies.joined(separator: ", ")).")
        } else if creativeCloudFamilies.count > 1 {
            lines.append("\(creativeCloudFamilies.count) fonts need Creative Cloud activation with a valid paid Adobe account: \(creativeCloudFamilies.joined(separator: ", ")).")
        }
        if !notCopiedFamilies.isEmpty {
            lines.append("Not copied: \(notCopiedFamilies.joined(separator: ", ")). Font List.txt in the folder gives the reason.")
        }
        lines.append("Saved in \(folderURL.path)")
        return lines.joined(separator: "\n")
    }
}

enum FontSetPackageError: LocalizedError {
    case cannotCreateFolder(String)
    case cannotWriteList(String)

    var errorDescription: String? {
        switch self {
        case .cannotCreateFolder(let detail):
            return "The folder for this font set could not be made. \(detail)"
        case .cannotWriteList(let detail):
            return "The folder was made, but the font list could not be saved. \(detail)"
        }
    }
}

/// Copies the font files of a font set into a new folder and writes a small
/// text list next to them. Only files in My Fonts (~/Library/Fonts) and in
/// FontDesk's own Inactive Fonts folder are copied. Adobe, system, all-users
/// and missing fonts are listed with the reason why they are not copied.
enum FontSetPackager {
    static let manifestName = "Font List.txt"

    /// Turns a set name into a name that is safe for a folder on disk.
    static func safeFolderName(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Font Set" : cleaned
    }

    /// Files of a family that FontDesk may copy. Only files inside My Fonts
    /// (~/Library/Fonts) are copied. A family can also have files in other
    /// folders; those files are never copied.
    static func copyableFileURLs(
        for family: FontFamily,
        in userFontsDirectory: URL = FontScanner.userFontsDirectory
    ) -> [URL] {
        guard family.source == .user else { return [] }
        let dirPath = userFontsDirectory.standardizedFileURL.path + "/"
        return family.urls.filter { $0.standardizedFileURL.path.hasPrefix(dirPath) }
    }

    /// Copies the files for a font set. The copy runs off the main thread so
    /// the app stays responsive with large font families.
    @MainActor
    static func package(
        setName: String,
        familyNames: [String],
        library: FontLibrary,
        googleName: (String) -> String? = { _ in nil },
        into destination: URL,
        date: Date = Date()
    ) async throws -> FontSetPackageResult {
        let families = library.families
        let inactiveFiles = InactiveFontStore().fileURLsByFamily()
        var googleNames: [String: String] = [:]
        for family in families {
            if let name = googleName(family.id) {
                googleNames[family.id] = name
            }
        }
        return try await Task.detached(priority: .userInitiated) {
            try packageFiles(
                setName: setName,
                familyNames: familyNames,
                families: families,
                googleNames: googleNames,
                inactiveFiles: inactiveFiles,
                into: destination,
                date: date
            )
        }.value
    }

    /// Does the copy and writes the list. Used by `package(...)` on a
    /// background task and called directly by tests.
    static func packageFiles(
        setName: String,
        familyNames: [String],
        families: [FontFamily],
        googleNames: [String: String],
        inactiveFiles: [String: [URL]] = [:],
        into destination: URL,
        date: Date = Date()
    ) throws -> FontSetPackageResult {
        let fm = FileManager.default
        let baseName = safeFolderName(setName)
        var folderURL = destination.appendingPathComponent(baseName, isDirectory: true)
        var counter = 2
        while fm.fileExists(atPath: folderURL.path) {
            folderURL = destination.appendingPathComponent("\(baseName) \(counter)", isDirectory: true)
            counter += 1
        }
        do {
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            throw FontSetPackageError.cannotCreateFolder(error.localizedDescription)
        }

        let familiesByName = Dictionary(uniqueKeysWithValues: families.map { ($0.name, $0) })
        var copiedFiles: [String] = []
        var copiedLines: [String] = []
        var adobeLines: [String] = []
        var skippedLines: [String] = []
        var notCopied: [String] = []
        var adobeFamilies: [String] = []
        var failedFiles = 0

        for name in familyNames {
            if familiesByName[name] == nil, let stored = inactiveFiles[name], !stored.isEmpty {
                var copiedForFamily: [String] = []
                var failedCount = 0
                for url in stored {
                    let fileName = url.lastPathComponent
                    let target = folderURL.appendingPathComponent(fileName)
                    if fm.fileExists(atPath: target.path) {
                        copiedForFamily.append(fileName)
                        continue
                    }
                    do {
                        try fm.copyItem(at: url, to: target)
                        copiedForFamily.append(fileName)
                        copiedFiles.append(fileName)
                    } catch {
                        failedCount += 1
                    }
                }
                failedFiles += failedCount
                if copiedForFamily.isEmpty {
                    notCopied.append(name)
                    skippedLines.append("- \(name): inactive in FontDesk, and its saved font files could not be copied.")
                } else {
                    var line = "- \(name) (inactive in FontDesk): \(copiedForFamily.joined(separator: ", "))"
                    if failedCount > 0 {
                        line += " (\(failedCount) \(failedCount == 1 ? "file" : "files") could not be copied)"
                    }
                    copiedLines.append(line)
                }
                continue
            }
            guard let family = familiesByName[name] else {
                notCopied.append(name)
                skippedLines.append("- \(name): not installed on this Mac.")
                continue
            }
            let styles = family.stylesText
            switch family.source {
            case .adobe:
                adobeFamilies.append(name)
                adobeLines.append("- \(name) (\(styles))")
            case .system, .library:
                notCopied.append(name)
                let reason = family.source == .system
                    ? "System fonts are supplied by macOS."
                    : "Fonts installed for all users can belong to other software."
                skippedLines.append("- \(name) (\(styles)): \(reason) FontDesk does not copy these files. Add your own licensed copy if the package needs it.")
            case .user:
                let copyable = copyableFileURLs(for: family)
                let otherCount = family.urls.count - copyable.count
                guard !copyable.isEmpty else {
                    notCopied.append(name)
                    skippedLines.append("- \(name) (\(styles)): the font files are not in My Fonts (~/Library/Fonts), so they are not copied.")
                    continue
                }
                var copiedForFamily: [String] = []
                var failedCount = 0
                for url in copyable {
                    let fileName = url.lastPathComponent
                    let target = folderURL.appendingPathComponent(fileName)
                    if fm.fileExists(atPath: target.path) {
                        copiedForFamily.append(fileName)
                        continue
                    }
                    do {
                        try fm.copyItem(at: url, to: target)
                        copiedForFamily.append(fileName)
                        copiedFiles.append(fileName)
                    } catch {
                        failedCount += 1
                    }
                }
                failedFiles += failedCount
                if copiedForFamily.isEmpty {
                    notCopied.append(name)
                    skippedLines.append("- \(name) (\(styles)): the font files could not be copied from ~/Library/Fonts.")
                } else {
                    var line = "- \(name) (\(styles)): \(copiedForFamily.joined(separator: ", "))"
                    if let google = googleNames[family.id] {
                        line += " (Google Fonts: \(google))"
                    }
                    if failedCount > 0 {
                        line += " (\(failedCount) \(failedCount == 1 ? "file" : "files") could not be copied)"
                    }
                    if otherCount > 0 {
                        line += " (\(otherCount) \(otherCount == 1 ? "file from another folder was" : "files from other folders were") not copied)"
                    }
                    copiedLines.append(line)
                }
            }
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let stamp = formatter.string(from: date)

        var text = "\(setName)\n"
        text += "Font List — \(stamp)\n\n"
        text += "Packaged fonts (\(copiedLines.count)):\n"
        text += copiedLines.isEmpty ? "None\n" : copiedLines.joined(separator: "\n") + "\n"
        text += "\nNeeds Creative Cloud activation (\(adobeLines.count)):\n"
        if adobeLines.isEmpty {
            text += "None\n"
        } else {
            text += adobeLines.joined(separator: "\n") + "\n"
            text += "Activate these Adobe Fonts in Creative Cloud with a valid, paid Adobe account that includes Adobe Fonts.\n"
        }
        if !skippedLines.isEmpty {
            text += "\nOther fonts not copied (\(skippedLines.count)):\n"
            text += skippedLines.joined(separator: "\n") + "\n"
        }

        let manifestURL = folderURL.appendingPathComponent(manifestName)
        do {
            try text.write(to: manifestURL, atomically: true, encoding: .utf8)
        } catch {
            throw FontSetPackageError.cannotWriteList(error.localizedDescription)
        }

        return FontSetPackageResult(
            folderURL: folderURL,
            manifestURL: manifestURL,
            copiedFiles: copiedFiles,
            notCopiedFamilies: notCopied,
            creativeCloudFamilies: adobeFamilies,
            failedFiles: failedFiles
        )
    }
}
