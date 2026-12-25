import AppKit
import SwiftUI

/// Sheet that browses the Google Fonts catalog from fonts.google.com and
/// installs families into My Fonts.
struct GoogleFontsBrowser: View {
    @EnvironmentObject private var library: FontLibrary
    @EnvironmentObject private var google: GoogleFontsStore
    @EnvironmentObject private var preview: PreviewModel

    @State private var searchText = ""
    @State private var selectedName: String?

    let onClose: () -> Void
    let onReveal: (String) -> Void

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
        .frame(width: 800, height: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            google.loadCachedCatalog()
            pickFirstIfNeeded()
            await google.prepareCatalog()
            pickFirstIfNeeded()
        }
        .onChange(of: selectedName) { _, _ in
            if let font = selectedFont {
                google.loadPreview(for: font)
            }
        }
    }

    private func pickFirstIfNeeded() {
        guard selectedName == nil, !google.catalog.isEmpty else { return }
        selectedName = filteredFonts.first?.name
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
            List(selection: $selectedName) {
                ForEach(filteredFonts) { font in
                    GoogleFontRow(
                        font: font,
                        isInstalled: installedNames.contains(font.name),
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
            GoogleFontDetail(font: font, onReveal: onReveal)
        } else {
            ContentUnavailableView(
                "Select a Font",
                systemImage: "globe",
                description: Text("Choose a Google font to see a preview and install it into My Fonts.")
            )
        }
    }
}

// MARK: - Row

struct GoogleFontRow: View {
    let font: GoogleFont
    let isInstalled: Bool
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

    let font: GoogleFont
    let onReveal: (String) -> Void

    private var installedFamilies: [FontFamily] {
        google.installedLibraryFamilies(for: font, in: library)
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
                    Button {
                        openOnGoogleFonts()
                    } label: {
                        Label("Open on Google Fonts", systemImage: "safari")
                    }
                }
                Text("To remove this font, use Remove from My Fonts in the library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 10) {
                    Button {
                        Task { await google.install(font, library: library) }
                    } label: {
                        Label("Install to My Fonts", systemImage: "arrow.down.circle")
                    }
                    .help("Download this family from fonts.google.com and install it into ~/Library/Fonts")
                    Button {
                        openOnGoogleFonts()
                    } label: {
                        Label("Open on Google Fonts", systemImage: "safari")
                    }
                }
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
                Text("Install downloads this font's files from fonts.google.com into ~/Library/Fonts. Google Fonts are free to use under their open licenses. Font sets work after install.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func openOnGoogleFonts() {
        if let url = GoogleFontsService.specimenURL(for: font.name) {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(GoogleFontsService.websiteURL)
        }
    }
}
