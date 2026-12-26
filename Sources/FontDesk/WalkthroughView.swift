import SwiftUI

extension Notification.Name {
    /// Posted by FontDesk > Show Walkthrough to open the walkthrough again.
    static let showFontDeskWalkthrough = Notification.Name("showFontDeskWalkthrough")
}

/// One page of the walkthrough.
struct WalkthroughPage: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let body: String
    let points: [String]
}

/// Short walkthrough that shows how FontDesk works. FontDesk opens it when
/// "Show the walkthrough at startup" is on (the default). The last page has a
/// check box that turns that setting off for the next launch. You can open the
/// walkthrough again with FontDesk > Show Walkthrough.
struct WalkthroughView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("showWalkthroughAtStartup") private var showWalkthroughAtStartup = true
    @State private var pageIndex = 0

    private static let pages: [WalkthroughPage] = [
        WalkthroughPage(
            icon: "sparkles",
            title: "Welcome to FontDesk",
            body: "FontDesk shows all the fonts on this Mac in one place. It helps you find fonts, make font sets for projects, and add new fonts.",
            points: [
                "See your fonts in one list, with a preview and details for each font.",
                "Make a font set for a design project.",
                "Add fonts from Google Fonts, Adobe Fonts, folders, and font websites."
            ]
        ),
        WalkthroughPage(
            icon: "square.grid.2x2",
            title: "Find your fonts",
            body: "Use the sidebar to open a group of fonts. The list in the middle shows the fonts in that group. The right side shows the preview and details of the selected font.",
            points: [
                "All Fonts and System Fonts show the fonts on this Mac.",
                "My Fonts shows the font files you add yourself.",
                "Adobe Fonts shows fonts that Creative Cloud installs. Google Fonts shows fonts that you install from Google Fonts."
            ]
        ),
        WalkthroughPage(
            icon: "folder",
            title: "Make font sets",
            body: "A font set holds the fonts for one project. Make a new font set in the sidebar, then drag fonts into it. Click a set with the right mouse button to see more commands.",
            points: [
                "Package Font Set copies your own font files into one folder for another person. It does not copy Adobe, system, or all-users fonts.",
                "Convert Set saves the fonts of the set in another format.",
                "Deactivate Set turns the fonts of the set off until you need them again."
            ]
        ),
        WalkthroughPage(
            icon: "plus.circle",
            title: "Add more fonts",
            body: "Use the Add button, the Dashboard, or the sidebar to add fonts. FontDesk shows where each font comes from.",
            points: [
                "Add Font Files copies font files you own into My Fonts.",
                "Add Google Fonts installs free fonts from fonts.google.com into My Fonts.",
                "Add Adobe Fonts opens fonts.adobe.com. Creative Cloud installs those fonts on this Mac. FontDesk keeps your Adobe session for the next time."
            ]
        ),
        WalkthroughPage(
            icon: "network",
            title: "Folders, servers, and websites",
            body: "FontDesk can read the fonts in a folder without installing them. You can also save font websites and server logins.",
            points: [
                "Add Font Folder scans a folder on this Mac, an external drive, or a server.",
                "Saved server passwords stay in your Mac's Keychain, not in a FontDesk file.",
                "Font websites open in your browser. FontDesk can search a website for a font name."
            ]
        ),
        WalkthroughPage(
            icon: "text.viewfinder",
            title: "Find a font from a picture",
            body: "Have a picture of text? Find Font from Image sends the picture to WhatFontIs.com and lists the fonts that look like it. This needs a free WhatFontIs API key.",
            points: [
                "Each match shows if the font is on this Mac.",
                "Search a match on Google Fonts or Adobe Fonts.",
                "FontDesk keeps your WhatFontIs API key in your Mac's Keychain."
            ]
        ),
        WalkthroughPage(
            icon: "character.cursor.ibeam",
            title: "Preview and keep your place",
            body: "Select a font to try it in the preview box. Type your own words, choose a style, and move the size slider. FontDesk remembers your settings when you quit and open it again.",
            points: [
                "The Preview Window button opens a second window with the same font.",
                "FontDesk opens on the same page, search, font, and preview text at the next start.",
                "To see this walkthrough again, choose FontDesk > Show Walkthrough."
            ]
        )
    ]

    private var page: WalkthroughPage { Self.pages[pageIndex] }
    private var isLastPage: Bool { pageIndex == Self.pages.count - 1 }
    private var primaryTitle: String { isLastPage ? "Get Started" : "Next" }

    /// The check box on the last page. It saves the same setting as the switch
    /// in Settings, so FontDesk remembers the choice at the next launch.
    private var hideOnNextLaunch: Binding<Bool> {
        Binding(
            get: { !showWalkthroughAtStartup },
            set: { showWalkthroughAtStartup = !$0 }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                Image(systemName: page.icon)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 64, height: 64)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.12)))
                VStack(alignment: .leading, spacing: 8) {
                    Text(page.title)
                        .font(.title2.weight(.bold))
                    Text(page.body)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28)
            .padding(.top, 28)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(page.points, id: \.self) { point in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Text(point)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(22)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
            .padding(.horizontal, 28)
            .padding(.top, 20)

            if isLastPage {
                Toggle("Do not show this walkthrough on the next launch", isOn: hideOnNextLaunch)
                    .toggleStyle(.checkbox)
                    .padding(.horizontal, 30)
                    .padding(.top, 16)
            }

            Spacer(minLength: 16)

            HStack {
                Button("Skip") { dismiss() }
                    .help("Close the walkthrough")
                Spacer()
                HStack(spacing: 6) {
                    ForEach(Self.pages.indices, id: \.self) { index in
                        Circle()
                            .fill(index == pageIndex ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 7, height: 7)
                    }
                }
                Spacer()
                HStack(spacing: 8) {
                    Button("Back") { goBack() }
                        .disabled(pageIndex == 0)
                    Button(primaryTitle) { goForward(from: pageIndex) }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
        .frame(width: 660, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func goBack() {
        guard pageIndex > 0 else { return }
        pageIndex -= 1
    }

    /// Uses the page that drew the button, not the current page. A click that
    /// reaches the button twice stays on the next page. Only the button that was
    /// drawn on the last page closes the walkthrough.
    private func goForward(from page: Int) {
        if page < Self.pages.count - 1 {
            pageIndex = page + 1
        } else {
            dismiss()
        }
    }
}

/// Settings window (FontDesk > Settings, ⌘,). The walkthrough switch is here so
/// the user can keep the walkthrough on or turn it off.
struct FontDeskSettingsView: View {
    @AppStorage("showWalkthroughAtStartup") private var showWalkthroughAtStartup = true

    var body: some View {
        Form {
            Section {
                Toggle("Show the walkthrough at startup", isOn: $showWalkthroughAtStartup)
                Text("When this is on, FontDesk shows the walkthrough when the app opens. The check box on the last walkthrough page changes this same setting. To see the walkthrough again now, choose FontDesk > Show Walkthrough.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Walkthrough")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(.vertical, 6)
    }
}
