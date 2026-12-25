import AppKit
import SwiftUI

/// Sheet for converting one font, a set of chosen font files, or all fonts in
/// a font set into another format. FontDesk saves the converted files in one
/// new folder, so original font files are never changed. The result shows
/// inside this sheet.
struct FontConvertSheet: View {
    let request: FontConversionRequest

    @Environment(\.dismiss) private var dismiss
    @State private var format: FontFormat
    @State private var destination: URL
    @State private var isConverting = false
    @State private var convertedCount = 0
    @State private var errorMessage: String?
    @State private var result: FontConversionResult?
    private let toolAvailable = FontConverter.isAvailable

    init(request: FontConversionRequest) {
        self.request = request
        _format = State(initialValue: request.suggestedFormat)
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        _destination = State(initialValue: downloads ?? FileManager.default.homeDirectoryForCurrentUser)
    }

    var body: some View {
        Group {
            if let result {
                resultView(result)
            } else {
                formView
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    // MARK: - Form

    private var formView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(request.heading)
                .font(.headline)
            VStack(alignment: .leading, spacing: 3) {
                Text("Source: \(request.sourceSummary)")
                    .font(.callout)
                Text(request.origin)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let skippedNote = request.skippedNote {
                skippedNotice(skippedNote)
            }

            VStack(alignment: .leading, spacing: 6) {
                fieldLabel("Format")
                Picker("Format", selection: $format) {
                    ForEach(FontFormat.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 340, alignment: .leading)
                Text(format.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                fieldLabel("Save To")
                HStack(spacing: 8) {
                    Text((destination.path as NSString).abbreviatingWithTildeInPath)
                        .font(.caption)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 8)
                    Button("Choose Folder…") { chooseDestination() }
                        .disabled(isConverting)
                }
                Text(folderNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !toolAvailable {
                Label("FontDesk could not find FontForge, the tool that converts fonts. Put FontForge back in FontDesk, or install it in Applications.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                if isConverting {
                    ProgressView()
                        .controlSize(.small)
                    Text(progressText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isConverting)
                Button(request.convertButtonTitle) { startConversion() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isConverting || !toolAvailable || request.files.isEmpty)
            }
        }
    }

    // MARK: - Result

    private func resultView(_ result: FontConversionResult) -> some View {
        let converted = result.convertedFiles.count
        let failed = result.failedFiles.count
        let title: String
        if converted == 0 {
            title = request.isFontSet ? "Could Not Convert Set" : "Could Not Convert"
        } else if failed > 0 {
            title = request.isFontSet ? "Font Set Converted with Some Errors" : "Converted with Some Errors"
        } else {
            title = request.isFontSet ? "Font Set Converted" : "Font Converted"
        }
        let icon = converted == 0 ? "exclamationmark.triangle" : (failed > 0 ? "exclamationmark.triangle" : "checkmark.circle.fill")
        let tint: Color = converted == 0 ? .primary : (failed > 0 ? .orange : .green)
        return VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(tint)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(result.summaryMessage)
                        .font(.callout)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if let skippedNote = request.skippedNote {
                        Text(skippedNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 200)
            HStack(spacing: 10) {
                Spacer()
                if converted > 0 {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([result.outputFolder])
                    }
                }
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    /// Short skip notes show in full. Long lists scroll in a fixed-height box
    /// so the buttons at the bottom of the sheet always stay on screen.
    @ViewBuilder
    private func skippedNotice(_ note: String) -> some View {
        if note.count > 200 {
            VStack(alignment: .leading, spacing: 3) {
                ScrollView {
                    skippedLabel(note)
                }
                .frame(maxHeight: 64)
                .scrollIndicators(.visible)
                Text("Scroll the list to see all skipped fonts.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        } else {
            skippedLabel(note)
        }
    }

    private func skippedLabel(_ note: String) -> some View {
        Label(note, systemImage: "info.circle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var folderNote: String {
        if request.isFontSet {
            return "FontDesk saves all converted fonts in one new folder. Your original font files stay as they are. Check the font license before you share converted files."
        }
        return "FontDesk makes a new folder for the converted files. Your original font files stay as they are. Check the font license before you share converted files."
    }

    private var progressText: String {
        guard request.isFontSet else { return "Converting…" }
        let total = request.files.count
        let filesText = total == 1 ? "1 font file" : "\(total) font files"
        guard convertedCount > 0 else { return "Converting \(filesText)…" }
        return "Converting \(min(convertedCount, total)) of \(filesText)…"
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.title = request.isFontSet ? "Convert Font Set" : "Convert Font"
        panel.message = "Choose where to save the folder with the converted fonts."
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = destination
        if panel.runModal() == .OK, let url = panel.url {
            destination = url
        }
    }

    private func startConversion() {
        guard !isConverting else { return }
        errorMessage = nil
        isConverting = true
        convertedCount = 0
        let request = request
        let format = format
        let destination = destination
        Task { @MainActor in
            do {
                let output = try await FontConverter.convert(
                    files: request.files,
                    familyName: request.familyName,
                    to: format,
                    into: destination,
                    baseNameHints: request.preferredBaseNames,
                    progress: { done in
                        Task { @MainActor in convertedCount = done }
                    }
                )
                isConverting = false
                result = output
            } catch {
                isConverting = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
