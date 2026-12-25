import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension ContentView {
    // MARK: - Toolbar

    @ToolbarContentBuilder
    var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                addFonts()
            } label: {
                Label("Add Fonts", systemImage: "plus")
            }
            .help("Add font files to My Fonts (⌘O)")
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                chooseFontFilesToConvert()
            } label: {
                Label("Convert Fonts", systemImage: "arrow.triangle.2.circlepath")
            }
            .help("Convert font files to another format")
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                startNewSet()
            } label: {
                Label("New Set", systemImage: "folder.badge.plus")
            }
            .help("Create a font set for a design project")
        }
    }

    // MARK: - Actions

    func addToSet(_ family: FontFamily, setID: UUID) {
        guard !sets.contains(setID, family: family.name) else { return }
        sets.addFamily(family.name, to: setID)
    }

    func addFonts() {
        let panel = NSOpenPanel()
        panel.title = "Add Fonts"
        panel.message = "Choose font files to add to My Fonts."
        panel.prompt = "Add"
        panel.allowedContentTypes = FontFileTypes.contentTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        do {
            let added = try library.importFonts(from: panel.urls)
            preview.selection = added.first.map { .library($0) }
        } catch {
            alertInfo = InfoAlert(title: "Could Not Add Fonts", message: error.localizedDescription)
        }
    }

    func removeFont(_ id: String) {
        do {
            try library.removeUserFont(id: id)
            sets.removeFamilyFromAll(removingFamily: id)
            if selectedFamilyID == id { selectedFamilyID = nil }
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
        if let setID = editor.setID {
            sets.rename(setID, to: name)
        } else {
            let id = sets.create(named: name)
            if let family = editor.addingFamily {
                sets.addFamily(family, to: id)
            }
            sidebarItem = .set(id)
        }
    }

    func deleteSet(_ id: UUID) {
        if case .set(id)? = sidebarItem { sidebarItem = .all }
        sets.delete(id)
    }

    func ensureSelectionMatchesCollection() {
        switch sidebarItem ?? .all {
        case .folder(let id):
            if case .folder(let selectedFolder, _)? = preview.selection, selectedFolder == id { return }
            let first = folders.fonts(for: id).first?.family
            preview.selection = first.map { .folder(id, $0) }
            preview.faceID = nil
            return
        case .dashboard, .website:
            preview.selection = nil
            preview.faceID = nil
            return
        default:
            break
        }
        guard let id = selectedFamilyID else {
            preview.selection = filteredFamilies.first.map { .library($0.id) }
            preview.faceID = nil
            return
        }
        if filteredFamilies.contains(where: { $0.id == id }) {
            preview.selection = .library(id)
        } else {
            preview.selection = filteredFamilies.first.map { .library($0.id) }
            preview.faceID = nil
        }
    }

    // MARK: - Folders

    func addFolder() {
        let panel = NSOpenPanel()
        panel.title = "Add Font Folder"
        panel.message = "Choose a folder with font files. It can be on this Mac, on an external drive, or on a mounted server."
        panel.prompt = "Add Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let existing = folders.folders.first(where: { $0.path == url.path }) {
            sidebarItem = .folder(existing.id)
        } else {
            let id = folders.addFolder(at: url)
            sidebarItem = .folder(id)
        }
    }

    func removeFolder(_ folder: FontFolder) {
        folders.remove(folder.id)
        if case .folder(let id)? = preview.selection, id == folder.id {
            preview.selection = nil
        }
        if case .folder(let id)? = sidebarItem, id == folder.id {
            sidebarItem = .all
        }
    }

    func installFolderFont(_ font: FolderFont) {
        guard !font.isAdobeManaged else { return }
        do {
            let added = try library.importFonts(from: font.fileURLs)
            if let first = added.first {
                sidebarItem = .user
                preview.selection = .library(first)
            }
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
        showServerSheet = false
    }

    func connectToServer() {
        let address = serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { return }
        serverWaiting = true
        serverMessage = "Connecting…"
        serverTask = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, ServerMountError> in
                if let saved = self.servers.login(matchingAddress: address),
                   let password = ServerKeychain.password(for: saved.id) {
                    do {
                        let folder = try ServerCredentials.mountWithSavedLogin(server: saved, password: password)
                        return .success(folder)
                    } catch {
                        return .failure(.mountFailed(error.localizedDescription))
                    }
                }
                do {
                    let folder = try ServerCredentials.mountWithSystemUI(address: address)
                    return .success(folder)
                } catch let error as ServerMountError {
                    return .failure(error)
                } catch {
                    return .failure(.mountFailed(error.localizedDescription))
                }
            }.value
            if Task.isCancelled { return }
            switch result {
            case .success(let folder):
                finishServerConnect(folder: folder)
            case .failure(let error):
                serverWaiting = false
                serverMessage = error.message
            }
        }
    }

    func finishServerConnect(folder: URL) {
        serverTask = nil
        serverWaiting = false
        showServerSheet = false
        if let existing = folders.folders.first(where: { $0.path == folder.path }) {
            folders.rescan(existing.id)
            sidebarItem = .folder(existing.id)
        } else {
            let id = folders.addFolder(at: folder)
            sidebarItem = .folder(id)
        }
    }

    func revealGoogleFont(_ familyID: String) {
        sidebarItem = .google
        ensureSelectionMatchesCollection()
        preview.selection = .library(familyID)
    }

    // MARK: - Active and inactive font sets

    func toggleSetActivation(_ fontSet: FontSet) {
        do {
            if fontSet.isActive {
                try sets.deactivate(fontSet.id, library: library)
                inactiveFontNames = InactiveFontStore().heldFamilyNames()
                return
            }
            guard let result = try sets.activate(fontSet.id, library: library) else { return }
            inactiveFontNames = InactiveFontStore().heldFamilyNames()
            if !result.missing.isEmpty {
                let names = result.missing.map(\.name).joined(separator: "\n")
                alertInfo = InfoAlert(
                    title: "Some Fonts Are Not Available",
                    message: "This set is active, but these fonts are not in My Fonts:\n\n\(names)\n\nInstall them or remove them from the set."
                )
            }
            if !result.keptForMissing.isEmpty {
                let names = result.keptForMissing.joined(separator: "\n")
                alertInfo = InfoAlert(
                    title: "Some Fonts Were Kept",
                    message: "The set is inactive, but these fonts could not be moved out of ~/Library/Fonts, so they stay on:\n\n\(names)"
                )
            }
        } catch {
            alertInfo = InfoAlert(title: "Could Not Change Font Set", message: error.localizedDescription)
        }
    }

    func removeFromSet(_ familyName: String, setID: UUID) {
        sets.removeFamily(familyName, from: setID)
        if sets.set(setID)?.families.isEmpty ?? false {
            // The set still exists, now empty. Nothing else to do.
        }
    }

    func refreshInactiveFontNames() {
        inactiveFontNames = InactiveFontStore().heldFamilyNames()
    }

    var emptyListTitle: String {
        if !searchText.isEmpty { return "No Results" }
        if case .adobe = sidebarItem ?? .all { return "No Adobe Fonts" }
        if case .google = sidebarItem ?? .all { return "No Google Fonts" }
        if case .activeFonts = sidebarItem ?? .all { return "No Active Fonts" }
        if case .set = sidebarItem ?? .all { return "This Font Set Is Empty" }
        return "No Fonts"
    }

    var inactiveNamesInCurrentSet: [String] {
        guard let currentSet, !currentSet.isActive, searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let installed = Set(library.families.map(\.name))
        let known = installed.union(InactiveFont(names: inactiveFontNames).names)
        return currentSet.families.filter { !installed.contains($0) && known.contains($0) }.sorted()
    }

    func setCountText(_ fontSet: FontSet) -> String {
        let count = fontSet.families.count
        return count == 1 ? "1 font" : "\(count) fonts"
    }

    func revealInFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func copyPaths(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
    }

    // MARK: - File location and packaging

    func packageFontSet(_ fontSet: FontSet) {
        let panel = NSOpenPanel()
        panel.title = "Package Font Set"
        panel.message = "Choose a folder for the packaged copy of \"\(fontSet.name)\". FontDesk copies each font file into a new folder there, with a license report. Your installed fonts are not changed."
        panel.prompt = "Package Here"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            let package = try FontSetPackager.package(set: fontSet, library: library, into: destination)
            let count = package.copiedFonts == 1 ? "1 font" : "\(package.copiedFonts) fonts"
            var message = "\(count) copied to:\n\(package.folder.path)\n\nRead License Report.txt before you share or use these fonts."
            if !package.skippedFonts.isEmpty {
                message += "\n\nNot copied:\n" + package.skippedFonts.joined(separator: "\n")
            }
            alertInfo = InfoAlert(title: "Font Set Packaged", message: message, revealURL: package.folder)
        } catch {
            alertInfo = InfoAlert(title: "Could Not Package Font Set", message: error.localizedDescription)
        }
    }

    // MARK: - Font conversion

    func startConvert(family: FontFamily) {
        guard family.source == .user else { return }
        let files = Array(Set(family.urls)).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !files.isEmpty else { return }
        convertRequest = FontConversionRequest(title: family.name, files: files)
    }

    func startConvert(folderFont: FolderFont) {
        guard !folderFont.isAdobeManaged else { return }
        let files = Array(Set(folderFont.fileURLs)).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !files.isEmpty else { return }
        convertRequest = FontConversionRequest(title: folderFont.family, files: files)
    }

    func startConvertInactiveFont(named name: String) {
        let urls = InactiveFont(names: inactiveFontNames).heldURLs(for: name)
        guard !urls.isEmpty else {
            alertInfo = InfoAlert(
                title: "Font Files Not Found",
                message: "FontDesk could not find the inactive files for \"\(name)\" in its Application Support folder."
            )
            return
        }
        convertRequest = FontConversionRequest(title: name, files: urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending })
    }

    func startConvert(fontSet: FontSet) {
        var urls: [URL] = []
        for familyName in fontSet.families {
            if let family = library.families.first(where: { $0.name == familyName && $0.source == .user }) {
                urls.append(contentsOf: family.urls)
            }
        }
        if !fontSet.isActive {
            urls.append(contentsOf: InactiveFontStore().heldURLs(in: fontSet))
        }
        let unique = Array(Set(urls)).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !unique.isEmpty else {
            alertInfo = InfoAlert(
                title: "No Fonts to Convert",
                message: "FontDesk found no font files for the fonts in \"\(fontSet.name)\". Install the fonts into My Fonts first."
            )
            return
        }
        convertRequest = FontConversionRequest(title: fontSet.name, files: unique)
    }

    func chooseFontFilesToConvert() {
        let panel = NSOpenPanel()
        panel.title = "Convert Fonts"
        panel.message = "Choose font files to convert. FontDesk saves a copy in the format you choose. The original files are not changed."
        panel.prompt = "Convert"
        panel.allowedContentTypes = FontFileTypes.contentTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let files = panel.urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        convertRequest = FontConversionRequest(title: files.count == 1 ? files[0].lastPathComponent : "\(files.count) Font Files", files: files)
    }

    // MARK: - Saved servers

    func removeServerLogin(_ id: UUID) {
        serverLoginForm.clearPassword()
        servers.remove(id)
    }

    func connectSavedServer(_ server: SavedServer) {
        guard connectingServerID == nil else { return }
        connectingServerID = server.id
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, ServerMountError> in
                guard let password = ServerKeychain.password(for: server.id) else {
                    return .failure(.mountFailed("FontDesk could not find the saved password in your Keychain."))
                }
                do {
                    let folder = try ServerCredentials.mountWithSavedLogin(server: server, password: password)
                    return .success(folder)
                } catch {
                    return .failure(.mountFailed(error.localizedDescription))
                }
            }.value
            connectingServerID = nil
            switch result {
            case .success(let folder):
                if let existing = folders.folders.first(where: { $0.path == folder.path }) {
                    folders.rescan(existing.id)
                    sidebarItem = .folder(existing.id)
                } else {
                    let id = folders.addFolder(at: folder)
                    sidebarItem = .folder(id)
                }
            case .failure(let error):
                alertInfo = InfoAlert(title: "Could Not Connect to Server", message: error.message)
            }
        }
    }

    // MARK: - Font websites

    func openWebsite(_ website: FontWebsite) {
        guard let url = website.url else {
            alertInfo = InfoAlert(title: "Invalid Website Address", message: "The website address is not valid: \(website.address)")
            return
        }
        NSWorkspace.shared.open(url)
    }

    func searchWebsite(_ website: FontWebsite) {
        searchWebsiteFor(website, query: websiteQuery)
    }

    func searchWebsiteFor(_ website: FontWebsite, query: String) {
        guard let url = website.searchURL(query: query) else { return }
        NSWorkspace.shared.open(url)
    }

    func startAddWebsite() {
        websiteName = ""
        websiteAddress = ""
        websiteSearchAddress = ""
        websiteError = nil
        websiteEditor = WebsiteEditor(websiteID: nil)
    }

    func startEditWebsite(_ website: FontWebsite) {
        websiteName = website.name
        websiteAddress = website.address
        websiteSearchAddress = website.searchAddress
        websiteError = nil
        websiteEditor = WebsiteEditor(websiteID: website.id)
    }

    func commitWebsiteEditor(_ editor: WebsiteEditor) {
        let name = websiteName.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = websiteAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let search = websiteSearchAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = editor.websiteID {
            switch websites.update(id, name: name, address: address, searchAddress: search) {
            case .success:
                websiteError = nil
                websiteEditor = nil
            case .failure(let error):
                websiteError = error.message
            }
        } else {
            switch websites.add(name: name, address: address, searchAddress: search) {
            case .success(let site):
                websiteError = nil
                websiteEditor = nil
                sidebarItem = .website(site.id)
            case .failure(let error):
                websiteError = error.message
            }
        }
    }

    func removeWebsite(_ id: UUID) {
        websites.remove(id)
        if case .website(let current)? = sidebarItem, current == id {
            sidebarItem = .all
        }
    }

    func openURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }

    func openAdobeFonts(for familyName: String) {
        var components = URLComponents(string: "https://fonts.adobe.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: familyName)]
        guard let url = components?.url else {
            openURL("https://fonts.adobe.com")
            return
        }
        NSWorkspace.shared.open(url)
    }

    func openCreativeCloud() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.adobe.creativecloud") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
            return
        }
        openURL("https://creativecloud.adobe.com")
    }
}
