import Foundation

/// File formats that FontDesk can make with FontForge.
enum FontFormat: String, CaseIterable, Identifiable, Hashable {
    case ttf
    case otf
    case woff
    case woff2
    case type1
    case pfb
    case pfa
    case pfm
    case afm
    case svg

    var id: String { rawValue }

    /// One file the converter makes for a font. Most formats make one file.
    /// Type 1 sets make three files that use the same base name.
    struct OutputStep: Hashable {
        let fileExtension: String
        let fontForgeFlag: String?
    }

    var steps: [OutputStep] {
        switch self {
        case .type1:
            return [
                OutputStep(fileExtension: "pfb", fontForgeFlag: nil),
                OutputStep(fileExtension: "pfm", fontForgeFlag: "pfm"),
                OutputStep(fileExtension: "afm", fontForgeFlag: "afm")
            ]
        case .pfm:
            return [OutputStep(fileExtension: "pfm", fontForgeFlag: "pfm")]
        case .afm:
            return [OutputStep(fileExtension: "afm", fontForgeFlag: "afm")]
        default:
            return [OutputStep(fileExtension: rawValue, fontForgeFlag: nil)]
        }
    }

    var fileExtension: String { steps.first?.fileExtension ?? rawValue }

    var shortTitle: String {
        switch self {
        case .ttf: return "TTF"
        case .otf: return "OTF"
        case .woff: return "WOFF"
        case .woff2: return "WOFF2"
        case .type1: return "Type1"
        case .pfb: return "PFB"
        case .pfa: return "PFA"
        case .pfm: return "PFM"
        case .afm: return "AFM"
        case .svg: return "SVG"
        }
    }

    var title: String {
        switch self {
        case .ttf: return "TrueType (.ttf)"
        case .otf: return "OpenType (.otf)"
        case .woff: return "WOFF (.woff)"
        case .woff2: return "WOFF 2 (.woff2)"
        case .type1: return "Type 1 set (.pfb + .pfm + .afm)"
        case .pfb: return "Type 1 font (.pfb)"
        case .pfa: return "Type 1 text font (.pfa)"
        case .pfm: return "Type 1 Windows metrics (.pfm)"
        case .afm: return "Type 1 metrics (.afm)"
        case .svg: return "SVG font (.svg)"
        }
    }

    var detail: String {
        switch self {
        case .ttf:
            return "A desktop font for macOS and Windows. Small and well supported."
        case .otf:
            return "A desktop font for macOS and Windows. Good for fonts with smooth curves."
        case .woff:
            return "A web font. Compressed, and works in all browsers."
        case .woff2:
            return "A modern web font. Smaller than WOFF."
        case .type1:
            return "A Type 1 font (.pfb) with its Windows (.pfm) and text (.afm) metrics, ready for older print and design tools. Type 1 fonts use the .pfb or .pfa extension."
        case .pfb:
            return "A Type 1 font with outlines, for older print and design tools. Add a .pfm or .afm file for metrics, or choose the Type 1 set format."
        case .pfa:
            return "A Type 1 font with outlines, saved as text. Used by some older print tools."
        case .pfm:
            return "Windows Type 1 metrics only. It has no outlines. Use it with a .pfb file that has the same name."
        case .afm:
            return "Plain-text Type 1 metrics only. It has no outlines. Used by layout and print tools."
        case .svg:
            return "An SVG font for web and design tools. It cannot be installed as a font."
        }
    }

    /// False for metrics files, which have no glyph outlines and cannot be installed.
    var hasOutlines: Bool {
        switch self {
        case .pfm, .afm: return false
        default: return true
        }
    }
}

/// One font conversion job chosen by the user. `familyName` is the font
/// family for one font, or the set name when a whole font set is converted.
struct FontConversionRequest: Identifiable {
    let id = UUID()
    let familyName: String
    let files: [URL]
    let origin: String
    /// Replaces the automatic "N font files" line, for example "3 fonts, 4 files".
    let sourceDescription: String?
    /// Fonts in the set that are skipped, shown on the form and the result.
    let skippedNote: String?
    /// True when all fonts of a font set are converted together.
    let isFontSet: Bool
    /// Base name hints for colliding set files, keyed by standardized path.
    let preferredBaseNames: [String: String]

    init(
        familyName: String,
        files: [URL],
        origin: String,
        sourceDescription: String? = nil,
        skippedNote: String? = nil,
        isFontSet: Bool = false,
        preferredBaseNames: [String: String] = [:]
    ) {
        self.familyName = familyName
        self.files = files
        self.origin = origin
        self.sourceDescription = sourceDescription
        self.skippedNote = skippedNote
        self.isFontSet = isFontSet
        self.preferredBaseNames = preferredBaseNames
    }

    /// A useful default target: the other desktop format for TTF and OTF sources.
    var suggestedFormat: FontFormat {
        let extensions = Set(files.map { $0.pathExtension.lowercased() })
        if extensions == ["ttf"] { return .otf }
        if extensions == ["otf"] { return .ttf }
        return .ttf
    }

    var heading: String {
        isFontSet ? "Convert “\(familyName)”" : "Convert \(familyName)"
    }

    var sourceSummary: String {
        if let sourceDescription { return sourceDescription }
        if files.count == 1 { return files[0].lastPathComponent }
        return "\(files.count) font files"
    }

    var convertButtonTitle: String {
        isFontSet ? "Convert Set" : "Convert"
    }
}

/// Result for one source file, or one style of a collection.
struct FontConversionFile: Identifiable {
    let id = UUID()
    let sourceURL: URL
    let outputURL: URL?
    let errorMessage: String?
}

/// Result of one conversion job.
struct FontConversionResult {
    let familyName: String
    let format: FontFormat
    let outputFolder: URL
    let files: [FontConversionFile]

    var convertedFiles: [FontConversionFile] { files.filter { $0.outputURL != nil } }
    var failedFiles: [FontConversionFile] { files.filter { $0.outputURL == nil } }

    var summaryMessage: String {
        var lines: [String] = []
        let converted = convertedFiles
        let failed = failedFiles
        if converted.isEmpty {
            lines.append("No font files were converted to \(format.title).")
        } else if format == .type1 {
            lines.append("Converted \(converted.count) files to \(format.title).")
        } else if converted.count == 1 {
            lines.append("Converted 1 font file to \(format.title).")
        } else {
            lines.append("Converted \(converted.count) font files to \(format.title).")
        }
        for file in failed {
            lines.append("Could not convert \(file.sourceURL.lastPathComponent): \(file.errorMessage ?? "FontForge could not make this file.")")
        }
        if !format.hasOutlines && !converted.isEmpty {
            lines.append("This format has metrics only. It has no outlines, so you cannot install it as a font.")
        }
        if !converted.isEmpty {
            lines.append("Saved in \(outputFolder.path)")
            lines.append("The original font files are not changed.")
        }
        return lines.joined(separator: "\n")
    }
}

enum FontConverterError: LocalizedError {
    case toolMissing
    case noSourceFiles
    case cannotCreateFolder(String)

    var errorDescription: String? {
        switch self {
        case .toolMissing:
            return "FontDesk could not find FontForge, the tool it uses to convert fonts. Install FontForge in Applications or put FontForge back in FontDesk."
        case .noSourceFiles:
            return "Choose at least one font file to convert."
        case .cannotCreateFolder(let detail):
            return "The folder for the converted fonts could not be made. \(detail)"
        }
    }
}

/// Converts font files with the FontForge command-line tool that ships inside
/// FontDesk. FontForge runs in its own process, so the app stays responsive.
/// The original files are only read, never changed.
enum FontConverter {
    static let toolRelativePath = "FontForge.app/Contents/Resources/opt/local/bin/fontforge"

    /// Finds the FontForge tool. `override` is used by tests.
    static func findTool(override: URL? = nil) -> URL? {
        let fm = FileManager.default
        if let override {
            return fm.isExecutableFile(atPath: override.path) ? override : nil
        }
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["FONTDESK_FONTFORGE"], !env.isEmpty {
            candidates.append(URL(fileURLWithPath: env))
        }
        if let resources = Bundle.main.resourceURL {
            candidates.append(resources.appendingPathComponent(toolRelativePath))
        }
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/\(toolRelativePath)"))
        candidates.append(
            Bundle.main.bundleURL.deletingLastPathComponent()
                .appendingPathComponent("Resources/\(toolRelativePath)")
        )
        candidates.append(URL(fileURLWithPath: "/Applications/FontForge.app/Contents/Resources/opt/local/bin/fontforge"))
        candidates.append(
            fm.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications/FontForge.app/Contents/Resources/opt/local/bin/fontforge")
        )
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/fontforge"))
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/fontforge"))
        candidates.append(URL(fileURLWithPath: "/usr/bin/fontforge"))
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }
    }

    static var isAvailable: Bool { findTool() != nil }

    /// Converts every source file to `format` and saves the results in a new
    /// folder inside `destination`. Font collections (.ttc and .otc) make one
    /// output file for each style. When nothing converts, no folder is left.
    static func convert(
        files: [URL],
        familyName: String,
        to format: FontFormat,
        into destination: URL,
        baseNameHints: [String: String] = [:],
        progress: (@Sendable (Int) -> Void)? = nil,
        tool: URL? = nil
    ) async throws -> FontConversionResult {
        guard !files.isEmpty else { throw FontConverterError.noSourceFiles }
        guard let toolURL = findTool(override: tool) else { throw FontConverterError.toolMissing }
        let workingFiles = files
        let workingDestination = destination
        let workingHints = baseNameHints
        return try await Task.detached(priority: .userInitiated) {
            try convertFiles(
                files: workingFiles,
                familyName: familyName,
                format: format,
                destination: workingDestination,
                baseNameHints: workingHints,
                progress: progress,
                tool: toolURL
            )
        }.value
    }

    // MARK: - Output checks

    /// Checks the file signature so a wrong file type is never reported as a
    /// successful conversion. This matters for .pfm, because FontForge writes
    /// a .pfb file when the .pfm option is not set.
    static func isValidOutput(_ url: URL, format: FontFormat) -> Bool {
        guard format != .type1 else { return false }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 1024)) ?? Data()
        guard data.count >= 16 else { return false }
        let bytes = [UInt8](data.prefix(16))
        switch format {
        case .ttf:
            return bytes.starts(with: [0x00, 0x01, 0x00, 0x00]) || bytes.starts(with: Array("true".utf8))
        case .otf:
            return bytes.starts(with: Array("OTTO".utf8))
        case .woff:
            return bytes.starts(with: Array("wOFF".utf8))
        case .woff2:
            return bytes.starts(with: Array("wOF2".utf8))
        case .pfb:
            return bytes[0] == 0x80 && bytes[1] == 0x01
        case .pfa:
            let head = String(data: data.prefix(80), encoding: .isoLatin1) ?? ""
            return head.contains("%!PS-AdobeFont") || head.contains("%!FontType1") || head.contains("%!PS-Adobe-3.0 Resource-Font")
        case .pfm:
            // A Windows PFM starts with the little-endian version 0x0100 or 0x0200.
            // A PFB also starts with 0x80 0x01, so reject it here.
            if bytes[0] == 0x80 && bytes[1] == 0x01 { return false }
            let version = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
            return version == 0x0100 || version == 0x0200
        case .afm:
            let head = String(data: data.prefix(32), encoding: .isoLatin1) ?? ""
            return head.hasPrefix("StartFontMetrics")
        case .svg:
            let head = String(data: data.prefix(800), encoding: .utf8) ?? ""
            return head.contains("<svg")
        case .type1:
            return false
        }
    }

    // MARK: - Conversion

    private static func safeFolderName(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Font" : cleaned
    }

    private static func makeOutputFolder(familyName: String, format: FontFormat, destination: URL) throws -> URL {
        let fm = FileManager.default
        let base = "\(safeFolderName(familyName)) - \(format.shortTitle)"
        var folder = destination.appendingPathComponent(base, isDirectory: true)
        var counter = 2
        while fm.fileExists(atPath: folder.path) {
            folder = destination.appendingPathComponent("\(base) \(counter)", isDirectory: true)
            counter += 1
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw FontConverterError.cannotCreateFolder(error.localizedDescription)
        }
        return folder
    }

    /// Writes a Swift string as a Python string literal. UTF-8 stays as UTF-8.
    private static func pythonString(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    private static func convertFiles(
        files: [URL],
        familyName: String,
        format: FontFormat,
        destination: URL,
        baseNameHints: [String: String],
        progress: (@Sendable (Int) -> Void)?,
        tool: URL
    ) throws -> FontConversionResult {
        let fm = FileManager.default
        let folder = try makeOutputFolder(familyName: familyName, format: format, destination: destination)
        let scriptDirectory = fm.temporaryDirectory.appendingPathComponent("FontDeskConvert-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: scriptDirectory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scriptDirectory) }

        var results: [FontConversionFile] = []
        var usedNames = Set<String>()

        let stepsLiteral = format.steps.map { step -> String in
            let flag = step.fontForgeFlag.map { "\"\($0)\"" } ?? "None"
            return "(\"\(step.fileExtension)\", \(flag))"
        }.joined(separator: ", ")

        for (index, source) in files.enumerated() {
            defer { progress?(index + 1) }
            let sourceExtension = source.pathExtension.lowercased()
            let isCollection = sourceExtension == "ttc" || sourceExtension == "otc"
            let hintedBase = baseNameHints[source.standardizedFileURL.path]
            let rawBase = hintedBase ?? source.deletingPathExtension().lastPathComponent
            let baseName = rawBase.isEmpty ? "Font" : rawBase

            // For single files FontDesk chooses the final name now, so all
            // files of a Type 1 set share one base name.
            var singleBase = baseName
            if !isCollection {
                var suffix = 2
                while format.steps.contains(where: { usedNames.contains("\(singleBase).\($0.fileExtension)".lowercased()) }) {
                    singleBase = "\(baseName) \(suffix)"
                    suffix += 1
                }
                for step in format.steps {
                    usedNames.insert("\(singleBase).\(step.fileExtension)".lowercased())
                }
            }

            guard fm.fileExists(atPath: source.path) else {
                results.append(FontConversionFile(sourceURL: source, outputURL: nil, errorMessage: "The file is not there any more."))
                continue
            }

            // FontForge's Python layer can fail on paths with accents or emoji.
            // Give it a plain temporary path, then put files at their real names.
            let jobDirectory = scriptDirectory.appendingPathComponent("job-\(index)", isDirectory: true)
            do {
                try fm.createDirectory(at: jobDirectory, withIntermediateDirectories: true)
            } catch {
                results.append(FontConversionFile(sourceURL: source, outputURL: nil, errorMessage: error.localizedDescription))
                continue
            }
            let linkExtension = sourceExtension.isEmpty ? "font" : sourceExtension
            let workInput = jobDirectory.appendingPathComponent("input.\(linkExtension)")
            do {
                try fm.createSymbolicLink(at: workInput, withDestinationURL: source)
            } catch {
                do {
                    try fm.copyItem(at: source, to: workInput)
                } catch {
                    results.append(FontConversionFile(sourceURL: source, outputURL: nil, errorMessage: error.localizedDescription))
                    continue
                }
            }

            let script = """
            import os
            import sys
            import fontforge

            source = \(pythonString(workInput.path))
            outdir = \(pythonString(jobDirectory.path))
            outputs = [\(stepsLiteral)]
            multi = source.lower().endswith((".ttc", ".otc"))

            def safe(value):
                value = (value or "").replace("\\\\", "-").replace("/", "-").replace(":", "-").strip()
                return value or "Font"

            def generate(font, base):
                made = 0
                for suffix, flag in outputs:
                    name = base + "." + suffix
                    out = os.path.join(outdir, name)
                    if flag is None:
                        font.generate(out)
                    else:
                        font.generate(out, flags=(flag,))
                    if os.path.exists(out) and os.path.getsize(out) > 0:
                        print("FONTDESK_OUTPUT: " + name)
                        made += 1
                    else:
                        sys.stderr.write("FONTDESK_ERROR: no output file was made for " + name + "\\n")
                return made

            made = 0
            errors = []
            try:
                if multi:
                    try:
                        count = len(fontforge.fontsInFile(source))
                    except Exception:
                        count = 1
                    used = set()
                    for index in range(count):
                        label = "style %d" % (index + 1)
                        try:
                            font = fontforge.open("%s(%d)" % (source, index))
                            label = font.fontname or font.familyname or label
                            base = safe(font.fontname or font.familyname or "Font")
                            name = base
                            number = 2
                            while any((name + "." + suffix).lower() in used for suffix, _ in outputs):
                                name = base + " " + str(number)
                                number += 1
                            for suffix, _ in outputs:
                                used.add((name + "." + suffix).lower())
                            made += generate(font, name)
                            font.close()
                        except Exception as error:
                            errors.append(str(label) + ": " + str(error))
                else:
                    font = fontforge.open(source)
                    made += generate(font, "output")
                    font.close()
            except Exception as error:
                errors.append(str(error))

            for message in errors:
                sys.stderr.write("FONTDESK_ERROR: " + message + "\\n")
            if made == 0:
                if not errors:
                    sys.stderr.write("FONTDESK_ERROR: FontForge could not convert this file.\\n")
                sys.exit(1)
            """
            let scriptURL = scriptDirectory.appendingPathComponent("convert-\(index).py")
            do {
                try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            } catch {
                results.append(FontConversionFile(sourceURL: source, outputURL: nil, errorMessage: error.localizedDescription))
                continue
            }

            let process = Process()
            process.executableURL = tool
            process.arguments = ["-lang=py", "-script", scriptURL.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            var environment = ProcessInfo.processInfo.environment
            environment["PYTHONIOENCODING"] = "utf-8"
            process.environment = environment

            var log = ""
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                log = String(data: data, encoding: .utf8) ?? ""
            } catch {
                results.append(FontConversionFile(sourceURL: source, outputURL: nil, errorMessage: error.localizedDescription))
                continue
            }

            let markerPrefix = "FONTDESK_OUTPUT: "
            let errorPrefix = "FONTDESK_ERROR: "
            let logLines = log.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            let outputNames = logLines
                .filter { $0.hasPrefix(markerPrefix) }
                .map { String($0.dropFirst(markerPrefix.count)).trimmingCharacters(in: .whitespaces) }
            let errorMessages = logLines
                .filter { $0.hasPrefix(errorPrefix) }
                .map { String($0.dropFirst(errorPrefix.count)).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            let beforeCount = results.count
            for workName in outputNames {
                let workURL = jobDirectory.appendingPathComponent(workName)
                let extensionName = workURL.pathExtension.lowercased()
                guard fm.fileExists(atPath: workURL.path),
                      let validationFormat = FontFormat(rawValue: extensionName),
                      isValidOutput(workURL, format: validationFormat) else {
                    try? fm.removeItem(at: workURL)
                    results.append(FontConversionFile(
                        sourceURL: source,
                        outputURL: nil,
                        errorMessage: "FontForge made a file that is not valid for \(format.title)."
                    ))
                    continue
                }
                let finalName: String
                if isCollection {
                    finalName = uniqueName(workName, usedNames: &usedNames)
                } else {
                    finalName = "\(singleBase).\(extensionName)"
                }
                let finalURL = folder.appendingPathComponent(finalName)
                do {
                    try fm.moveItem(at: workURL, to: finalURL)
                    results.append(FontConversionFile(sourceURL: source, outputURL: finalURL, errorMessage: nil))
                } catch {
                    results.append(FontConversionFile(sourceURL: source, outputURL: nil, errorMessage: error.localizedDescription))
                }
            }
            for message in errorMessages {
                results.append(FontConversionFile(sourceURL: source, outputURL: nil, errorMessage: clip(message)))
            }
            if results.count == beforeCount {
                results.append(FontConversionFile(sourceURL: source, outputURL: nil, errorMessage: fallbackError(from: log)))
            }
        }

        let result = FontConversionResult(familyName: familyName, format: format, outputFolder: folder, files: results)
        if result.convertedFiles.isEmpty {
            try? fm.removeItem(at: folder)
        }
        return result
    }

    private static func uniqueName(_ name: String, usedNames: inout Set<String>) -> String {
        if !usedNames.contains(name.lowercased()) {
            usedNames.insert(name.lowercased())
            return name
        }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var number = 2
        var candidate = "\(base) \(number).\(ext)"
        while usedNames.contains(candidate.lowercased()) {
            number += 1
            candidate = "\(base) \(number).\(ext)"
        }
        usedNames.insert(candidate.lowercased())
        return candidate
    }

    private static func fallbackError(from log: String) -> String {
        let lines = log
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let skipPrefixes = [
            "Copyright", "License", "with many", "Version:", "Based on", "Core python",
            "The following table", "Ignoring '", "Use-my-metrics", "The glyph named", "But its name",
            "Compressed ", "Open ", "Saving "
        ]
        let interesting = lines.filter { line in
            if skipPrefixes.contains(where: { line.hasPrefix($0) }) { return false }
            let lower = line.lowercased()
            return lower.contains("error") || lower.contains("failed") || lower.contains("unable")
                || lower.contains("cannot") || lower.contains("could not") || lower.contains("no such")
                || lower.contains("not a ") || lower.contains("unsupported") || lower.contains("invalid")
        }
        if let last = interesting.last {
            return clip(last)
        }
        return "FontForge could not convert this file."
    }

    private static func clip(_ text: String) -> String {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count <= 180 { return cleaned }
        return String(cleaned.prefix(177)) + "…"
    }
}
