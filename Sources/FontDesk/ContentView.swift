import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: Hashable {
    case dashboard
    case all
    case activeFonts
    case adobe
    case google
    case user
    case system
    case set(UUID)
    case folder(UUID)
    case website(UUID)
}

/// Saves and loads the selected sidebar item, so FontDesk opens on the same
/// page after the user quits and starts the app again.
enum SidebarSelection {
    private static let defaultsKey = "ui.sidebarItem"

    static func load() -> SidebarItem? {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey) else { return .dashboard }
        return item(from: raw) ?? .dashboard
    }

    static func save(_ item: SidebarItem?) {
        UserDefaults.standard.set(rawValue(for: item), forKey: defaultsKey)
    }

    private static func rawValue(for item: SidebarItem?) -> String {
        switch item ?? .dashboard {
        case .dashboard: return "dashboard"
        case .all: return "all"
        case .activeFonts: return "activeFonts"
        case .adobe: return "adobe"
        case .google: return "google"
        case .user: return "user"
        case .system: return "system"
        case .set(let id): return "set:\(id.uuidString)"
        case .folder(let id): return "folder:\(id.uuidString)"
        case .website(let id): return "website:\(id.uuidString)"
        }
    }

    private static func item(from raw: String) -> SidebarItem? {
        switch raw {
        case "dashboard": return .dashboard
        case "all": return .all
        case "activeFonts": return .activeFonts
        case "adobe": return .adobe
        case "google": return .google
        case "user": return .user
        case "system": return .system
        default: break
        }
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
        switch parts[0] {
        case "set": return .set(id)
        case "folder": return .folder(id)
        case "website": return .website(id)
        default: return nil
        }
    }
}

struct InfoAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var revealURL: URL? = nil
}

struct SetEditor: Identifiable {
    let id = UUID()
    let setID: UUID?
    let addingFamily: String?
}

enum ConfirmAction: Identifiable {
    case deleteSet(UUID, String)
    case removeFont(String)
    case removeWebsite(UUID, String)
    case removeServer(UUID, String)

    var id: String {
        switch self {
        case .deleteSet(let id, _): return "delete-\(id.uuidString)"
        case .removeFont(let id): return "remove-\(id)"
        case .removeWebsite(let id, _): return "remove-website-\(id.uuidString)"
        case .removeServer(let id, _): return "remove-server-\(id.uuidString)"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var library: FontLibrary
    @EnvironmentObject var sets: FontSetStore
    @EnvironmentObject var folders: FontFolderStore
    @EnvironmentObject var google: GoogleFontsStore
    @EnvironmentObject var websites: WebsiteStore
    @EnvironmentObject var servers: SavedServerStore
    @EnvironmentObject var preview: PreviewModel
    @EnvironmentObject var updater: UpdateChecker
    @Environment(\.openWindow) var openWindow

    @State var sidebarItem: SidebarItem? = SidebarSelection.load()
    @AppStorage("ui.mainSearchText") var searchText = ""
    @AppStorage("showWalkthroughAtStartup") var showWalkthroughAtStartup = true
    @State var showWalkthrough = false
    @State var showGoogleFonts = false
    @State var googleFontsInitialSearch = ""
    @State var showAdobeFonts = false
    @State var showFindFont = false
    @State var adobeFontsURL: URL = AdobeFontsService.homeURL

    @State var setEditor: SetEditor?
    @State var setEditorName = ""
    @State var confirm: ConfirmAction?
    @State var alertInfo: InfoAlert?

    @State var websiteEditor: WebsiteEditor?
    @State var websiteName = ""
    @State var websiteAddress = ""
    @State var websiteSearchAddress = ""
    @State var websiteError: String?
    @State var websiteQuery = ""

    @StateObject var serverLoginForm = ServerLoginForm()
    @State var connectingServerID: UUID?
    @State var inactiveFontNames: Set<String> = []
    @State var convertRequest: FontConversionRequest?

    @State var showServerSheet = false
    @State var serverAddress = ""
    @State var serverWaiting = false
    @State var serverMessage: String?
    @State var serverTask: Task<Void, Never>?

    // MARK: - Derived state

    // Selection lives in the shared preview model so the separate preview
    // window always shows the same font and style. Only installed library
    // fonts use selectedFamilyID; folder fonts use their own reference.
    var selectedFamilyID: String? {
        get {
            if case .library(let family)? = preview.selection { return family }
            return nil
        }
        nonmutating set { preview.selection = newValue.map { .library($0) } }
    }

    var selectedFaceID: String? {
        get { preview.faceID }
        nonmutating set { preview.faceID = newValue }
    }

    var familySelection: Binding<String?> {
        Binding(
            get: {
                if case .library(let family)? = preview.selection { return family }
                return nil
            },
            set: { preview.selection = $0.map { .library($0) } }
        )
    }

    var folderSelection: Binding<String?> {
        let folderID = currentFolder?.id
        return Binding(
            get: {
                if case .folder(let id, let family)? = preview.selection, id == folderID { return family }
                return nil
            },
            set: { newValue in
                guard let folderID else { return }
                preview.selection = newValue.map { .folder(folderID, $0) }
            }
        )
    }

    var filteredFamilies: [FontFamily] {
        let base: [FontFamily]
        switch sidebarItem ?? .all {
        case .all:
            base = library.families
        case .activeFonts:
            let activeNames = sets.activeFamilyNames
            base = library.families.filter { activeNames.contains($0.name) }
        case .adobe:
            base = library.families.filter { $0.source == .adobe }
        case .google:
            let googleIDs = google.installedFamilyIDs(in: library)
            base = library.families.filter { $0.source == .user && googleIDs.contains($0.id) }
        case .user:
            base = library.families.filter { $0.source == .user }
        case .system:
            base = library.families.filter { $0.source == .system || $0.source == .library }
        case .set(let id):
            let names = sets.set(id)?.families ?? []
            let byName = Dictionary(uniqueKeysWithValues: library.families.map { ($0.name, $0) })
            base = names.compactMap { byName[$0] }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .folder, .dashboard, .website:
            base = []
        }

        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return base }
        return base.filter { family in
            family.name.localizedCaseInsensitiveContains(query)
                || family.faces.contains {
                    $0.style.localizedCaseInsensitiveContains(query)
                        || $0.postScriptName.localizedCaseInsensitiveContains(query)
                }
        }
    }

    var currentFolder: FontFolder? {
        if case .folder(let id)? = sidebarItem { return folders.folder(id) }
        return nil
    }

    var currentWebsite: FontWebsite? {
        if case .website(let id)? = sidebarItem { return websites.website(id) }
        return nil
    }

    var filteredFolderFonts: [FolderFont] {
        guard let folder = currentFolder else { return [] }
        let base = folders.fonts(for: folder.id)
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return base }
        return base.filter { font in
            font.family.localizedCaseInsensitiveContains(query)
                || font.faces.contains {
                    $0.style.localizedCaseInsensitiveContains(query)
                        || $0.postScriptName.localizedCaseInsensitiveContains(query)
                }
        }
    }

    var selectedFamily: FontFamily? {
        guard let selectedFamilyID else { return nil }
        return library.families.first { $0.id == selectedFamilyID }
    }

    var currentSet: FontSet? {
        if case .set(let id)? = sidebarItem { return sets.set(id) }
        return nil
    }

    var collectionTitle: String {
        switch sidebarItem ?? .all {
        case .dashboard: return "Dashboard"
        case .all: return "All Fonts"
        case .activeFonts: return "Active Fonts"
        case .adobe: return "Adobe Fonts"
        case .google: return "Google Fonts"
        case .user: return "My Fonts"
        case .system: return "System Fonts"
        case .set(let id): return sets.set(id)?.name ?? "Font Set"
        case .folder(let id): return folders.folder(id)?.name ?? "Folder"
        case .website(let id): return websites.website(id)?.name ?? "Website"
        }
    }

    var confirmTitle: String {
        switch confirm {
        case .deleteSet(_, let name): return "Delete \"\(name)\"?"
        case .removeFont: return "Remove this font?"
        case .removeWebsite(_, let name): return "Remove \"\(name)\"?"
        case .removeServer(_, let name): return "Remove \"\(name)\"?"
        case .none: return ""
        }
    }

    var confirmMessage: String {
        switch confirm {
        case .deleteSet:
            return "The font set is deleted. Your fonts and font files are not changed."
        case .removeFont(let id):
            let name = library.families.first { $0.id == id }?.name ?? "This font"
            return "\(name) will be removed from My Fonts. Its files move to the Trash, and it is removed from all font sets. You can add it again with Add Font Files."
        case .removeWebsite:
            return "The website is removed from your font websites. Your fonts and the website itself are not changed."
        case .removeServer:
            return "The saved server and its password are removed from FontDesk and from your Keychain. The server itself is not changed."
        case .none:
            return ""
        }
    }

    // MARK: - Body

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 215, ideal: 240, max: 300)
        } content: {
            fontList
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 360)
                .navigationTitle(collectionTitle)
        } detail: {
            detailPane
        }
        .toolbar { toolbarContent }
        .task {
            if library.families.isEmpty { library.refresh() }
            inactiveFontNames = InactiveFontStore().heldFamilyNames()
            validateRestoredSidebarItem()
            ensureSelectionMatchesCollection()
            if preview.selection == nil {
                preview.selection = filteredFamilies.first.map { .library($0.id) }
            }
            if showWalkthroughAtStartup {
                showWalkthrough = true
            }
            await updater.checkOnLaunch()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showFontDeskWalkthrough)) { _ in
            presentWalkthrough()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            library.refresh()
            inactiveFontNames = InactiveFontStore().heldFamilyNames()
        }
        .onChange(of: sidebarItem) { oldValue, newValue in
            if oldValue != newValue {
                websiteQuery = ""
                SidebarSelection.save(newValue)
            }
            ensureSelectionMatchesCollection()
        }
        .onChange(of: preview.selection) { _, _ in
            preview.faceID = nil
        }
        .onChange(of: folders.scanGeneration) { _, _ in
            ensureSelectionMatchesCollection()
        }
        .onChange(of: library.families) { _, newValue in
            if let selectedFamilyID, !newValue.contains(where: { $0.id == selectedFamilyID }) {
                self.selectedFamilyID = nil
            }
            google.prune(with: library, keeping: InactiveFontStore().heldFamilyNames())
        }
        .sheet(isPresented: $showServerSheet) {
            ServerConnectSheet(
                address: $serverAddress,
                waiting: serverWaiting,
                message: serverMessage,
                onCancel: cancelServerConnect,
                onConnect: connectToServer
            )
        }
        .sheet(isPresented: $showGoogleFonts) {
            GoogleFontsBrowser(
                initialSearch: googleFontsInitialSearch,
                onClose: {
                    showGoogleFonts = false
                    googleFontsInitialSearch = ""
                },
                onReveal: { familyID in revealGoogleFont(familyID) },
                onShowSet: { setID in
                    showGoogleFonts = false
                    googleFontsInitialSearch = ""
                    sidebarItem = .set(setID)
                }
            )
        }
        .sheet(isPresented: $showAdobeFonts) {
            AdobeFontsBrowser(startURL: adobeFontsURL, onClose: { showAdobeFonts = false })
        }
        .sheet(isPresented: $showWalkthrough) {
            WalkthroughView()
        }
        .sheet(isPresented: $showFindFont) {
            FindFontFromImageSheet(
                onClose: { showFindFont = false },
                onSearchGoogle: { query in
                    showFindFont = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        googleFontsInitialSearch = query
                        showGoogleFonts = true
                    }
                },
                onSearchAdobe: { query in
                    showFindFont = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        presentAdobeFonts(at: AdobeFontsService.searchURL(for: query) ?? AdobeFontsService.homeURL)
                    }
                },
                onShowFamily: { familyID in
                    showFindFont = false
                    revealIdentifiedFamily(familyID)
                }
            )
        }
        .sheet(item: $convertRequest) { request in
            FontConvertSheet(request: request)
        }
        .sheet(item: $setEditor) { editor in
            SetEditorSheet(
                title: editor.setID == nil ? "New Font Set" : "Rename Font Set",
                confirmLabel: editor.setID == nil ? "Create" : "Rename",
                name: $setEditorName
            ) {
                commitSetEditor(editor)
            }
        }
        .sheet(item: $websiteEditor) { editor in
            WebsiteEditorSheet(
                isNew: editor.websiteID == nil,
                name: $websiteName,
                address: $websiteAddress,
                searchAddress: $websiteSearchAddress,
                errorMessage: websiteError,
                onSave: { commitWebsiteEditor(editor) }
            )
        }
        .sheet(item: $serverLoginForm.editor, onDismiss: { serverLoginForm.clearPassword() }) { editor in
            SavedServerEditorSheet(
                serverID: editor.serverID,
                label: $serverLoginForm.label,
                address: $serverLoginForm.address,
                username: $serverLoginForm.username,
                password: $serverLoginForm.password,
                hasSavedPassword: serverLoginForm.hadSavedPassword,
                errorMessage: serverLoginForm.errorMessage,
                onSave: { serverLoginForm.save(editor: editor, store: servers) }
            )
        }
        .alert(
            alertInfo?.title ?? "",
            isPresented: Binding(get: { alertInfo != nil }, set: { if !$0 { alertInfo = nil } }),
            presenting: alertInfo
        ) { info in
            if let url = info.revealURL {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
            Button("OK", role: .cancel) {}
        } message: { info in
            Text(info.message)
        }
        .confirmationDialog(
            confirmTitle,
            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible,
            presenting: confirm
        ) { action in
            switch action {
            case .deleteSet(let id, _):
                Button("Delete Font Set", role: .destructive) { deleteSet(id) }
            case .removeFont(let id):
                Button("Remove Font", role: .destructive) { removeFont(id) }
            case .removeWebsite(let id, _):
                Button("Remove Website", role: .destructive) { removeWebsite(id) }
            case .removeServer(let id, _):
                Button("Remove Server", role: .destructive) { removeServerLogin(id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(confirmMessage)
        }
    }

    // MARK: - Sidebar

    var sidebar: some View {
        List(selection: $sidebarItem) {
            Section {
                sidebarRow(.dashboard, label: "Dashboard", icon: "rectangle.grid.2x2")
            }

            Section("Library") {
                sidebarRow(.all, label: "All Fonts", icon: "square.grid.2x2", count: library.families.count)
                sidebarRow(.activeFonts, label: "Active Fonts", icon: "bolt.fill", count: activeFontsCount)
                sidebarRow(.adobe, label: "Adobe Fonts", icon: "cloud", count: library.adobeCount)
                sidebarRow(.google, label: "Google Fonts", icon: "globe", count: google.installedCount(in: library))
                sidebarRow(.user, label: "My Fonts", icon: "person", count: library.userCount)
                sidebarRow(.system, label: "System Fonts", icon: "apple.logo", count: library.systemCount)
            }

            Section {
                ForEach(sets.sets) { fontSet in
                    FontSetSidebarRow(
                        fontSet: fontSet,
                        onDropFonts: { addDroppedFonts($0, to: fontSet) },
                        onDropFiles: { addDroppedFontFiles($0, to: fontSet) }
                    )
                        .contextMenu {
                            Button(fontSet.isActive ? "Deactivate Set" : "Activate Set") {
                                toggleSetActivation(fontSet)
                            }
                            Divider()
                            Button("Convert Set…") { startConvert(fontSet: fontSet) }
                            Button("Package Font Set…") { packageFontSet(fontSet) }
                            Divider()
                            Button("Rename…") { startRename(fontSet) }
                            Button("Delete…", role: .destructive) {
                                confirm = .deleteSet(fontSet.id, fontSet.name)
                            }
                        }
                }
                Button {
                    startNewSet()
                } label: {
                    Label("New Font Set", systemImage: "plus")
                        .font(.callout)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Create a font set for a design project")
            } header: {
                HStack {
                    Text("Font Sets")
                    Spacer()
                    Button {
                        startNewSet()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("New font set")
                }
            }

            Section {
                ForEach(folders.folders) { folder in
                    folderSidebarRow(folder)
                        .tag(SidebarItem.folder(folder.id))
                        .contextMenu {
                            Button("Scan Again") { folders.rescan(folder.id) }
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder.path)])
                            }
                            Divider()
                            Button("Remove Folder", role: .destructive) { removeFolder(folder) }
                        }
                }
                Button {
                    addFolder()
                } label: {
                    Label("Add Folder…", systemImage: "folder.badge.plus")
                        .font(.callout)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Scan a folder on this Mac, an external drive or a mounted server")
            } header: {
                HStack {
                    Text("Folders")
                    Spacer()
                    Menu {
                        Button("Add Folder…") { addFolder() }
                        Button("Add Server…") { startServerConnect() }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Add a font folder or a server")
                }
            }

            Section {
                ForEach(websites.websites) { site in
                    WebsiteSidebarRow(site: site)
                        .tag(SidebarItem.website(site.id))
                        .contextMenu {
                            Button("Open Website") { openWebsite(site) }
                            if site.canSearch {
                                Button("Search on Website…") { sidebarItem = .website(site.id) }
                            }
                            Button("Edit Website…") { startEditWebsite(site) }
                            Divider()
                            Button("Remove Website", role: .destructive) {
                                confirm = .removeWebsite(site.id, site.name)
                            }
                        }
                }
                Button {
                    startAddWebsite()
                } label: {
                    Label("Add Website…", systemImage: "plus.circle")
                        .font(.callout)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Add a font website as a source")
            } header: {
                HStack {
                    Text("Font Websites")
                    Spacer()
                    Button {
                        startAddWebsite()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("Add a font website")
                }
            }

            SidebarServiceSection(
                title: "Adobe Creative Cloud",
                icon: "cloud.fill",
                status: adobeStatusText,
                actions: [
                    .init(title: "Add Adobe Fonts…", help: "Sign in to Adobe Fonts and add fonts in a FontDesk window. Creative Cloud installs them on this Mac.", run: { presentAdobeFonts(at: AdobeFontsService.homeURL) }),
                    .init(title: "Open Creative Cloud", help: "Open the Creative Cloud desktop app", run: { openCreativeCloud() })
                ],
                caption: "Add fonts at fonts.adobe.com in FontDesk. Creative Cloud installs them on this Mac. Active Adobe fonts show here."
            )

            SidebarServiceSection(
                title: "Google Fonts",
                icon: "globe",
                status: googleStatusText,
                actions: [
                    .init(title: "Add Google Fonts…", help: "Search the Google Fonts catalog in FontDesk and install fonts into My Fonts", run: { showGoogleFonts = true }),
                    .init(title: "Open Google Fonts", help: "Open the Google Fonts website", run: { openURL("https://fonts.google.com/") })
                ],
                caption: "Google Fonts at fonts.google.com are free, open-source fonts. Add them here to install them into My Fonts."
            )
        }
        .listStyle(.sidebar)
    }

    func sidebarRow(_ item: SidebarItem, label: String, icon: String, count: Int? = nil) -> some View {
        HStack(spacing: 6) {
            Label(label, systemImage: icon)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let count {
                Text("\(count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .tag(item)
        .contentShape(Rectangle())
    }

    func folderSidebarRow(_ folder: FontFolder) -> some View {
        let state = folders.state(for: folder.id)
        return HStack(spacing: 6) {
            Label(folder.name, systemImage: folderIcon(folder.id))
                .lineLimit(1)
            Spacer(minLength: 4)
            switch state {
            case .scanning?:
                ProgressView()
                    .controlSize(.mini)
            case .loaded(let result)?:
                Text("\(result.fonts.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            case .unavailable?:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .help("Folder not available")
            case nil:
                EmptyView()
            }
        }
        .help(folder.path)
        .contentShape(Rectangle())
    }

    func folderIcon(_ id: UUID) -> String {
        switch folders.state(for: id) {
        case .loaded(let result)?:
            return result.location.iconName
        case .unavailable?:
            return "exclamationmark.triangle"
        default:
            return "folder"
        }
    }

    var activeFontsCount: Int {
        let names = sets.activeFamilyNames
        return library.families.filter { names.contains($0.name) }.count
    }

    var adobeStatusText: String {
        ServiceStatusText.adobe(count: library.adobeCount)
    }

    var googleStatusText: String {
        ServiceStatusText.google(count: google.installedCount(in: library))
    }

}
