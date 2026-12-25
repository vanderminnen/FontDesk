import Foundation

/// A font in a set that FontDesk cannot convert, and the short reason.
struct FontSetSkippedFont: Equatable {
    let name: String
    let reason: String
}

/// The fonts and files FontDesk will convert for one font set.
struct FontSetConversionPlan {
    /// Families that have at least one file to convert, in set order.
    let familyNames: [String]
    /// Source font files to convert, all in one job. Files are never repeated.
    let files: [URL]
    /// Fonts in the set that FontDesk does not convert, with the reason.
    let skipped: [FontSetSkippedFont]
    /// Base name hints for files that would otherwise collide, keyed by the
    /// standardized source path. For example, two families with a file named
    /// Regular.ttf get "Alpha Regular" and "Beta Regular".
    let preferredBaseNames: [String: String]

    var sourceSummary: String {
        let fonts = familyNames.count == 1 ? "1 font" : "\(familyNames.count) fonts"
        let fileCount = files.count == 1 ? "1 file" : "\(files.count) files"
        return "\(fonts), \(fileCount)"
    }

    /// Names and reasons for the skipped fonts, for example
    /// "Helvetica (macOS system font), Acumin (Adobe Font)".
    var skipDetails: String {
        skipped.map { "\($0.name) (\($0.reason))" }.joined(separator: ", ")
    }

    /// Shown in the convert sheet and in the result when some fonts are skipped.
    var skippedNote: String? {
        guard !skipped.isEmpty else { return nil }
        let count = skipped.count == 1 ? "1 font" : "\(skipped.count) fonts"
        return "FontDesk will skip \(count): \(skipDetails). It converts only fonts in My Fonts and its Inactive Fonts folder."
    }

    /// Message for an alert when the set has no font that can be converted.
    var noFilesMessage: String {
        guard !skipped.isEmpty else {
            return "This font set has no fonts yet. Add fonts to this set first."
        }
        return "FontDesk can convert only fonts in My Fonts and its Inactive Fonts folder. No fonts in this set can be converted.\n\nSkipped: \(skipDetails)."
    }
}

/// Finds the files to convert for every font in a font set.
///
/// Only fonts in My Fonts (~/Library/Fonts) and fonts kept in FontDesk's
/// Inactive Fonts folder are converted. Adobe, system, all-users and missing
/// fonts are skipped with a reason. The original files are never changed.
enum FontSetConversionPlanner {
    static func plan(
        familyNames: [String],
        families: [FontFamily],
        inactiveFiles: [String: [URL]],
        userFontsDirectory: URL = FontScanner.userFontsDirectory
    ) -> FontSetConversionPlan {
        let familiesByName = Dictionary(families.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var includedNames: [String] = []
        var files: [URL] = []
        var owners: [(url: URL, familyName: String)] = []
        var seenPaths = Set<String>()
        var skipped: [FontSetSkippedFont] = []

        func addFiles(_ urls: [URL], familyName: String) -> Int {
            var added = 0
            for url in urls {
                let key = url.standardizedFileURL.path
                if seenPaths.insert(key).inserted {
                    files.append(url)
                    owners.append((url, familyName))
                    added += 1
                }
            }
            return added
        }

        for name in familyNames {
            if let family = familiesByName[name] {
                switch family.source {
                case .user:
                    let copyable = FontSetPackager.copyableFileURLs(for: family, in: userFontsDirectory)
                    guard !copyable.isEmpty else {
                        skipped.append(FontSetSkippedFont(name: name, reason: "files not in My Fonts"))
                        continue
                    }
                    if addFiles(copyable, familyName: name) > 0 {
                        includedNames.append(name)
                    } else {
                        skipped.append(FontSetSkippedFont(name: name, reason: "files already included"))
                    }
                case .adobe:
                    skipped.append(FontSetSkippedFont(name: name, reason: "Adobe Font"))
                case .system:
                    skipped.append(FontSetSkippedFont(name: name, reason: "macOS system font"))
                case .library:
                    skipped.append(FontSetSkippedFont(name: name, reason: "all-users font"))
                }
            } else if let stored = inactiveFiles[name], !stored.isEmpty {
                if addFiles(stored, familyName: name) > 0 {
                    includedNames.append(name)
                } else {
                    skipped.append(FontSetSkippedFont(name: name, reason: "files already included"))
                }
            } else {
                skipped.append(FontSetSkippedFont(name: name, reason: "not installed on this Mac"))
            }
        }

        // Only files with the same base name need a family name in the output.
        // Font collections are named by FontForge from the font name, so they
        // keep their own names.
        let singleFiles = owners.filter { entry in
            let ext = entry.url.pathExtension.lowercased()
            return ext != "ttc" && ext != "otc"
        }
        var baseCounts: [String: Int] = [:]
        for entry in singleFiles {
            let base = entry.url.deletingPathExtension().lastPathComponent.lowercased()
            baseCounts[base, default: 0] += 1
        }
        var preferredBaseNames: [String: String] = [:]
        for entry in singleFiles {
            let base = entry.url.deletingPathExtension().lastPathComponent
            guard baseCounts[base.lowercased(), default: 0] > 1 else { continue }
            let family = entry.familyName
                .replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: ":", with: "-")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            preferredBaseNames[entry.url.standardizedFileURL.path] = family.isEmpty ? base : "\(family) \(base)"
        }

        return FontSetConversionPlan(
            familyNames: includedNames,
            files: files,
            skipped: skipped,
            preferredBaseNames: preferredBaseNames
        )
    }
}
