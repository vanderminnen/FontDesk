import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension ContentView {
    // MARK: - Toolbar

    @ToolbarContentBuilder
    var toolbarContent: some ToolbarContent {
        if let version = updater.availableVersion {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    updater.openDownload()
                } label: {
                    Label("Update Available", systemImage: "arrow.down.circle")
                }
                .labelStyle(.titleAndIcon)
                .help("FontDesk \(version) is available. Open the download page.")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                openWindow(id: "preview")
            } label: {
                Label("Preview Window", systemImage: "macwindow.on.rectangle")
            }
            .help("Open the selected font in a separate preview window")
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("Add Font Files…") { addFonts() }
                Button("Convert Font File…") { chooseFontFilesToConvert() }
                Button("Add Font Folder…") { addFolder() }
                Button("Connect to Server…") { startServerConnect() }
                Button("Add Server Login…") { serverLoginForm.startAdd() }
                Button("Add Font Website…") { startAddWebsite() }
                Button("New Font Set…") { startNewSet() }
                Divider()
                Button("Add Adobe Fonts…") { presentAdobeFonts(at: AdobeFontsService.homeURL) }
                Button("Open Creative Cloud") { openCreativeCloud() }
                Button("Add Google Fonts…") { showGoogleFonts = true }
                Button("Open Google Fonts") { openURL("https://fonts.google.com/") }
                Button("Find Font from Image…") { showFindFont = true }
                Divider()
                Button("Refresh Fonts") { library.refresh() }
                Button("Scan All Folders") { folders.rescanAll() }
            } label: {
                Label("Add", systemImage: "plus")
            }
            .help("Add fonts, a server login, a font website or a font set, or add Adobe or Google fonts")
        }
    }

    // MARK: - Actions

    func addToSet(_ family: FontFamily, setID: UUID) {
        sets.add(family.name, to: setID)
        if let name = sets.set(setID)?.name {
            alertInfo = InfoAlert(
                title: "Added to \(name)",
                message: "\(family.name) is now in the font set \"\(name)\"."
            )
        }
    }

    func addFonts() {
        let panel = NSOpenPanel()
        panel.title = "Add Font Files"
        panel.message = "Choose font files you own or have a license to install."
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        let types = ["otf", "ttf", "ttc", "otc"].compactMap { UTType(filenameExtension: $0) }
        if !types.isEmpty { panel.allowedContentTypes = types }

        guard panel.runModal() == .OK else { return }
        do {
            let count = try library.addFontFiles(panel.urls)
            alertInfo = InfoAlert(
                title: "Fonts Added",
                message: count == 1 ? "Added 1 font file to My Fonts." : "Added \(count) font files to My Fonts."
            )
        } catch {
            alertInfo = InfoAlert(title: "Could Not Add Font", message: error.localizedDescription)
        }
    }

    func removeFont(_ id: String) {
        guard let family = library.families.first(where: { $0.id == id }) else { return }
        do {
            try library.removeUserFont(family)
            sets.removeFamily(family.name)
            let store = InactiveFontStore()
            if store.heldFamilyNames().contains(family.name) {
                store.discardToTrash(familyName: family.name)
                refreshInactiveFontNames()
            }
            if selectedFamilyID == id { selectedFamilyID = nil }
            alertInfo = InfoAlert(
                title: "Font Removed",
                message: "\(family.name) was moved to the Trash and removed from all font sets."
            )
        } catch {
            alertInfo = InfoAlert(title: "Could Not Remove Font", message: error.localizedDescription)
        }
    }

    func startNewSet(addingFamily: String? = nil) {
        setEditorName = ""
        setEditor = SetEditor(setID: nil, addingFamily: addingFamily)
    }

    func startRename(_ fontSet: FontSet) {
        setEditorName = fontSet.name
        setEditor = SetEditor(setID: fontSet.id, addingFamily: nil)
    }

    func commitSetEditor(_ editor: SetEditor) {
        let name = setEditorName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let id = editor.setID {
            sets.rename(id, to: name)
        } else {
            let created = sets.createSet(named: name)
            if let addingFamily = editor.addingFamily {
                sets.add(addingFamily, to: created.id)
            }
            sidebarItem = .set(created.id)
        }
    }

    func deleteSet(_ id: UUID) {
        sets.delete(id)
        if sidebarItem == .set(id) { sidebarItem = .all }
        let restored = FontSetActivator.restoreFontsNoLongerInAnySet(sets: sets, library: library)
        refreshInactiveFontNames()
        if !restored.isEmpty {
            alertInfo = InfoAlert(
                title: "Fonts Turned On Again",
                message: "\(restored.count == 1 ? "1 font was" : "\(restored.count) fonts were") turned on again because no font set uses \(restored.count == 1 ? "it" : "them") now: \(restored.joined(separator: ", "))."
            )
        }
    }

    // MARK: - Walkthrough

    func presentWalkthrough() {
        showWalkthrough = true
    }

    // MARK: - Folders

    /// Falls back to All Fonts when the sidebar item saved by the last session
    /// no longer exists (for example, its font set was deleted).
    func validateRestoredSidebarItem() {
        switch sidebarItem {
        case .none:
            sidebarItem = .dashboard
        case .set(let id)? where sets.set(id) == nil:
            sidebarItem = .all
        case .folder(let id)? where folders.folder(id) == nil:
            sidebarItem = .all
        case .website(let id)? where websites.website(id) == nil:
            sidebarItem = .all
        default:
            break
        }
    }

    func ensureSelectionMatchesCollection() {
        if sidebarItem == .dashboard || currentWebsite != nil {
            return
        }
        if case .folder(let id)? = sidebarItem {
            if case .folder(let currentID, let family)? = preview.selection,
               currentID == id,
               folders.fonts(for: id).contains(where: { $0.family == family }) {
                return
            }
            // Keep a restored folder selection until the first scan finishes.
            if case .folder(let currentID, _)? = preview.selection,
               currentID == id,
               case .scanning? = folders.state(for: id) {
                return
            }
            if let first = folders.fonts(for: id).first {
                preview.selection = .folder(id, first.family)
            } else {
                preview.selection = nil
            }
        } else {
            if case .folder = preview.selection {
                preview.selection = filteredFamilies.first.map { .library($0.id) }
            } else if let selectedFamilyID, !filteredFamilies.contains(where: { $0.id == selectedFamilyID }) {
                preview.selection = filteredFamilies.first.map { .library($0.id) }
            } else if preview.selection == nil, let first = filteredFamilies.first {
                preview.selection = .library(first.id)
            }
        }
    }

    func addFolder() {
        let panel = NSOpenPanel()
        panel.title = "Add Font Folder"
        panel.message = "Choose a folder with fonts you own. Pick a folder on this Mac, an external drive, or a server in the Network section."
        panel.prompt = "Scan Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        guard panel.runModal() == .OK else { return }

        var duplicates: [String] = []
        for url in panel.urls {
            if let folder = folders.addFolder(url: url) {
                sidebarItem = .folder(folder.id)
            } else {
                duplicates.append(url.lastPathComponent)
            }
        }
        if !duplicates.isEmpty {
            let names = duplicates.joined(separator: ", ")
            alertInfo = InfoAlert(
                title: "Folder Already Added",
                message: duplicates.count == 1
                    ? "\(names) is already in your folder list."
                    : "These folders are already in your folder list: \(names)."
            )
        }
    }

    func removeFolder(_ folder: FontFolder) {
        if case .folder(let id, _)? = preview.selection, id == folder.id {
            preview.selection = nil
        }
        folders.removeFolder(folder.id)
        if sidebarItem == .folder(folder.id) {
            sidebarItem = .all
            preview.selection = filteredFamilies.first.map { .library($0.id) }
        }
    }

    func installFolderFont(_ font: FolderFont) {
        do {
            let count = try library.addFontFiles(font.fileURLs)
            alertInfo = InfoAlert(
                title: "Font Installed",
                message: count == 1
                    ? "\(font.family) is now in My Fonts."
                    : "\(font.family) is now in My Fonts (\(count) files)."
            )
        } catch {
            alertInfo = InfoAlert(title: "Could Not Install Font", message: error.localizedDescription)
        }
    }

    func startServerConnect() {
        serverAddress = ""
        serverMessage = nil
        serverWaiting = false
        showServerSheet = true
    }

    func cancelServerConnect() {
        serverTask?.cancel()
        serverTask = nil
        serverWaiting = false
        serverMessage = nil
        showServerSheet = false
    }

    func connectToServer() {
        guard let parsed = ServerAddress.parse(serverAddress) else {
            serverMessage = "That address is not valid. Use a form like smb://server-name/share-name."
            return
        }
        // Use a saved login for this server when there is exactly one.
        if let saved = servers.matchingLogin(for: serverAddress) {
            showServerSheet = false
            serverAddress = ""
            serverMessage = nil
            connectSavedServer(saved)
            return
        }
        let fm = FileManager.default
        if let mounted = MountedServerCheck.existingFolder(for: parsed) {
            finishServerConnect(folder: mounted)
            return
        }

        let existingVolumes = Set((try? fm.contentsOfDirectory(atPath: "/Volumes")) ?? [])
        serverWaiting = true
        serverMessage = "Waiting for \(parsed.displayName). Sign in to the server in the window that opened in Finder."
        NSWorkspace.shared.open(parsed.url)

        serverTask?.cancel()
        serverTask = Task { @MainActor in
            let started = Date()
            let deadline = started.addingTimeInterval(120)
            while !Task.isCancelled && Date() < deadline {
                if fm.fileExists(atPath: parsed.folder.path) {
                    finishServerConnect(folder: parsed.folder)
                    return
                }
                let waited = Date().timeIntervalSince(started)
                if let mounted = parsed.mountedFolder(existingVolumes: existingVolumes, includeSimilarNames: waited > 6) {
                    finishServerConnect(folder: mounted)
                    return
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            guard !Task.isCancelled else { return }
            serverWaiting = false
            serverMessage = "The server folder did not appear. Check the address and the sign-in, then try again. You can also click Cancel and use Add Folder… to pick the mounted folder."
        }
    }

    func finishServerConnect(folder: URL) {
        serverTask?.cancel()
        serverTask = nil
        serverWaiting = false
        serverMessage = nil
        showServerSheet = false
        serverAddress = ""

        if let added = folders.addFolder(url: folder) {
            sidebarItem = .folder(added.id)
        } else if let existing = folders.folders.first(where: {
            URL(fileURLWithPath: $0.path).standardizedFileURL.path == folder.standardizedFileURL.path
        }) {
            // The folder was added before; scan it again and show it.
            folders.rescan(existing.id)
            sidebarItem = .folder(existing.id)
        } else {
            alertInfo = InfoAlert(
                title: "Could Not Add Folder",
                message: "\(folder.path) is not a folder that FontDesk can open."
            )
        }
    }

    func revealGoogleFont(_ familyID: String) {
        showGoogleFonts = false
        sidebarItem = .user
        preview.selection = .library(familyID)
    }

    /// Opens a font that Find Font from Image found on this Mac.
    func revealIdentifiedFamily(_ familyID: String) {
        guard let family = library.families.first(where: { $0.id == familyID }) else { return }
        switch family.source {
        case .user:
            sidebarItem = .user
        case .adobe:
            sidebarItem = .adobe
        case .system, .library:
            sidebarItem = .system
        }
        preview.selection = .library(familyID)
    }

    // MARK: - File location and packaging

    // MARK: - Active and inactive font sets

    func toggleSetActivation(_ fontSet: FontSet) {
        let outcome = fontSet.isActive
            ? FontSetActivator.deactivate(fontSet, sets: sets, library: library)
            : FontSetActivator.activate(fontSet, sets: sets, library: library)
        refreshInactiveFontNames()
        if sidebarItem == .set(fontSet.id) {
            ensureSelectionMatchesCollection()
        }
        alertInfo = InfoAlert(
            title: outcome.isActive ? "Font Set Active" : "Font Set Inactive",
            message: outcome.summaryMessage
        )
    }

    func removeFromSet(_ familyName: String, setID: UUID) {
        sets.remove(familyName, from: setID)
        _ = FontSetActivator.fontRemovedFromSet(named: familyName, sets: sets, library: library)
        refreshInactiveFontNames()
    }

    func refreshInactiveFontNames() {
        inactiveFontNames = InactiveFontStore().heldFamilyNames()
    }

    var emptyListTitle: String {
        if !searchText.isEmpty { return "No Results" }
        return (sidebarItem ?? .all) == .activeFonts ? "No Active Fonts" : "No Fonts"
    }

    /// Fonts in the current set that are turned off and kept by FontDesk.
    var inactiveNamesInCurrentSet: [String] {
        guard let currentSet else { return [] }
        let available = Set(library.families.map(\.name))
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return currentSet.families.filter { name in
            !available.contains(name)
                && inactiveFontNames.contains(name)
                && (query.isEmpty || name.localizedCaseInsensitiveContains(query))
        }
    }

    func setCountText(_ fontSet: FontSet) -> String {
        let count = fontSet.families.count
        return count == 1 ? "1 font in this set" : "\(count) fonts in this set"
    }

    func revealInFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func copyPaths(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let text = urls.map(\.path).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func packageFontSet(_ fontSet: FontSet) {
        let inactiveFiles = InactiveFontStore().fileURLsByFamily()
        let copyableNames = fontSet.families.filter { name in
            if let family = library.families.first(where: { $0.name == name }) {
                return !FontSetPackager.copyableFileURLs(for: family).isEmpty
            }
            return !(inactiveFiles[name] ?? []).isEmpty
        }
        let skippedNames = fontSet.families.filter { !copyableNames.contains($0) }

        // Tell the user first what will be copied and what will not.
        if copyableNames.isEmpty {
            let notice = NSAlert()
            notice.messageText = "No Font Files Can Be Copied"
            notice.informativeText = fontSet.families.isEmpty
                ? "This font set has no fonts yet. FontDesk can still save the Font List.txt file to a folder."
                : "Fonts from Adobe Creative Cloud, macOS and other apps are not copied. FontDesk can still save Font List.txt, a report that lists packaged fonts and fonts that need Creative Cloud activation with a valid paid Adobe account."
            notice.addButton(withTitle: "Save List Only…")
            notice.addButton(withTitle: "Cancel")
            guard notice.runModal() == .alertFirstButtonReturn else { return }
        } else if !skippedNames.isEmpty {
            let notice = NSAlert()
            notice.messageText = "Some Fonts Will Not Be Copied"
            let copyText = copyableNames.count == 1 ? "1 font" : "\(copyableNames.count) fonts"
            let skipText = skippedNames.count == 1 ? "1 font" : "\(skippedNames.count) fonts"
            notice.informativeText = "FontDesk will copy the files for \(copyText) from My Fonts and FontDesk's Inactive Fonts folder. \(skipText) will be listed in Font List.txt but not copied: \(skippedNames.joined(separator: ", ")). Fonts from Adobe Creative Cloud, macOS and other apps are not copied. Adobe Fonts need activation in Creative Cloud with a valid paid Adobe account."
            notice.addButton(withTitle: "Choose Folder…")
            notice.addButton(withTitle: "Cancel")
            guard notice.runModal() == .alertFirstButtonReturn else { return }
        }

        let panel = NSOpenPanel()
        panel.title = "Package Font Set"
        panel.message = "Choose where to save the folder for “\(fontSet.name)”. FontDesk makes a new folder there with the font files it can copy and a Font List.txt report that lists packaged fonts and fonts that need Creative Cloud activation."
        panel.prompt = "Save Here"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        Task { @MainActor in
            do {
                let result = try await FontSetPackager.package(
                    setName: fontSet.name,
                    familyNames: fontSet.families,
                    library: library,
                    googleName: { familyID in google.googleName(forLibraryFamily: familyID, in: library) },
                    into: destination
                )
                alertInfo = InfoAlert(
                    title: "Font Set Packaged",
                    message: result.summaryMessage,
                    revealURL: result.folderURL
                )
            } catch {
                alertInfo = InfoAlert(title: "Could Not Package Font Set", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Font conversion

    func startConvert(family: FontFamily) {
        let files = FontSetPackager.copyableFileURLs(for: family)
        guard !files.isEmpty else {
            alertInfo = InfoAlert(title: "No Font Files to Convert", message: "FontDesk did not find this font's files in My Fonts.")
            return
        }
        convertRequest = FontConversionRequest(familyName: family.name, files: files, origin: "From My Fonts")
    }

    func startConvert(folderFont: FolderFont) {
        guard !folderFont.isAdobeManaged else { return }
        let files = folderFont.fileURLs
        guard !files.isEmpty else { return }
        convertRequest = FontConversionRequest(familyName: folderFont.family, files: files, origin: "From a folder")
    }

    func startConvertInactiveFont(named name: String) {
        let files = InactiveFontStore().fileURLsByFamily()[name] ?? []
        guard !files.isEmpty else {
            alertInfo = InfoAlert(title: "No Font Files to Convert", message: "FontDesk did not find the saved files for \(name).")
            return
        }
        convertRequest = FontConversionRequest(familyName: name, files: files, origin: "From FontDesk's Inactive Fonts folder")
    }

    /// Converts every font in a set to one format. All converted files go
    /// into one new folder. Fonts in My Fonts and in the Inactive Fonts folder
    /// are converted; other fonts in the set are skipped with a reason.
    func startConvert(fontSet: FontSet) {
        let plan = FontSetConversionPlanner.plan(
            familyNames: fontSet.families,
            families: library.families,
            inactiveFiles: InactiveFontStore().fileURLsByFamily()
        )
        guard !plan.files.isEmpty else {
            alertInfo = InfoAlert(title: "No Fonts Can Be Converted", message: plan.noFilesMessage)
            return
        }
        convertRequest = FontConversionRequest(
            familyName: fontSet.name,
            files: plan.files,
            origin: "From font set “\(fontSet.name)”",
            sourceDescription: plan.sourceSummary,
            skippedNote: plan.skippedNote,
            isFontSet: true,
            preferredBaseNames: plan.preferredBaseNames
        )
    }

    func chooseFontFilesToConvert() {
        let panel = NSOpenPanel()
        panel.title = "Convert Font File"
        panel.message = "Choose one or more font files you own. FontDesk saves a copy in the format you choose. The original files stay as they are."
        panel.prompt = "Convert…"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        let types = ["ttf", "otf", "ttc", "otc", "woff", "woff2", "pfb", "pfa"].compactMap { UTType(filenameExtension: $0) }
        if !types.isEmpty { panel.allowedContentTypes = types }
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls
        let familyName = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "Converted Fonts"
        convertRequest = FontConversionRequest(familyName: familyName, files: urls, origin: "From a font file")
    }

    // MARK: - Saved servers

    func removeServerLogin(_ id: UUID) {
        servers.remove(id)
    }

    func connectSavedServer(_ server: SavedServer) {
        guard connectingServerID == nil else { return }
        guard let parsed = ServerAddress.parse(server.address) else {
            alertInfo = InfoAlert(title: "Could Not Connect", message: SavedServerError.badAddress.localizedDescription)
            return
        }
        let fm = FileManager.default
        if let mounted = MountedServerCheck.existingFolder(for: parsed) {
            finishServerConnect(folder: mounted)
            return
        }
        let password: String
        do {
            password = try servers.passwordForConnect(server.id)
        } catch {
            alertInfo = InfoAlert(title: "Could Not Connect", message: error.localizedDescription)
            return
        }
        connectingServerID = server.id
        Task { @MainActor in
            let result = await ServerMounter.mount(address: server.address, username: server.username, password: password)
            connectingServerID = nil
            switch result {
            case .success(let mountPoint):
                var folder = mountPoint
                for part in parsed.subpath {
                    folder.appendPathComponent(part, isDirectory: true)
                }
                if fm.fileExists(atPath: folder.path) {
                    finishServerConnect(folder: folder)
                } else {
                    alertInfo = InfoAlert(
                        title: "Folder Not Found on Server",
                        message: "\(server.displayName) connected, but the folder \(folder.path) was not found. Check the server address, for example smb://server-name/share-name."
                    )
                }
            case .failure(let error):
                alertInfo = InfoAlert(title: "Could Not Connect", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Font websites

    func openWebsite(_ website: FontWebsite) {
        if let url = website.openURL {
            NSWorkspace.shared.open(url)
        }
    }

    func searchWebsite(_ website: FontWebsite) {
        if let url = website.searchURL(for: websiteQuery) {
            NSWorkspace.shared.open(url)
        }
    }

    func searchWebsiteFor(_ website: FontWebsite, query: String) {
        if let url = website.searchURL(for: query) {
            NSWorkspace.shared.open(url)
        }
    }

    func startAddWebsite() {
        websiteError = nil
        websiteName = ""
        websiteAddress = ""
        websiteSearchAddress = ""
        websiteEditor = WebsiteEditor(websiteID: nil)
    }

    func startEditWebsite(_ website: FontWebsite) {
        websiteError = nil
        websiteName = website.name
        websiteAddress = website.address
        websiteSearchAddress = website.searchTemplate ?? ""
        websiteEditor = WebsiteEditor(websiteID: website.id)
    }

    func commitWebsiteEditor(_ editor: WebsiteEditor) {
        do {
            let saved: FontWebsite
            if let id = editor.websiteID {
                saved = try websites.update(id: id, name: websiteName, address: websiteAddress, searchAddress: websiteSearchAddress)
            } else {
                saved = try websites.add(name: websiteName, address: websiteAddress, searchAddress: websiteSearchAddress)
            }
            websiteError = nil
            websiteEditor = nil
            sidebarItem = .website(saved.id)
        } catch {
            websiteError = error.localizedDescription
        }
    }

    func removeWebsite(_ id: UUID) {
        websites.remove(id)
        if sidebarItem == .website(id) {
            sidebarItem = .dashboard
        }
    }

    func openURL(_ string: String) {
        if let url = URL(string: string) {
            NSWorkspace.shared.open(url)
        }
    }

    func presentAdobeFonts(at url: URL) {
        adobeFontsURL = url
        showAdobeFonts = true
    }

    func openAdobeFonts(for familyName: String) {
        presentAdobeFonts(at: AdobeFontsService.searchURL(for: familyName) ?? AdobeFontsService.homeURL)
    }

    func openCreativeCloud() {
        if let url = AdobeFontsService.creativeCloudAppURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        openURL("https://creativecloud.adobe.com")
    }
}
