import AppKit
import SwiftUI

/// Sheet that browses the Google Fonts catalog from fonts.google.com and
/// installs families into My Fonts or a font set.
struct GoogleFontsBrowser: View {
    @EnvironmentObject private var library: FontLibrary
    @EnvironmentObject private var google: GoogleFontsStore
    @EnvironmentObject private var preview: PreviewModel

    @State private var searchText = ""
    @State private var selectedName: String?

    /// Text to put in the search field when the browser opens, for example a
    /// font name sent from Find Font from Image.
    var initialSearch: String = ""
    let onClose: () -> Void
    let onReveal: (String) -> Void
    let onShowSet: (UUID) -> Void

    private var filteredFonts: [GoogleFont] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return google.catalog }
        return google.catalog.filter { font in
            font.name.localizedCaseInsensitiveContains(query)
                || font.category.localizedCaseInsensitiveContains(query)
        }
    }

    private var selectedFont: GoogleFont? {
        guard let selectedName else { return nil }
        return google.catalog.first { $0.name == selectedName }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                listColumn
                    .frame(width: 290)
                Divider()
                detailColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 680, idealWidth: 800, maxWidth: .infinity, minHeight: 460, idealHeight: 580, maxHeight: .infinity)
        .background(ResizableSheetWindow(initialSize: NSSize(width: 800, height: 580), minSize: NSSize(width: 680, height: 460)))
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            let trimmed = initialSearch.trimmingCharacters(in: .whitespacesAndNewlines)
            if searchText.isEmpty, !trimmed.isEmpty {
                searchText = trimmed
            }
            google.loadCachedCatalog()
            syncSelectionToFilter()
            await google.prepareCatalog()
            syncSelectionToFilter()
        }
        .onChange(of: searchText) { _, _ in
            syncSelectionToFilter()
        }
        .onChange(of: selectedName) { _, newValue in
            if newValue == nil {
                syncSelectionToFilter()
            } else if let font = selectedFont {
                google.loadPreview(for: font)
            }
        }
    }

    /// Keeps the detail column on a font that is in the current results. When
    /// the selected font is filtered out, the first result is selected.
    private func syncSelectionToFilter() {
        let results = filteredFonts
        if let name = selectedName, results.contains(where: { $0.name == name }) {
            return
        }
        let newName = results.first?.name
        if newName != selectedName {
            selectedName = newName
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "globe")
                .font(.title2)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Google Fonts")
                    .font(.title2.weight(.bold))
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if google.isRefreshingCatalog {
                ProgressView()
                    .controlSize(.small)
            }
            Button {
                Task { await google.refreshCatalog() }
            } label: {
                Label("Reload List", systemImage: "arrow.clockwise")
            }
            .controlSize(.small)
            .disabled(google.isRefreshingCatalog)
            .help("Get the newest Google Fonts list from fonts.google.com")
            Button("Done") { onClose() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var headerSubtitle: String {
        switch google.catalogState {
        case .loading:
            return "Loading the font list from fonts.google.com…"
        case .failed:
            return "Could not load the font list."
        case .loaded, .idle:
            if google.catalog.isEmpty { return "Fonts from fonts.google.com" }
            let count = google.catalog.count
            let base = count == 1 ? "1 family" : "\(count) families"
            return google.isRefreshingCatalog ? "\(base) · Updating…" : "\(base) from fonts.google.com"
        }
    }

    // MARK: List column

    private var listColumn: some View {
        VStack(spacing: 0) {
            searchField
            if let note = google.catalogNote {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            listContent
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search Google Fonts", text: $searchText)
                .textFieldStyle(.plain)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
        .padding(10)
    }

    @ViewBuilder
    private var listContent: some View {
        if google.catalog.isEmpty {
            catalogPlaceholder
        } else if filteredFonts.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                Text("No Results")
                    .font(.headline)
                Text("Try a different name or category.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let installedNames = google.installedGoogleNames(in: library)
            let turnedOffNames = google.turnedOffGoogleNames()
            List(selection: $selectedName) {
                ForEach(filteredFonts) { font in
                    GoogleFontRow(
                        font: font,
                        isInstalled: installedNames.contains(font.name),
                        isTurnedOff: turnedOffNames.contains(font.name),
                        isWorking: google.isWorking(font.name)
                    )
                    .tag(font.name)
                }
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder
    private var catalogPlaceholder: some View {
        VStack(spacing: 10) {
            switch google.catalogState {
            case .loading, .idle:
                ProgressView()
                Text("Loading Google Fonts…")
                    .font(.callout)
                Text("Reading the catalog from fonts.google.com.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text("Could Not Load Google Fonts")
                    .font(.headline)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") {
                    Task { await google.refreshCatalog() }
                }
                .controlSize(.small)
                Button("Open Google Fonts") {
                    NSWorkspace.shared.open(GoogleFontsService.websiteURL)
                }
                .controlSize(.small)
            case .loaded:
                Text("No Fonts")
                    .font(.headline)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Detail column

    @ViewBuilder
    private var detailColumn: some View {
        if let font = selectedFont {
            GoogleFontDetail(font: font, onReveal: onReveal, onShowSet: onShowSet)
                .id(font.name)
        } else if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !google.catalog.isEmpty {
            ContentUnavailableView(
                "No Results",
                systemImage: "magnifyingglass",
                description: Text("No Google font matches \"\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))\".")
            )
        } else {
            ContentUnavailableView(
                "Select a Font",
                systemImage: "globe",
                description: Text("Choose a Google font to see a preview and install it into My Fonts or a font set.")
            )
        }
    }
}

// MARK: - Row

struct GoogleFontRow: View {
    let font: GoogleFont
    let isInstalled: Bool
    let isTurnedOff: Bool
    let isWorking: Bool

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(font.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text("\(font.category) · \(font.stylesText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if isWorking {
                ProgressView()
                    .controlSize(.mini)
            } else if isInstalled {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .help("Installed in My Fonts")
            } else if isTurnedOff {
                Image(systemName: "bolt.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Turned off in FontDesk. Activate its font set to turn it on.")
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Detail

struct GoogleFontDetail: View {
    @EnvironmentObject private var library: FontLibrary
    @EnvironmentObject private var google: GoogleFontsStore
    @EnvironmentObject private var preview: PreviewModel
    @EnvironmentObject private var sets: FontSetStore

    let font: GoogleFont
    let onReveal: (String) -> Void
    let onShowSet: (UUID) -> Void
    @State private var setMessage: String?

    private var installedFamilies: [FontFamily] {
        google.installedLibraryFamilies(for: font, in: library)
    }

    /// Family names of this Google font that FontDesk turned off and keeps in
    /// its Inactive Fonts folder.
    private var turnedOffFamilyNames: [String] {
        google.turnedOffFamilyNames(for: font)
    }

    private var turnedOffSets: [FontSet] {
        let names = Set(turnedOffFamilyNames)
        guard !names.isEmpty else { return [] }
        return sets.sets.filter { fontSet in fontSet.families.contains { names.contains($0) } }
    }

    private var previewSource: PreviewFontSource? {
        if let family = installedFamilies.first {
            return .named(family.regularFaceName)
        }
        if case .ready(let source)? = google.previewState(for: font) {
            return source
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(font.name)
                        .font(.system(size: 24, weight: .bold))
                        .textSelection(.enabled)
                    HStack(spacing: 6) {
                        Text(font.category)
                        Text("·")
                        Text(font.stylesText)
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }

                previewSection
                stylesSection
                installSection
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .fixedSize()
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Preview")
            if let previewSource {
                FontPreviewBox(
                    text: $preview.text,
                    fontSource: previewSource,
                    fontSize: 28,
                    placeholder: "Type to try \(font.name)…"
                )
                .frame(height: 112)
            } else {
                previewPlaceholder
            }
        }
    }

    @ViewBuilder
    private var previewPlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.quaternary)
            if case .failed? = google.previewState(for: font) {
                VStack(spacing: 6) {
                    Text("Preview not available right now.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Try Preview Again") {
                        google.reloadPreview(for: font)
                    }
                    .controlSize(.small)
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading preview…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(height: 112)
    }

    private var stylesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Styles")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 104), spacing: 6, alignment: .leading)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(font.styles) { style in
                    Text(style.styleName)
                        .font(.caption)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(nsColor: .controlBackgroundColor)))
                        .overlay(Capsule().strokeBorder(.quaternary))
                }
            }
        }
    }

    @ViewBuilder
    private var installSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Install")
            if case .working(let stage)? = google.installStates[font.name] {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(stage)
                        .font(.callout)
                }
            } else if let family = installedFamilies.first {
                Label("Installed in My Fonts", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let notice = google.installNotice(for: font) {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button {
                        onReveal(family.id)
                    } label: {
                        Label("Show in My Fonts", systemImage: "person")
                    }
                    Menu {
                        ForEach(sets.sets) { fontSet in
                            let already = installedFamilies.allSatisfy { sets.contains(fontSet.id, family: $0.name) }
                            Button {
                                addToSet(fontSet)
                            } label: {
                                Label(setMenuTitle(fontSet), systemImage: already ? "checkmark" : "folder")
                            }
                            .disabled(already)
                        }
                    } label: {
                        Label("Add to Font Set", systemImage: "folder.badge.plus")
                    }
                    .disabled(sets.sets.isEmpty)
                    .help("Add this font to a font set in the sidebar")
                }
                Button {
                    openOnGoogleFonts()
                } label: {
                    Label("Open on Google Fonts", systemImage: "safari")
                }
                noteForSets
                setMessageText
                Text("To remove this font, use Remove from My Fonts in the library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !turnedOffFamilyNames.isEmpty {
                turnedOffSection
            } else {
                HStack(spacing: 10) {
                    Button {
                        Task { await google.install(font, library: library) }
                    } label: {
                        Label("Install to My Fonts", systemImage: "arrow.down.circle")
                    }
                    .help("Download this family from fonts.google.com and install it into ~/Library/Fonts")
                    Menu {
                        ForEach(sets.sets) { fontSet in
                            Button {
                                installAndAdd(to: fontSet)
                            } label: {
                                Label(setMenuTitle(fontSet), systemImage: "folder.badge.plus")
                            }
                        }
                    } label: {
                        Label("Install to Font Set", systemImage: "folder.badge.plus")
                    }
                    .disabled(sets.sets.isEmpty)
                    .help("Download this font into My Fonts and add it to a font set")
                }
                Button {
                    openOnGoogleFonts()
                } label: {
                    Label("Open on Google Fonts", systemImage: "safari")
                }
                noteForSets
                if case .failed(let message)? = google.installStates[font.name] {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                setMessageText
                Text("Install downloads this font's files from fonts.google.com into ~/Library/Fonts. Google Fonts are free to use under their open licenses. Install to Font Set also adds the font to the set, and turns it off when the set is inactive.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Shown for a Google font that is already installed, but turned off
    /// because FontDesk keeps its files in the Inactive Fonts folder.
    @ViewBuilder
    private var turnedOffSection: some View {
        Label("Turned off in FontDesk", systemImage: "bolt.slash.fill")
            .font(.callout)
            .foregroundStyle(.secondary)
        Text(turnedOffExplanation)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
            if let fontSet = turnedOffSets.first {
                Button {
                    onShowSet(fontSet.id)
                } label: {
                    Label("Show Font Set", systemImage: "folder")
                }
                .help("Open \"\(fontSet.name)\" in the sidebar")
            }
            Menu {
                ForEach(sets.sets) { fontSet in
                    let already = turnedOffFamilyNames.allSatisfy { sets.contains(fontSet.id, family: $0) }
                    Button {
                        addToSet(fontSet)
                    } label: {
                        Label(setMenuTitle(fontSet), systemImage: already ? "checkmark" : "folder")
                    }
                    .disabled(already)
                }
            } label: {
                Label("Add to Font Set", systemImage: "folder.badge.plus")
            }
            .disabled(sets.sets.isEmpty)
            .help("Add this font to a font set in the sidebar")
        }
        Button {
            openOnGoogleFonts()
        } label: {
            Label("Open on Google Fonts", systemImage: "safari")
        }
        noteForSets
        setMessageText
        Text("FontDesk keeps this font's files in its Inactive Fonts folder. Do not install it again. Activate the font set to turn the font on, or add it to an active set.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var turnedOffExplanation: String {
        let holders = turnedOffSets
        let inactiveHolders = holders.filter { !$0.isActive }
        if inactiveHolders.count == 1 {
            return "This font is installed and turned off because the font set \"\(inactiveHolders[0].name)\" is inactive."
        }
        if inactiveHolders.count > 1 {
            let names = inactiveHolders.map { "\"\($0.name)\"" }.joined(separator: ", ")
            return "This font is installed and turned off because these font sets are inactive: \(names)."
        }
        if holders.count == 1 {
            return "This font is installed and turned off in FontDesk. It is in the font set \"\(holders[0].name)\"."
        }
        return "This font is installed and turned off in FontDesk."
    }

    @ViewBuilder
    private var noteForSets: some View {
        if sets.sets.isEmpty {
            Text("To install into a font set, make a font set in the sidebar first.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var setMessageText: some View {
        if let setMessage {
            Text(setMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func setMenuTitle(_ fontSet: FontSet) -> String {
        fontSet.isActive ? fontSet.name : "\(fontSet.name) (inactive)"
    }

    private func addToSet(_ fontSet: FontSet) {
        let names = installedFamilies.isEmpty ? turnedOffFamilyNames : installedFamilies.map(\.name)
        guard !names.isEmpty else { return }
        let result = FontSetMembership.add(names, to: fontSet.id, sets: sets, library: library)
        setMessage = summary(for: result, set: fontSet)
    }

    private func installAndAdd(to fontSet: FontSet) {
        setMessage = nil
        Task { @MainActor in
            await google.install(font, library: library)
            if case .failed = google.installStates[font.name] { return }
            let names = google.installedLibraryFamilies(for: font, in: library).map(\.name)
            guard !names.isEmpty else {
                setMessage = "The font did not install into My Fonts, so FontDesk did not add it to \"\(fontSet.name)\"."
                return
            }
            let result = FontSetMembership.add(names, to: fontSet.id, sets: sets, library: library)
            setMessage = summary(for: result, set: fontSet)
        }
    }

    private func summary(for result: FontSetAddResult, set fontSet: FontSet) -> String {
        var parts: [String] = []
        if !result.added.isEmpty {
            parts.append("Added to \"\(fontSet.name)\".")
        } else if !result.alreadyInSet.isEmpty {
            parts.append("Already in \"\(fontSet.name)\".")
        }
        if !result.turnedOff.isEmpty {
            parts.append("Turned off because this set is inactive. The files are kept in FontDesk.")
        }
        if !result.turnedOn.isEmpty {
            parts.append("Turned on because this set is active.")
        }
        if !result.notAvailable.isEmpty {
            parts.append("Not added: \(result.notAvailable.joined(separator: ", ")).")
        }
        return parts.joined(separator: " ")
    }

    private func openOnGoogleFonts() {
        if let url = GoogleFontsService.specimenURL(for: font.name) {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(GoogleFontsService.websiteURL)
        }
    }
}
