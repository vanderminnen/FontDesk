import AppKit
import Combine
import Foundation

/// Latest FontDesk release on GitHub, from the releases API.
private struct LatestRelease: Decodable {
    let tag_name: String
    let html_url: String
    let assets: [Asset]?

    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }
}

/// Result of one update check.
private struct ReleaseResult {
    let version: String
    let isNewer: Bool
    let downloadURL: URL
    let releaseURL: URL
}

/// Checks GitHub for a newer FontDesk release. The app runs one quiet check
/// when it opens, and the app menu has a Check for Updates item.
@MainActor
final class UpdateChecker: ObservableObject {
    /// The newer version, when one is on GitHub. The toolbar shows a button then.
    @Published private(set) var availableVersion: String?

    private var availableDownloadURL: URL?
    private var checkedOnLaunch = false

    /// The version of this copy of FontDesk, from Info.plist.
    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    /// Quiet check when the app opens. It runs one time per launch and shows
    /// no alert when it fails or finds nothing new.
    func checkOnLaunch() async {
        guard !checkedOnLaunch else { return }
        checkedOnLaunch = true
        guard let result = try? await fetchLatestRelease() else { return }
        apply(result)
    }

    /// Check from the App menu and show the result in an alert.
    func checkNow() async {
        checkedOnLaunch = true
        do {
            let result = try await fetchLatestRelease()
            apply(result)
            let alert = NSAlert()
            if result.isNewer {
                alert.messageText = "FontDesk \(result.version) Is Available"
                alert.informativeText = "You have FontDesk \(Self.currentVersion). Download the new version from GitHub."
                alert.addButton(withTitle: "Download")
                alert.addButton(withTitle: "Later")
                if alert.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(result.downloadURL)
                }
            } else {
                alert.messageText = "FontDesk Is Up to Date"
                alert.informativeText = "You have the latest version of FontDesk (\(Self.currentVersion))."
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could Not Check for Updates"
            alert.informativeText = "FontDesk could not check for updates. Check your internet connection and try again."
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    /// Opens the download page for the newer version in the default browser.
    func openDownload() {
        if let availableDownloadURL {
            NSWorkspace.shared.open(availableDownloadURL)
        }
    }

    private func apply(_ result: ReleaseResult) {
        if result.isNewer {
            availableVersion = result.version
            availableDownloadURL = result.downloadURL
        } else {
            availableVersion = nil
            availableDownloadURL = nil
        }
    }

    private func fetchLatestRelease() async throws -> ReleaseResult {
        let url = URL(string: "https://api.github.com/repos/vanderminnen/FontDesk/releases/latest")!
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("FontDesk", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let release = try JSONDecoder().decode(LatestRelease.self, from: data)
        let version = release.tag_name.hasPrefix("v") || release.tag_name.hasPrefix("V")
            ? String(release.tag_name.dropFirst())
            : release.tag_name
        let releaseURL = URL(string: release.html_url) ?? URL(string: "https://github.com/vanderminnen/FontDesk/releases")!
        let assetName = "FontDesk-\(version).dmg"
        let dmgURL = release.assets?
            .first { $0.name == assetName }
            .flatMap { URL(string: $0.browser_download_url) }
        return ReleaseResult(
            version: version,
            isNewer: Self.isVersion(version, newerThan: Self.currentVersion),
            downloadURL: dmgURL ?? releaseURL,
            releaseURL: releaseURL
        )
    }

    /// True when `version` is later than `current`. Compares the numbers
    /// between the dots, so 1.10 is later than 1.9.
    static func isVersion(_ version: String, newerThan current: String) -> Bool {
        let newParts = version.split(separator: ".").map { Int($0) ?? 0 }
        let oldParts = current.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(newParts.count, oldParts.count)
        for index in 0..<count {
            let newValue = index < newParts.count ? newParts[index] : 0
            let oldValue = index < oldParts.count ? oldParts[index] : 0
            if newValue != oldValue {
                return newValue > oldValue
            }
        }
        return false
    }
}
