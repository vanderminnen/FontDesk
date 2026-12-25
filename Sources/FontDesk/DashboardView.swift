import AppKit
import SwiftUI

/// Shared status lines for the Adobe Creative Cloud and Google Fonts cards.
enum ServiceStatusText {
    static func adobe(count: Int) -> String {
        if count == 0 { return "No Adobe Fonts are active right now." }
        return count == 1 ? "1 Adobe font family is active." : "\(count) Adobe font families are active."
    }

    static func google(count: Int) -> String {
        if count == 0 { return "No Google Fonts are installed right now." }
        return count == 1 ? "1 Google font family is installed." : "\(count) Google font families are installed."
    }
}

/// Left column of the Dashboard. Lists the common actions as buttons.
struct DashboardQuickActions: View {
    let onAddFonts: () -> Void
    let onConvertFontFile: () -> Void
    let onAddFolder: () -> Void
    let onConnectServer: () -> Void
    let onAddServerLogin: () -> Void
    let onAddGoogleFonts: () -> Void
    let onFindFontFromImage: () -> Void
    let onAddWebsite: () -> Void
    let onNewSet: () -> Void

    @EnvironmentObject private var library: FontLibrary
    @EnvironmentObject private var folders: FontFolderStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                sectionLabel("Quick Actions")
                VStack(alignment: .leading, spacing: 8) {
                    actionButton("Add Font Files…", systemImage: "plus.circle", help: "Add font files you own to My Fonts", action: onAddFonts)
                    actionButton("Convert Font…", systemImage: "arrow.triangle.2.circlepath", help: "Save a copy of a font in another format, such as .otf, .woff or .pfb", action: onConvertFontFile)
                    actionButton("Add Font Folder…", systemImage: "folder.badge.plus", help: "Scan a folder on this Mac, an external drive or a mounted server", action: onAddFolder)
                    actionButton("Connect to Server…", systemImage: "network", help: "Connect to a folder on a file server", action: onConnectServer)
                    actionButton("Add Server Login…", systemImage: "key", help: "Save a server address, user name and password for one-click connect", action: onAddServerLogin)
                    actionButton("Add Google Fonts…", systemImage: "globe", help: "Browse and install free Google Fonts", action: onAddGoogleFonts)
                    actionButton("Find Font from Image…", systemImage: "text.viewfinder", help: "Upload a picture of text and find a font that looks like it", action: onFindFontFromImage)
                    actionButton("Add Website…", systemImage: "safari", help: "Add a font website as a source", action: onAddWebsite)
                    actionButton("New Font Set…", systemImage: "folder", help: "Create a font set for a project", action: onNewSet)
                }
                sectionLabel("Tools")
                VStack(alignment: .leading, spacing: 8) {
                    actionButton("Open Preview Window", systemImage: "macwindow.on.rectangle", help: "Show the selected font in a separate window") {
                        openWindow(id: "preview")
                    }
                    actionButton("Refresh Fonts", systemImage: "arrow.clockwise", help: "Scan installed fonts again") {
                        library.refresh()
                    }
                    actionButton("Scan All Folders", systemImage: "arrow.triangle.2.circlepath", help: "Scan all font folders again") {
                        folders.rescanAll()
                    }
                }
                Text("Use the sidebar to open a source, a folder or a font set.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    private func actionButton(_ title: String, systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .help(help)
    }
}

/// Right column of the Dashboard. Gives an overview of every source and the
/// options the user asked for.
struct DashboardView: View {
    @EnvironmentObject private var library: FontLibrary
    @EnvironmentObject private var sets: FontSetStore
    @EnvironmentObject private var folders: FontFolderStore
    @EnvironmentObject private var websites: WebsiteStore
    @EnvironmentObject private var google: GoogleFontsStore
    @EnvironmentObject private var servers: SavedServerStore

    @Binding var sidebarItem: SidebarItem?
    @Binding var showGoogleFonts: Bool

    let connectingServerID: UUID?
    let onAddFolder: () -> Void
    let onConnectServer: () -> Void
    let onAddServerLogin: () -> Void
    let onEditServerLogin: (SavedServer) -> Void
    let onConnectServerLogin: (SavedServer) -> Void
    let onRemoveServerLogin: (SavedServer) -> Void
    let onNewSet: () -> Void
    let onAddWebsite: () -> Void
    let onConvertSet: (FontSet) -> Void
    let onPackageSet: (FontSet) -> Void
    let onToggleSet: (FontSet) -> Void
    let onShowAdobeFonts: (URL) -> Void
    let onOpenCreativeCloud: () -> Void
    let onOpenGoogleFonts: () -> Void
    let onFindFontFromImage: () -> Void

    @State private var adobeSearchText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                statsCard
                serversCard
                adobeCard
                googleCard
                fontFinderCard
                websitesCard
                foldersCard
                setsCard
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - Header and cards

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Dashboard")
                .font(.system(size: 26, weight: .bold))
            Text("All FontDesk options in one place. Use Quick Actions on the left, or start from a card below.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statsCard: some View {
        dashboardCard("At a Glance", icon: "chart.bar") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10, alignment: .leading)], alignment: .leading, spacing: 10) {
                statTile("\(library.families.count)", "All Fonts", "square.grid.2x2")
                statTile("\(library.userCount)", "My Fonts", "person")
                statTile("\(library.adobeCount)", "Adobe Active", "cloud")
                statTile("\(google.installedCount(in: library))", "Google Fonts", "globe")
                statTile("\(library.systemCount)", "System Fonts", "apple.logo")
                statTile("\(sets.sets.count)", "Font Sets", "folder")
                statTile("\(folders.folders.count)", "Folders", "network")
                statTile("\(websites.websites.count)", "Websites", "safari")
            }
        }
    }

    private var adobeCard: some View {
        dashboardCard("Adobe Creative Cloud", icon: "cloud.fill") {
            Text(ServiceStatusText.adobe(count: library.adobeCount))
                .font(.callout)
            cardNote("Add Adobe Fonts in FontDesk: sign in with your Adobe ID once in the pop-up. FontDesk keeps that session for next time. Then choose Add family on a font. The Creative Cloud desktop app installs it on this Mac. FontDesk never asks for your Adobe password. Active Adobe fonts show up here so you can preview them with your own text.")
            actionRow { adobeButtons }
            HStack(spacing: 8) {
                TextField("Find a font on Adobe Fonts", text: $adobeSearchText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { searchAdobeFonts() }
                Button("Search") { searchAdobeFonts() }
                    .disabled(adobeSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Search Adobe Fonts in FontDesk")
            }
            cardNote("Search opens the Adobe Fonts results in FontDesk. Choose Add family on a font to install it.", small: true)
        }
    }

    @ViewBuilder
    private var adobeButtons: some View {
        Button { onShowAdobeFonts(AdobeFontsService.homeURL) } label: { Label("Add Adobe Fonts…", systemImage: "plus.circle") }
        Button { onOpenCreativeCloud() } label: { Label("Open Creative Cloud", systemImage: "cloud") }
    }

    private var googleCard: some View {
        dashboardCard("Google Fonts", icon: "globe") {
            Text(ServiceStatusText.google(count: google.installedCount(in: library)))
                .font(.callout)
            cardNote("Google Fonts at fonts.google.com are free, open-source fonts. Add them in FontDesk and install them into My Fonts.")
            actionRow { googleButtons }
        }
    }

    @ViewBuilder
    private var googleButtons: some View {
        Button { showGoogleFonts = true } label: { Label("Add Google Fonts…", systemImage: "plus.circle") }
        Button { onOpenGoogleFonts() } label: { Label("Open Google Fonts", systemImage: "safari") }
    }

    private var fontFinderCard: some View {
        dashboardCard("Find Font from Image", icon: "text.viewfinder") {
            cardNote("Have a picture of text? Upload it in FontDesk. FontDesk sends it to WhatFontIs.com and lists fonts that look like it. A match shows if it is on this Mac, and you can look for its name in Google Fonts or Adobe Fonts.")
            Button { onFindFontFromImage() } label: { Label("Find Font from Image…", systemImage: "magnifyingglass") }
        }
    }

    private var websitesCard: some View {
        dashboardCard("Font Websites", icon: "safari") {
            if websites.websites.isEmpty {
                cardNote("Add font shops, foundries and other font websites. They show up in the sidebar so you can open them or search them for a font.")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(websites.websites) { site in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(site.name)
                                    .font(.callout)
                                    .lineLimit(1)
                                Text(site.address)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Button("Open") {
                                if let url = site.openURL {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .controlSize(.small)
                            .help("Open \(site.name) in your browser")
                        }
                    }
                }
            }
            Button { onAddWebsite() } label: { Label("Add Website…", systemImage: "plus.circle") }
            cardNote("FontDesk opens websites in your browser. Fonts, previews and licenses stay on the website.", small: true)
        }
    }

    private var foldersCard: some View {
        dashboardCard("Folders and Servers", icon: "network") {
            if folders.folders.isEmpty {
                cardNote("Scan a folder on this Mac, an external drive or a mounted server to find fonts without installing them.")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(folders.folders) { folder in
                        Button {
                            sidebarItem = .folder(folder.id)
                        } label: {
                            HStack(spacing: 8) {
                                Label(folder.name, systemImage: "folder")
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                Text(folderStatus(folder))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Open \(folder.name)")
                    }
                }
            }
            actionRow { folderButtons }
            cardNote("Fonts in folders are previewed where they are. Nothing is copied until you install a font.", small: true)
        }
    }

    @ViewBuilder
    private var folderButtons: some View {
        Button { onAddFolder() } label: { Label("Add Folder…", systemImage: "folder.badge.plus") }
        Button { onConnectServer() } label: { Label("Connect to Server…", systemImage: "network") }
    }

    private var serversCard: some View {
        dashboardCard("Servers and Passwords", icon: "key.fill") {
            if servers.servers.isEmpty {
                cardNote("Save the server address, user name and password for the servers you use. Connect mounts the server and opens its fonts in FontDesk.")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(servers.servers) { server in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Text(server.displayName)
                                        .font(.callout)
                                        .lineLimit(1)
                                    if servers.hasSavedPassword(for: server.id) {
                                        Image(systemName: "lock.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .help("Password saved in your Keychain")
                                    }
                                }
                                Text(server.summary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Button(connectingServerID == server.id ? "Connecting…" : "Connect") {
                                onConnectServerLogin(server)
                            }
                            .controlSize(.small)
                            .disabled(connectingServerID != nil)
                            .help("Connect to \(server.displayName) with the saved user name and password")
                            Menu {
                                Button("Edit Server…") { onEditServerLogin(server) }
                                Divider()
                                Button("Remove Server", role: .destructive) { onRemoveServerLogin(server) }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .disabled(connectingServerID != nil)
                            .help("Edit or remove this server")
                        }
                    }
                }
            }
            Button { onAddServerLogin() } label: { Label("Add Server Login…", systemImage: "plus.circle") }
            cardNote("Passwords are stored in your Mac's Keychain, not in a FontDesk file.", small: true)
        }
    }

    private var setsCard: some View {
        dashboardCard("Font Sets", icon: "folder") {
            if sets.sets.isEmpty {
                cardNote("Make a font set for each project. Add fonts from any font preview, then convert the set to one format in one folder or package it into a folder.")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(sets.sets) { fontSet in
                        HStack(spacing: 8) {
                            Button {
                                sidebarItem = .set(fontSet.id)
                            } label: {
                                Label(fontSet.name, systemImage: "folder")
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                            .help("Open \(fontSet.name)")
                            Spacer(minLength: 6)
                            Text(fontSet.families.count == 1 ? "1 font" : "\(fontSet.families.count) fonts")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button {
                                onToggleSet(fontSet)
                            } label: {
                                Label(fontSet.isActive ? "Active" : "Inactive", systemImage: fontSet.isActive ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(fontSet.isActive ? Color.green : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(fontSet.isActive ? "Deactivate this set" : "Activate this set")
                            Button("Convert…") { onConvertSet(fontSet) }
                                .controlSize(.small)
                                .help("Convert all fonts in this set to one format in one folder")
                            Button("Package…") { onPackageSet(fontSet) }
                                .controlSize(.small)
                                .help("Copy this set's fonts into a folder that you choose")
                        }
                    }
                }
            }
            Button { onNewSet() } label: { Label("New Font Set…", systemImage: "plus.circle") }
            cardNote("Fonts in My Fonts and in FontDesk's Inactive Fonts folder can be copied into a package or converted to one format in one folder. System, all-users and Adobe fonts are listed but not copied or converted.", small: true)
        }
    }

    // MARK: - Helpers

    private func dashboardCard<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
    }

    private func cardNote(_ text: String, small: Bool = false) -> some View {
        Text(text)
            .font(small ? .caption2 : .caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func actionRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { content() }
            VStack(alignment: .leading, spacing: 8) { content() }
        }
    }

    private func statTile(_ value: String, _ label: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(label, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
    }

    private func folderStatus(_ folder: FontFolder) -> String {
        switch folders.state(for: folder.id) {
        case .scanning?:
            return "Scanning…"
        case .loaded(let result)?:
            return result.fonts.count == 1 ? "1 family" : "\(result.fonts.count) families"
        case .unavailable?:
            return "Not available"
        case nil:
            return ""
        }
    }

    private func searchAdobeFonts() {
        let query = adobeSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let url = AdobeFontsService.searchURL(for: query) else { return }
        onShowAdobeFonts(url)
    }
}
