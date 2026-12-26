import AppKit
import SwiftUI

extension ContentView {
    // MARK: - Font list

    @ViewBuilder
    var fontList: some View {
        if sidebarItem == .dashboard {
            DashboardQuickActions(
                onAddFonts: addFonts,
                onConvertFontFile: chooseFontFilesToConvert,
                onAddFolder: addFolder,
                onConnectServer: startServerConnect,
                onAddServerLogin: { serverLoginForm.startAdd() },
                onAddGoogleFonts: { showGoogleFonts = true },
                onFindFontFromImage: { showFindFont = true },
                onAddWebsite: startAddWebsite,
                onNewSet: { startNewSet() }
            )
        } else if let website = currentWebsite {
            WebsiteSearchPane(site: website, query: $websiteQuery) { searchWebsite(website) }
        } else {
            libraryFontList
        }
    }

    var libraryFontList: some View {
        VStack(spacing: 0) {
            searchField
            if let currentSet {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Label(setCountText(currentSet), systemImage: "folder")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Label(currentSet.isActive ? "Active" : "Inactive", systemImage: currentSet.isActive ? "checkmark.circle.fill" : "circle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(currentSet.isActive ? Color.green : Color.secondary)
                            .help(currentSet.isActive ? "This set is active" : "This set is inactive")
                    }
                    HStack(spacing: 8) {
                        Button {
                            toggleSetActivation(currentSet)
                        } label: {
                            Label(currentSet.isActive ? "Deactivate Set" : "Activate Set", systemImage: currentSet.isActive ? "bolt.slash" : "bolt.fill")
                        }
                        .controlSize(.small)
                        .help(currentSet.isActive ? "Turn off the My Fonts fonts in this set" : "Turn on the fonts in this set")
                        Spacer(minLength: 4)
                        Button {
                            packageFontSet(currentSet)
                        } label: {
                            Label("Package…", systemImage: "shippingbox")
                        }
                        .controlSize(.small)
                        .help("Copy this set's fonts into a folder that you choose")
                    }
                    Button {
                        startConvert(fontSet: currentSet)
                    } label: {
                        Label("Convert Set…", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                    .help("Convert all fonts in this set to one format in one folder")
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
            Divider()
            if currentFolder != nil {
                folderContent
            } else if filteredFamilies.isEmpty && inactiveNamesInCurrentSet.isEmpty {
                emptyListState
            } else {
                List(selection: familySelection) {
                    ForEach(filteredFamilies) { family in
                        FontRow(
                            family: family,
                            isInCurrentSet: currentSet.map { sets.contains($0.id, family: family.name) } ?? false,
                            isGoogleFont: google.googleName(forLibraryFamily: family.id, in: library) != nil
                        )
                        .tag(family.id)
                        .contextMenu { rowMenu(family) }
                    }
                    if !inactiveNamesInCurrentSet.isEmpty {
                        Section("Inactive Fonts") {
                            ForEach(inactiveNamesInCurrentSet, id: \.self) { name in
                                InactiveFontRow(name: name)
                                    .contextMenu {
                                        if let currentSet {
                                            Button("Activate Set") { toggleSetActivation(currentSet) }
                                            Button("Convert Font…") { startConvertInactiveFont(named: name) }
                                            Button("Remove from \"\(currentSet.name)\"") {
                                                removeFromSet(name, setID: currentSet.id)
                                            }
                                        }
                                    }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search Fonts", text: $searchText)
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
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
        .padding(10)
    }

    @ViewBuilder
    var folderContent: some View {
        if let folder = currentFolder {
            switch folders.state(for: folder.id) {
            case .scanning?:
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Scanning “\(folder.name)”…")
                        .font(.callout)
                    Text(folder.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unavailable(let message)?:
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)
                    Text("Folder Not Available")
                        .font(.headline)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Scan Again") { folders.rescan(folder.id) }
                        .controlSize(.small)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded?:
                if filteredFolderFonts.isEmpty {
                    emptyFolderList
                } else {
                    List(selection: folderSelection) {
                        ForEach(filteredFolderFonts) { font in
                            FolderFontRow(font: font)
                                .tag(font.family)
                                .contextMenu { folderRowMenu(font) }
                        }
                    }
                    .listStyle(.inset)
                }
            case nil:
                Color.clear
            }
        }
    }

    var emptyFolderList: some View {
        VStack(spacing: 10) {
            Image(systemName: searchText.isEmpty ? "character.cursor.ibeam" : "magnifyingglass")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text(searchText.isEmpty ? "No Fonts Found" : "No Results")
                .font(.headline)
            Text(searchText.isEmpty ? "FontDesk found no .otf, .ttf, .ttc or .otc files in this folder." : "Try a different name or style.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    func folderRowMenu(_ font: FolderFont) -> some View {
        if font.isAdobeManaged {
            Button("Find in Adobe Fonts…") { openAdobeFonts(for: font.family) }
        } else if isFolderFontInstalled(font) {
            Button("Installed in My Fonts") {}.disabled(true)
            Button("Convert Font…") { startConvert(folderFont: font) }
        } else {
            Button("Install to My Fonts") { installFolderFont(font) }
            Button("Convert Font…") { startConvert(folderFont: font) }
        }
        websiteSearchMenu(for: font.family)
        locationMenuItems(for: font.fileURLs)
    }

    @ViewBuilder
    func websiteSearchMenu(for name: String) -> some View {
        let searchable = websites.websites.filter { $0.canSearch }
        if !searchable.isEmpty {
            Divider()
            Menu("Search for Font on Website") {
                ForEach(searchable) { site in
                    Button(site.name) { searchWebsiteFor(site, query: name) }
                }
            }
        }
    }

    @ViewBuilder
    func locationMenuItems(for urls: [URL]) -> some View {
        if !urls.isEmpty {
            Divider()
            ForEach(FontLocationText.folders(for: urls), id: \.self) { folder in
                Button("Location: \(FontLocationText.abbreviated(folder))") {}
                    .disabled(true)
            }
            Button("Show in Finder") { revealInFinder(urls) }
            Button("Copy File Path") { copyPaths(urls) }
        }
    }

    var emptyListState: some View {
        VStack(spacing: 10) {
            Image(systemName: searchText.isEmpty ? "character.cursor.ibeam" : "magnifyingglass")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text(emptyListTitle)
                .font(.headline)
            if searchText.isEmpty, (sidebarItem ?? .all) == .adobe {
                Text("Fonts you add at fonts.adobe.com in FontDesk show here after Creative Cloud installs them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Add Adobe Fonts…") { presentAdobeFonts(at: AdobeFontsService.homeURL) }
                    .controlSize(.small)
            } else if searchText.isEmpty, (sidebarItem ?? .all) == .google {
                Text("Install fonts from Google Fonts to see them here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Add Google Fonts…") { showGoogleFonts = true }
                    .controlSize(.small)
            } else if searchText.isEmpty, (sidebarItem ?? .all) == .activeFonts {
                Text("Activate a font set to see its fonts here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else if searchText.isEmpty, case .set = sidebarItem ?? .all {
                Text("Drag fonts onto this set in the sidebar, or add them from any font preview.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else if !searchText.isEmpty {
                Text("Try a different name or style.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    func rowMenu(_ family: FontFamily) -> some View {
        Menu("Add to Font Set") {
            ForEach(sets.sets) { fontSet in
                Button(fontSet.name) {
                    addToSet(family, setID: fontSet.id)
                }
                .disabled(fontSet.families.contains(family.name))
            }
            if !sets.sets.isEmpty { Divider() }
            Button("New Font Set…") { startNewSet(addingFamily: family.name) }
        }
        if let currentSet {
            Button("Remove from \"\(currentSet.name)\"") {
                removeFromSet(family.name, setID: currentSet.id)
            }
        }
        Divider()
        switch family.source {
        case .adobe:
            Button("Find in Adobe Fonts…") { openAdobeFonts(for: family.name) }
        case .user:
            Button("Convert Font…") { startConvert(family: family) }
            Button("Remove from My Fonts…", role: .destructive) { confirm = .removeFont(family.id) }
        case .system, .library:
            EmptyView()
        }
        websiteSearchMenu(for: family.name)
        locationMenuItems(for: family.urls)
    }

    // MARK: - Detail

    @ViewBuilder
    var detailPane: some View {
        if sidebarItem == .dashboard {
            dashboardView
        } else if let website = currentWebsite {
            WebsiteDetailView(
                site: website,
                onOpen: { openWebsite(website) },
                onEdit: { startEditWebsite(website) },
                onRemove: { confirm = .removeWebsite(website.id, website.name) }
            )
        } else if let folder = currentFolder {
            if case .folder(let folderID, let family)? = preview.selection,
               folderID == folder.id,
               let font = folders.font(folderID: folderID, family: family) {
                folderDetailView(folder: folder, font: font)
            } else {
                noSelectionView
            }
        } else if let family = selectedFamily {
            detailView(family)
        } else {
            noSelectionView
        }
    }

    var dashboardView: some View {
        DashboardView(
            sidebarItem: $sidebarItem,
            showGoogleFonts: $showGoogleFonts,
            connectingServerID: connectingServerID,
            onAddFolder: addFolder,
            onConnectServer: startServerConnect,
            onAddServerLogin: { serverLoginForm.startAdd() },
            onEditServerLogin: { serverLoginForm.startEdit($0, store: servers) },
            onConnectServerLogin: { connectSavedServer($0) },
            onRemoveServerLogin: { confirm = .removeServer($0.id, $0.displayName) },
            onNewSet: { startNewSet() },
            onAddWebsite: startAddWebsite,
            onConvertSet: { startConvert(fontSet: $0) },
            onPackageSet: { packageFontSet($0) },
            onToggleSet: { toggleSetActivation($0) },
            onShowAdobeFonts: { url in presentAdobeFonts(at: url) },
            onOpenCreativeCloud: openCreativeCloud,
            onOpenGoogleFonts: { openURL("https://fonts.google.com/") },
            onFindFontFromImage: { showFindFont = true }
        )
    }

    var noSelectionView: some View {
        ContentUnavailableView(
            "No Font Selected",
            systemImage: "character.cursor.ibeam",
            description: Text("Select a font to see its preview, styles and project sets.")
        )
    }

    func detailView(_ family: FontFamily) -> some View {
        let face = family.faces.first(where: { $0.id == selectedFaceID }) ?? family.faces.first
        let resolved = SelectionResolver.resolve(.library(family.id), library: library, folders: folders)
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                detailHeader(family)
                previewSection(
                    fontSource: .named(face?.postScriptName ?? family.regularFaceName),
                    familyName: family.name
                )
                stylesSection(options: resolved?.faces ?? [], selectedID: face?.id)
                actionsSection(family)
                infoSection(family, face: face)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    func folderDetailView(folder: FontFolder, font: FolderFont) -> some View {
        let resolved = SelectionResolver.resolve(.folder(folder.id, font.family), library: library, folders: folders)
        let face = resolved?.face(id: selectedFaceID) ?? resolved?.faces.first
        let result = folders.result(for: folder.id)
        let location = result?.location ?? .unknown
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(font.family)
                        .font(.system(size: 26, weight: .bold))
                        .textSelection(.enabled)
                    HStack(spacing: 8) {
                        if font.isAdobeManaged {
                            SourceBadge(source: .adobe)
                        } else {
                            SourceBadge(label: location.label, icon: location.iconName)
                        }
                        Text(font.stylesText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Label(folder.name, systemImage: location.iconName)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let resolved, let face {
                    previewSection(fontSource: face.source, familyName: font.family)
                    stylesSection(options: resolved.faces, selectedID: face.id)
                }

                folderActionsSection(font: font)
                folderInfoSection(folder: folder, font: font, face: face, result: result)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    func detailHeader(_ family: FontFamily) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(family.name)
                .font(.system(size: 26, weight: .bold))
                .textSelection(.enabled)
            HStack(spacing: 8) {
                SourceBadge(source: family.source)
                if google.googleName(forLibraryFamily: family.id, in: library) != nil {
                    SourceBadge(label: "Google Fonts", icon: "globe")
                }
                Text(family.stylesText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    func previewSection(fontSource: PreviewFontSource, familyName: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                sectionTitle("Preview")
                ViewThatFits(in: .horizontal) {
                    Text("Type to try this font")
                    Text("Type to try")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Spacer(minLength: 8)
                PreviewControls()
            }
            FontPreviewBox(
                text: $preview.text,
                fontSource: fontSource,
                fontSize: CGFloat(preview.size),
                placeholder: "Type here to try \(familyName)…"
            )
            .frame(height: 220)
        }
    }

    func stylesSection(options: [ResolvedFace], selectedID: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Styles")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .leading)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(options) { option in
                    let isSelected = option.id == selectedID
                    Button {
                        selectedFaceID = option.id
                    } label: {
                        Text(option.style)
                            .font(option.source.swiftUIFont(size: 16))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(isSelected ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: isSelected ? 1.5 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(option.postScriptName)
                }
            }
        }
    }

    func folderActionsSection(font: FolderFont) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Folder Font")
            if font.isAdobeManaged {
                HStack(spacing: 10) {
                    Button {
                        openAdobeFonts(for: font.family)
                    } label: {
                        Label("Find in Adobe Fonts…", systemImage: "magnifyingglass")
                    }
                    Button {
                        openCreativeCloud()
                    } label: {
                        Label("Open in Creative Cloud", systemImage: "cloud")
                    }
                }
                Text("These files are in an Adobe Fonts cache folder, and Adobe's terms do not allow copying them. Add or remove this font at fonts.adobe.com in FontDesk or in Creative Cloud.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 10) {
                    if isFolderFontInstalled(font) {
                        Label("Installed in My Fonts", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            installFolderFont(font)
                        } label: {
                            Label("Install to My Fonts", systemImage: "arrow.down.circle")
                        }
                        .help("Copy this font's files from the folder into ~/Library/Fonts")
                    }
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting(font.fileURLs)
                    } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                    Button {
                        startConvert(folderFont: font)
                    } label: {
                        Label("Convert Font…", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .help("Save a copy of this font's files in another format")
                    Spacer()
                }
                Text("Install copies this font's files from the folder into ~/Library/Fonts. The files stay in the folder too. Convert saves a copy in another format. Font sets work with installed fonts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func scanSummary(_ result: FolderScanResult) -> String {
        let families = result.fonts.count == 1 ? "1 family" : "\(result.fonts.count) families"
        let files = result.filesScanned == 1 ? "1 font file" : "\(result.filesScanned) font files"
        if result.unreadableFiles > 0 {
            let unreadable = result.unreadableFiles == 1 ? "1 unreadable file" : "\(result.unreadableFiles) unreadable files"
            return "\(families) in \(files) (\(unreadable))"
        }
        return "\(families) in \(files)"
    }

    func isFolderFontInstalled(_ font: FolderFont) -> Bool {
        let installedNames = Set(library.families.filter { $0.source == .user }.flatMap { $0.faces.map(\.id) })
        return font.faces.allSatisfy { installedNames.contains($0.id) }
    }

    func folderInfoSection(folder: FontFolder, font: FolderFont, face: ResolvedFace?, result: FolderScanResult?) -> some View {
        let location = result?.location ?? .unknown
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Details")
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("Folder").foregroundStyle(.secondary)
                    Text(folder.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
                GridRow {
                    Text("Location").foregroundStyle(.secondary)
                    Text(location.label)
                }
                if let result {
                    GridRow {
                        Text("Scan").foregroundStyle(.secondary)
                        Text(scanSummary(result))
                    }
                }
                GridRow {
                    Text("Styles").foregroundStyle(.secondary)
                    Text("\(font.faces.count)")
                }
                if let face {
                    GridRow {
                        Text("PostScript name").foregroundStyle(.secondary)
                        Text(face.postScriptName)
                            .textSelection(.enabled)
                    }
                }
                ForEach(font.fileURLs, id: \.self) { url in
                    GridRow {
                        Text("File").foregroundStyle(.secondary)
                        Text(url.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(2)
                    }
                }
            }
            .font(.callout)
        }
    }

    func actionsSection(_ family: FontFamily) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Project Sets")
            HStack(spacing: 10) {
                Menu {
                    ForEach(sets.sets) { fontSet in
                        let alreadyAdded = fontSet.families.contains(family.name)
                        Button {
                            addToSet(family, setID: fontSet.id)
                        } label: {
                            Label(fontSet.name, systemImage: alreadyAdded ? "checkmark" : "folder")
                        }
                        .disabled(alreadyAdded)
                    }
                    if !sets.sets.isEmpty { Divider() }
                    Button("New Font Set…") { startNewSet(addingFamily: family.name) }
                } label: {
                    Label("Add to Font Set", systemImage: "folder.badge.plus")
                }
                if let currentSet {
                    Button {
                        removeFromSet(family.name, setID: currentSet.id)
                    } label: {
                        Label("Remove from \"\(currentSet.name)\"", systemImage: "folder.badge.minus")
                    }
                }
                Spacer()
            }

            Divider()

            sectionTitle("\(family.source.label) Font")

            switch family.source {
            case .user:
                Button(role: .destructive) {
                    confirm = .removeFont(family.id)
                } label: {
                    Label("Remove from My Fonts…", systemImage: "trash")
                }
                Text("Removes the font files from ~/Library/Fonts and moves them to the Trash.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .adobe:
                HStack(spacing: 10) {
                    Button {
                        openAdobeFonts(for: family.name)
                    } label: {
                        Label("Find in Adobe Fonts…", systemImage: "magnifyingglass")
                    }
                    Button {
                        openCreativeCloud()
                    } label: {
                        Label("Open in Creative Cloud", systemImage: "cloud")
                    }
                }
                Text("Creative Cloud turns Adobe Fonts on and off, as your Adobe license requires. Add or remove fonts at fonts.adobe.com in FontDesk.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .library, .system:
                Text("This font is installed for all users or supplied by macOS. It cannot be removed here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            sectionTitle("Convert Font")
            switch family.source {
            case .user:
                Button {
                    startConvert(family: family)
                } label: {
                    Label("Convert Font…", systemImage: "arrow.triangle.2.circlepath")
                }
                Text("Save a copy of this font in another format, such as .otf, .woff or .pfb. The original files stay in My Fonts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .adobe:
                Text("Adobe Fonts are managed by Creative Cloud. FontDesk does not convert Adobe Fonts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .library, .system:
                Text("FontDesk converts fonts in My Fonts and your own folders. It does not copy or convert system or all-users fonts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func infoSection(_ family: FontFamily, face: FontFace?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Details")
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("Source").foregroundStyle(.secondary)
                    Text(family.source.label)
                }
                if let googleName = google.googleName(forLibraryFamily: family.id, in: library) {
                    GridRow {
                        Text("Google Fonts").foregroundStyle(.secondary)
                        Text(googleName)
                    }
                }
                GridRow {
                    Text("Styles").foregroundStyle(.secondary)
                    Text("\(family.faces.count)")
                }
                if let face {
                    GridRow {
                        Text("PostScript name").foregroundStyle(.secondary)
                        Text(face.postScriptName)
                            .textSelection(.enabled)
                    }
                }
                ForEach(family.urls, id: \.self) { url in
                    GridRow {
                        Text("File").foregroundStyle(.secondary)
                        Text(url.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(2)
                    }
                }
            }
            .font(.callout)
            if !family.urls.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        revealInFinder(family.urls)
                    } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                    Button {
                        copyPaths(family.urls)
                    } label: {
                        Label("Copy File Path", systemImage: "doc.on.doc")
                    }
                    Spacer()
                }
            }
        }
    }

    func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .fixedSize()
    }

}
