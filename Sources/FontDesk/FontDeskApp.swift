import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        snapshotIfRequested()
    }

    /// Debug aid: `FontDesk --snapshot /tmp/out.png` writes the window to a PNG and quits.
    private func snapshotIfRequested() {
        let args = CommandLine.arguments
        guard let flagIndex = args.firstIndex(of: "--snapshot"), flagIndex + 1 < args.count else { return }
        let outputPath = args[flagIndex + 1]
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            let window = NSApp.windows.first { $0.isVisible && $0.contentView != nil } ?? NSApp.windows.first
            if let window, let view = window.contentView {
                window.displayIfNeeded()
                let size = view.bounds.size
                let scale = window.backingScaleFactor
                if let context = CGContext(
                    data: nil,
                    width: Int(size.width * scale),
                    height: Int(size.height * scale),
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    context.scaleBy(x: scale, y: scale)
                    context.translateBy(x: 0, y: size.height)
                    context.scaleBy(x: 1, y: -1)
                    view.layer?.render(in: context)
                    if let image = context.makeImage(),
                       let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                        try? data.write(to: URL(fileURLWithPath: outputPath))
                    }
                }
            }
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct FontDeskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = FontLibrary()
    @StateObject private var setStore = FontSetStore()
    @StateObject private var folderStore = FontFolderStore()
    @StateObject private var googleStore = GoogleFontsStore()
    @StateObject private var websiteStore = WebsiteStore()
    @StateObject private var savedServerStore = SavedServerStore()
    @StateObject private var preview = PreviewModel()
    @StateObject private var updater = UpdateChecker()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .environmentObject(setStore)
                .environmentObject(folderStore)
                .environmentObject(googleStore)
                .environmentObject(websiteStore)
                .environmentObject(savedServerStore)
                .environmentObject(preview)
                .environmentObject(updater)
                .frame(minWidth: 980, minHeight: 620)
        }
        .defaultSize(width: 1220, height: 780)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About FontDesk") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "FontDesk",
                        .applicationVersion: UpdateChecker.currentVersion,
                        .credits: NSAttributedString(
                            string: "A local font dashboard for macOS.\nAdobe Fonts are added at fonts.adobe.com in a FontDesk pop-up window and installed by Creative Cloud.\nGoogle Fonts are downloaded from fonts.google.com into My Fonts.\nFind Font from Image uses WhatFontIs.com and needs a free WhatFontIs API key.\nFont conversion uses FontForge (GPL license).\nFont websites open in your browser.\nServer passwords are stored in your Mac's Keychain.",
                            attributes: [.font: NSFont.systemFont(ofSize: 11)]
                        )
                    ])
                }
            }
            CommandGroup(after: .appInfo) {
                Button("Show Walkthrough") {
                    NotificationCenter.default.post(name: .showFontDeskWalkthrough, object: nil)
                }
                Button("Check for Updates…") {
                    Task { await updater.checkNow() }
                }
            }
        }

        Window("Font Preview", id: "preview") {
            PreviewWindowView()
                .environmentObject(library)
                .environmentObject(folderStore)
                .environmentObject(preview)
        }
        .defaultSize(width: 780, height: 560)

        Settings {
            FontDeskSettingsView()
        }
    }
}
