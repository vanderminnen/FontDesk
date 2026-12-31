import AppKit
import Combine
import SwiftUI
import WebKit

/// Adobe Fonts addresses and the Creative Cloud desktop app location.
/// Adobe fonts are installed on this Mac by the Creative Cloud desktop app.
/// FontDesk opens fonts.adobe.com in its own pop-up window so you do not have
/// to switch to a web browser to sign in and add fonts.
enum AdobeFontsService {
    static let homeURL = URL(string: "https://fonts.adobe.com/")!

    static func searchURL(for familyName: String) -> URL? {
        var components = URLComponents(string: "https://fonts.adobe.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: familyName)]
        return components?.url
    }

    /// The Creative Cloud desktop app, when it is installed on this Mac.
    static var creativeCloudAppURL: URL? {
        let fm = FileManager.default
        let candidates = [
            "/Applications/Utilities/Adobe Creative Cloud/ACC/Creative Cloud.app",
            "/Applications/Adobe Creative Cloud/Adobe Creative Cloud/Adobe Creative Cloud.app",
            "/Applications/Adobe Creative Cloud/Adobe Creative Cloud.app"
        ]
        for path in candidates where fm.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.adobe.acc.AdobeCreativeCloud")
    }

    static var isCreativeCloudInstalled: Bool {
        creativeCloudAppURL != nil
    }

    /// Opens the Creative Cloud desktop app, where you can manage and turn
    /// Adobe fonts on or off. Opens Adobe's website when the app is not installed.
    @MainActor
    static func openCreativeCloud() {
        if let url = creativeCloudAppURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else if let web = URL(string: "https://creativecloud.adobe.com") {
            NSWorkspace.shared.open(web)
        }
    }

    /// Adobe sign-in and font pages stay in the pop-up window. Links to other
    /// sites open in the default browser.
    static func isAdobeHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        let domains = ["adobe.com", "adobelogin.com", "adobe.io", "adobecc.com", "typekit.com", "typekit.net"]
        return domains.contains { lower == $0 || lower.hasSuffix("." + $0) }
    }

    /// Hosts that show Adobe sign-in pages. FontDesk never adds its style
    /// sheet to these pages.
    static func isSignInHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "adobelogin.com" || lower.hasSuffix(".adobelogin.com") { return true }
        if lower == "adobe.com" || lower.hasSuffix(".adobe.com") {
            let signInPrefixes = ["auth.", "ims-", "ims.", "accounts."]
            if signInPrefixes.contains(where: { lower.hasPrefix($0) }) { return true }
            if lower.contains("adobeid") { return true }
        }
        return false
    }

    /// Common sign-in providers that Adobe's sign-in page sends to their own
    /// websites. Those links open in the default browser, so their sign-in does
    /// not sign FontDesk in.
    static func signInProviderName(for host: String) -> String? {
        let lower = host.lowercased()
        if lower == "google.com" || lower.hasSuffix(".google.com") { return "Google" }
        if lower == "apple.com" || lower.hasSuffix(".apple.com") { return "Apple" }
        if lower == "facebook.com" || lower.hasSuffix(".facebook.com") { return "Facebook" }
        if lower == "live.com" || lower.hasSuffix(".live.com") || lower == "microsoftonline.com" || lower.hasSuffix(".microsoftonline.com") {
            return "Microsoft"
        }
        return nil
    }

    /// True when the FontDesk style sheet may be added to this page. FontDesk
    /// styles only fonts.adobe.com pages and leaves sign-in pages unchanged.
    static func allowsStyleSheet(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), host == "fonts.adobe.com" else { return false }
        if isSignInHost(host) { return false }
        let path = url.path.lowercased()
        if path.contains("login") || path.contains("signin") || path.contains("sign-in") { return false }
        return true
    }
}

/// The FontDesk style sheet for fonts.adobe.com. It changes colors, fonts,
/// cards and buttons to look like FontDesk. Some of Adobe's controls live in
/// shadow roots, so the style is also added inside each open shadow root.
/// Sign-in pages, sign-in hosts and pages with a sign-in form are never styled.
enum AdobeFontsStyleSheet {
    static let css = """
    :root {
      color-scheme: light dark;
      --fd-font: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", Arial, sans-serif;
      --fd-bg: #ffffff;
      --fd-panel: #f5f5f7;
      --fd-text: #1d1d1f;
      --fd-secondary: #6e6e73;
      --fd-border: rgba(0, 0, 0, 0.12);
      --fd-accent: __FD_ACCENT__;
      --fd-radius: 12px;
      --fd-control-radius: 8px;
      --fd-card: #ffffff;
      --fd-card-border: rgba(0, 0, 0, 0.12);
      --fd-card-text: #1d1d1f;
      --fd-card-shadow: 0 1px 2px rgba(0, 0, 0, 0.06);
      --fd-card-shadow-hover: 0 6px 18px rgba(0, 0, 0, 0.12);
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --fd-bg: #1e1e1e;
        --fd-panel: #2a2a2c;
        --fd-text: #f5f5f7;
        --fd-secondary: #a1a1a6;
        --fd-border: rgba(255, 255, 255, 0.14);
      }
    }

    /* Page colors and UI font. Font samples keep their own fonts. */
    html, body {
      background: var(--fd-bg) !important;
      color: var(--fd-text) !important;
    }
    body {
      font-family: var(--fd-font) !important;
      -webkit-font-smoothing: antialiased;
    }
    ::selection { background: color-mix(in srgb, var(--fd-accent) 30%, transparent) !important; }

    h1, h2, h3, h4, h5, h6,
    [class*="spectrum-Heading"],
    .homepage--searchbar-hero-section-title,
    .homepage__section-title,
    .homepage--typographer-module-heading,
    .homepage--glyph-finder-module-heading,
    .homepage--banner-section-heading,
    .adobe-fonts-family__heading,
    .adobe-fonts-family__details-section-header,
    .adobe-fonts-family__details-section-subheader,
    .adobe-fonts-family__recommendation-section-title {
      font-family: var(--fd-font) !important;
      color: var(--fd-text) !important;
      letter-spacing: -0.015em !important;
    }
    .spectrum-Body, .spectrum-Body--secondary, .spectrum-Body--large,
    .homepage__section-description,
    .homepage--browse-filters-description,
    .homepage--banner-section-description,
    .homepage--searchbar-hero-section-lead-text,
    #family-counts-text,
    .licensing-info-item-blocks-heading,
    .licensing-info-item-blocks-subtext {
      font-family: var(--fd-font) !important;
      color: var(--fd-text) !important;
    }
    .spectrum-Body--secondary,
    .homepage__section-description,
    .homepage--browse-filters-description,
    .licensing-info-item-blocks-subtext,
    .licensing-info-items-subtext {
      color: var(--fd-secondary) !important;
    }

    /* App-like chrome: hide Adobe's top bars, promos, cookie notices and footer. */
    af-top-app-bar,
    af-universal-nav,
    #universal-nav-container,
    footer.adobe-fonts-footer,
    #section-top-notifications,
    #section-bottom-notifications,
    #notification-content-container,
    af-notification-toast,
    af-bottom-notification,
    af-feedback-button,
    #onetrust-consent-sdk,
    #onetrust-banner-sdk,
    .evidon-notice-link {
      display: none !important;
    }
    #sitewide-header {
      background: var(--fd-panel) !important;
      border-bottom: 1px solid var(--fd-border) !important;
      box-shadow: none !important;
    }
    af-top-navbar, #header-top-nav {
      background: transparent !important;
      font-family: var(--fd-font) !important;
      box-shadow: none !important;
    }
    #adobe-fonts-main-content {
      padding: 12px 24px 40px !important;
    }
    a {
      color: var(--fd-accent) !important;
      text-underline-offset: 2px;
    }
    a:hover { color: color-mix(in srgb, var(--fd-accent) 80%, var(--fd-text)) !important; }

    /* Family cards look like FontDesk cards. Their surfaces stay light so font
       samples stay easy to read in both Light and Dark mode. */
    a.unified-family-card,
    .adobe-fonts-family-card,
    li.adobe-fonts-family-image-card-view,
    [class~="font-variation-card"],
    [class~="neue-font-variation-card"] {
      box-sizing: border-box !important;
      background: var(--fd-card) !important;
      color: var(--fd-card-text) !important;
      color-scheme: light !important;
      border: 1px solid var(--fd-card-border) !important;
      border-radius: var(--fd-radius) !important;
      box-shadow: var(--fd-card-shadow) !important;
      text-decoration: none !important;
      overflow: hidden;
      transition: transform 0.12s ease, box-shadow 0.12s ease, border-color 0.12s ease !important;
    }
    a.unified-family-card { padding: 12px !important; }
    a.unified-family-card:hover,
    .adobe-fonts-family-card:hover,
    li.adobe-fonts-family-image-card-view:hover,
    [class~="font-variation-card"]:hover,
    [class~="neue-font-variation-card"]:hover {
      border-color: var(--fd-accent) !important;
      border-color: color-mix(in srgb, var(--fd-accent) 55%, var(--fd-card-border)) !important;
      box-shadow: var(--fd-card-shadow-hover) !important;
      transform: translateY(-1px);
    }
    a.unified-family-card, a.unified-family-card:hover,
    a.adobe-fonts-family-card--link, a.adobe-fonts-family-card--link:hover {
      color: var(--fd-card-text) !important;
      text-decoration: none !important;
    }
    .adobe-fonts-family-card__family_name,
    .adobe-fonts-family-card__foundry_name,
    .adobe-fonts-family-card__fontpack_name,
    .adobe-fonts-family-card__view_family,
    .adobe-fonts-family-card__count_messages,
    a.unified-family-card h2, a.unified-family-card h3, a.unified-family-card h4,
    [class~="font-variation-card"] h2, [class~="font-variation-card"] h3,
    [class~="neue-font-variation-card"] h2, [class~="neue-font-variation-card"] h3 {
      font-family: var(--fd-font) !important;
      color: var(--fd-card-text) !important;
    }

    /* Buttons: FontDesk accent color and rounded corners. */
    .spectrum-Button,
    a.spectrum-Button,
    button.spectrum-Button,
    button.add-family-button,
    .homepage--browse-all-button,
    .homepage-view-more-button,
    .homepage--banner-Button {
      font-family: var(--fd-font) !important;
      -webkit-appearance: none !important;
      appearance: none !important;
      border-radius: var(--fd-control-radius) !important;
      font-weight: 600 !important;
      min-height: 32px !important;
      padding: 6px 14px !important;
      letter-spacing: normal !important;
      text-transform: none !important;
      box-shadow: none !important;
      text-shadow: none !important;
      transition: background-color 0.12s ease, border-color 0.12s ease, color 0.12s ease, filter 0.12s ease !important;
    }
    .spectrum-Button--primary:not(.remove-family-button),
    button.add-family-button:not(.remove-family-button),
    .homepage--browse-all-button,
    .homepage-view-more-button,
    .homepage--banner-Button,
    .homepage--hero-module-cta {
      background: var(--fd-accent) !important;
      border: 1px solid transparent !important;
      color: #ffffff !important;
      text-decoration: none !important;
    }
    .homepage--hero-module-cta {
      font-family: var(--fd-font) !important;
      border-radius: var(--fd-control-radius) !important;
      font-weight: 600 !important;
      padding: 8px 14px !important;
    }
    .spectrum-Button--primary:not(.remove-family-button):hover,
    button.add-family-button:not(.remove-family-button):hover,
    .homepage--browse-all-button:hover,
    .homepage-view-more-button:hover,
    .homepage--banner-Button:hover,
    .homepage--hero-module-cta:hover {
      filter: brightness(0.92) !important;
      color: #ffffff !important;
    }
    .spectrum-Button--primary .spectrum-Button-label,
    button.add-family-button .spectrum-Button-label,
    button.add-family-button .add-family-label,
    .homepage--banner-Button .spectrum-Button-label,
    .homepage--banner-Button-label {
      color: #ffffff !important;
    }
    .remove-family-button,
    .spectrum-Button--secondary {
      background: transparent !important;
      border: 1px solid var(--fd-accent) !important;
      border-color: color-mix(in srgb, var(--fd-accent) 55%, var(--fd-border)) !important;
      color: var(--fd-accent) !important;
    }
    .remove-family-button .spectrum-Button-label,
    .spectrum-Button--secondary .spectrum-Button-label {
      color: var(--fd-accent) !important;
    }
    .spectrum-ActionButton, .spectrum-ActionButton--quiet, .plain-button {
      font-family: var(--fd-font) !important;
      -webkit-appearance: none !important;
      appearance: none !important;
      border-radius: var(--fd-control-radius) !important;
      background: transparent !important;
      color: var(--fd-text) !important;
      box-shadow: none !important;
    }
    .spectrum-ActionButton:hover, .plain-button:hover {
      background: var(--fd-panel) !important;
    }

    /* Search fields and filters. */
    .spectrum-Textfield-input, .spectrum-Search-input,
    input[type="text"], input[type="search"], input[type="email"], textarea, select {
      font-family: var(--fd-font) !important;
      -webkit-appearance: none !important;
      appearance: none !important;
      background: var(--fd-panel) !important;
      color: var(--fd-text) !important;
      border: 1px solid var(--fd-border) !important;
      border-radius: var(--fd-control-radius) !important;
      box-shadow: none !important;
    }
    input:focus, textarea:focus, select:focus, .spectrum-Textfield-input:focus {
      outline: 2px solid var(--fd-accent) !important;
      outline: 2px solid color-mix(in srgb, var(--fd-accent) 55%, transparent) !important;
      outline-offset: 1px !important;
      border-color: var(--fd-accent) !important;
    }
    input[type="checkbox"], input[type="radio"], input[type="range"], progress {
      accent-color: var(--fd-accent) !important;
    }
    #dynamic-filter-sidebar, #filters-sidebar-container {
      background: var(--fd-panel) !important;
      color: var(--fd-text) !important;
      border: 1px solid var(--fd-border) !important;
      border-radius: var(--fd-radius) !important;
      font-family: var(--fd-font) !important;
    }
    #dynamic-filter-sidebar *, .unified-accordion-button {
      font-family: var(--fd-font) !important;
    }
    .homepage--searchbar-hero-section {
      background: var(--fd-panel) !important;
      border: 1px solid var(--fd-border) !important;
      border-radius: 16px !important;
      padding: 20px !important;
    }
    .homepage--searchbar-hero-section-bg { display: none !important; }

    button:focus-visible, a:focus-visible, input:focus-visible, textarea:focus-visible, .spectrum-Button:focus-visible {
      outline: 2px solid var(--fd-accent) !important;
      outline-offset: 2px !important;
    }
    """

    /// Runs at document start in the top frame. It does nothing to the page
    /// until `applyScript(enabled:)` calls `window.__fontdeskAdobeStyle`. The
    /// script checks the page again on a short timer, because Adobe Fonts
    /// changes pages without a full reload.
    static let bootstrapScript = """
    (function () {
      var ID = "fontdesk-adobe-style";
      function isSignInPage() {
        try {
          var path = (window.location.pathname || "").toLowerCase();
          if (path.indexOf("login") >= 0 || path.indexOf("signin") >= 0 || path.indexOf("sign-in") >= 0) return true;
          if (document.querySelector('input[type="password"], #adobe-id-container, #signInForm, form[action*="adobelogin"]')) return true;
        } catch (e) {}
        return false;
      }
      function canStyle() {
        var host = (window.location.hostname || "").toLowerCase();
        if (host !== "fonts.adobe.com") return false;
        if (host.indexOf("adobeid") >= 0) return false;
        return !isSignInPage();
      }
      function findStyle(root) {
        if (!root) return null;
        if (root.getElementById) {
          var found = root.getElementById(ID);
          if (found) return found;
        }
        return root.querySelector ? root.querySelector("#" + ID) : null;
      }
      function styleFor(root, css) {
        var existing = findStyle(root);
        if (!existing) {
          var doc = root.ownerDocument || document;
          existing = doc.createElement("style");
          existing.id = ID;
          existing.setAttribute("data-fontdesk", "adobe-style");
          var target = root === document ? (document.head || document.documentElement) : root;
          target.appendChild(existing);
        }
        if (existing.textContent !== css) existing.textContent = css;
      }
      function removeFrom(root) {
        var existing = findStyle(root);
        if (existing && existing.parentNode) existing.parentNode.removeChild(existing);
      }
      function applyToTree(root, css) {
        styleFor(root, css);
        var nodes;
        try { nodes = root.querySelectorAll("*"); } catch (e) { return; }
        for (var i = 0; i < nodes.length; i++) {
          var shadow = nodes[i].shadowRoot;
          if (shadow) applyToTree(shadow, css);
        }
      }
      function removeFromTree(root) {
        removeFrom(root);
        var nodes;
        try { nodes = root.querySelectorAll("*"); } catch (e) { return; }
        for (var i = 0; i < nodes.length; i++) {
          var shadow = nodes[i].shadowRoot;
          if (shadow) removeFromTree(shadow);
        }
      }
      function sync() {
        var wanted = window.__fontdeskAdobeStyleEnabled === true
          && typeof window.__fontdeskAdobeStyleCSS === "string"
          && canStyle();
        if (!wanted) {
          if (window.__fontdeskAdobeStyleApplied) {
            removeFromTree(document);
            window.__fontdeskAdobeStyleApplied = false;
          }
          return;
        }
        applyToTree(document, window.__fontdeskAdobeStyleCSS);
        window.__fontdeskAdobeStyleApplied = true;
      }
      window.__fontdeskAdobeStyle = function (enabled, css) {
        window.__fontdeskAdobeStyleEnabled = enabled === true;
        if (typeof css === "string") window.__fontdeskAdobeStyleCSS = css;
        sync();
        return window.__fontdeskAdobeStyleEnabled && canStyle();
      };
      window.setInterval(sync, 1200);
    })();
    """

    /// The accent color of FontDesk on this Mac (the macOS accent color). The
    /// style sheet uses it for buttons, links and focus rings.
    @MainActor
    private static var accentColorHex: String {
        guard let color = NSColor.controlAccentColor.usingColorSpace(.sRGB) else { return "#953d96" }
        let red = Int((color.redComponent * 255).rounded())
        let green = Int((color.greenComponent * 255).rounded())
        let blue = Int((color.blueComponent * 255).rounded())
        return String(format: "#%02x%02x%02x", red, green, blue)
    }

    /// JavaScript that turns the style sheet on or off in the current page.
    @MainActor
    static func applyScript(enabled: Bool) -> String {
        let filled = css.replacingOccurrences(of: "__FD_ACCENT__", with: accentColorHex)
        return "window.__fontdeskAdobeStyle && window.__fontdeskAdobeStyle(\(enabled ? "true" : "false"), \(javaScriptStringLiteral(filled)));"
    }

    private static func javaScriptStringLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let arrayText = String(data: data, encoding: .utf8),
              arrayText.hasPrefix("["), arrayText.hasSuffix("]") else {
            return "\"\""
        }
        return String(arrayText.dropFirst().dropLast())
    }
}

/// A rough sign-in state of the Adobe page in the pop-up window. The state
/// comes from page text that the probe script sees, not from an Adobe API.
enum AdobeSignInState: String {
    case unknown
    case signedOut
    case signedIn
    case signingIn
}

/// Script that reports the Adobe sign-in state of the page. It runs on a short
/// timer because Adobe Fonts changes pages without a full reload. It posts
/// "signingIn", "signedOut" or "signedIn" to the app when the state changes.
/// The check is a heuristic: it looks for sign-in and sign-out controls in the
/// page, including open shadow roots.
enum AdobeFontsAuthProbe {
    static let script = """
    (function () {
      function isVisible(el) {
        try {
          if (!el || el.hidden) return false;
          var style = window.getComputedStyle(el);
          if (style && (style.display === "none" || style.visibility === "hidden" || style.opacity === "0")) return false;
          var rect = el.getBoundingClientRect();
          return rect.width > 0 && rect.height > 0;
        } catch (e) { return false; }
      }
      function collectControls(root, texts, out) {
        if (!root || !root.querySelectorAll) return;
        var nodes;
        try { nodes = root.querySelectorAll("*"); } catch (e) { return; }
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          try {
            var tag = (el.tagName || "").toLowerCase();
            var role = (el.getAttribute && el.getAttribute("role")) || "";
            var isControl = tag === "a" || tag === "button" || role === "button" || role === "link";
            if (isControl && isVisible(el)) {
              var text = (el.innerText || el.textContent || "").replace(/\\s+/g, " ").trim();
              if (text && text.length <= 40) texts.push(text);
              var label = (el.getAttribute("aria-label") || "") + " " + (el.getAttribute("title") || "");
              if (/account menu|your account|adobe account|profile menu|account avatar/i.test(label)) out.account = true;
              var cls = typeof el.className === "string" ? el.className : "";
              if (/avatar/i.test(cls) && (label.length > 1 || tag === "button")) out.account = true;
            }
            if (el.shadowRoot) collectControls(el.shadowRoot, texts, out);
          } catch (e) {}
        }
      }
      function isSignInHost(host) {
        function endsWith(domain) {
          return host === domain || host.slice(-(domain.length + 1)) === "." + domain;
        }
        if (endsWith("adobelogin.com")) return true;
        if (endsWith("adobe.com")) {
          var prefixes = ["auth.", "ims-", "ims.", "accounts."];
          for (var i = 0; i < prefixes.length; i++) {
            if (host.indexOf(prefixes[i]) === 0) return true;
          }
          if (host.indexOf("adobeid") >= 0) return true;
        }
        return false;
      }
      function computeState() {
        var host = (window.location.hostname || "").toLowerCase();
        var path = (window.location.pathname || "").toLowerCase();
        if (isSignInHost(host) || path.indexOf("login") >= 0 || path.indexOf("signin") >= 0 || path.indexOf("sign-in") >= 0) {
          return "signingIn";
        }
        if (host !== "fonts.adobe.com") return null;
        try {
          if (document.querySelector('input[type="password"]')) return "signingIn";
        } catch (e) {}
        var texts = [];
        var out = { account: false };
        collectControls(document, texts, out);
        var signedOut = false;
        var signedIn = false;
        for (var i = 0; i < texts.length; i++) {
          var text = texts[i];
          if (/^sign[ -]?in$/i.test(text)) signedOut = true;
          if (/^sign[ -]?out$/i.test(text)) signedIn = true;
        }
        if (signedIn || out.account) return "signedIn";
        if (signedOut) return "signedOut";
        return null;
      }
      function check() {
        var state = null;
        try { state = computeState(); } catch (e) { return; }
        if (!state || window.__fontdeskAdobeAuthState === state) return;
        window.__fontdeskAdobeAuthState = state;
        try {
          var handlers = window.webkit && window.webkit.messageHandlers;
          if (handlers && handlers.fontdeskAdobeAuth) {
            handlers.fontdeskAdobeAuth.postMessage(state);
          }
        } catch (e) {}
      }
      window.setInterval(check, 2000);
    })();
    """
}

/// Navigation state of the Adobe Fonts web view.
@MainActor
final class AdobeFontsWebModel: ObservableObject {
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = true
    /// A note shown when an Adobe sign-in button opened an external sign-in
    /// provider in the browser instead of signing in inside the pop-up.
    @Published var signInNote: String?
    /// The sign-in state that the probe script last reported for this page.
    @Published var signInState: AdobeSignInState = .unknown
    weak var webView: WKWebView?

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }
}

/// Pop-up window that shows fonts.adobe.com inside FontDesk. You sign in with
/// your Adobe ID and choose Add family on a font. The Creative Cloud desktop
/// app installs the font on this Mac, and the header shows Adobe fonts as they
/// become active.
struct AdobeFontsBrowser: View {
    @EnvironmentObject private var library: FontLibrary

    let startURL: URL
    let onClose: () -> Void

    @StateObject private var web = AdobeFontsWebModel()
    @AppStorage("adobeFontsStyleSheetEnabled") private var styleSheetEnabled = true
    private let refreshTimer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            AdobeFontsWebView(startURL: startURL, styleEnabled: styleSheetEnabled, model: web)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, idealWidth: 1000, maxWidth: .infinity, minHeight: 520, idealHeight: 700, maxHeight: .infinity)
        .background(ResizableSheetWindow(initialSize: NSSize(width: 1000, height: 700), minSize: NSSize(width: 760, height: 520)))
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(refreshTimer) { _ in
            library.refresh()
        }
        .onDisappear {
            library.refresh()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "cloud.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Adobe Fonts")
                        .font(.title2.weight(.bold))
                    Text(headerSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if web.isLoading {
                    ProgressView()
                        .controlSize(.small)
                }
                Button("Done") { onClose() }
                    .keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 8) {
                Button {
                    web.goBack()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                }
                .disabled(!web.canGoBack)
                .help("Go back")
                Button {
                    web.goForward()
                } label: {
                    Label("Forward", systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                }
                .disabled(!web.canGoForward)
                .help("Go forward")
                Button {
                    web.reload()
                } label: {
                    Label("Reload Page", systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                }
                .help("Load this page again")
                Toggle("FontDesk Style", isOn: $styleSheetEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("Use FontDesk's colors, fonts and buttons on Adobe Fonts pages. Adobe sign-in pages are never changed.")
                Button {
                    AdobeFontsService.openCreativeCloud()
                } label: {
                    Label("Open Creative Cloud", systemImage: "cloud")
                }
                .help("Open the Creative Cloud desktop app to manage and turn Adobe fonts on or off")
                Spacer(minLength: 8)
                Text(ServiceStatusText.adobe(count: library.adobeCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            if let signInNote = web.signInNote {
                Label(signInNote, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let authNotice = authNotice {
                Label(authNotice, systemImage: authNoticeIcon)
                    .font(.caption)
                    .foregroundStyle(web.signInState == .signedOut ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    /// A clear message when the page shows that the user is signed out or is
    /// on an Adobe sign-in page, so they know why a font does not activate.
    private var authNotice: String? {
        switch web.signInState {
        case .signedOut:
            return "You are not signed in to Adobe. Sign in with your Adobe ID in this window. Adobe fonts install only through the Creative Cloud app with a valid, paid Adobe account that includes Adobe Fonts."
        case .signingIn:
            return "Sign in with your Adobe ID. Most Adobe Fonts need a paid plan that includes Adobe Fonts. A free account gets only the small basic library."
        case .signedIn, .unknown:
            return nil
        }
    }

    private var authNoticeIcon: String {
        web.signInState == .signedOut ? "exclamationmark.triangle" : "info.circle"
    }

    private var headerSubtitle: String {
        if !AdobeFontsService.isCreativeCloudInstalled {
            return "The Creative Cloud desktop app is needed to install Adobe fonts on this Mac. Sign in with your Adobe ID in this window once; FontDesk keeps the session."
        }
        return "Sign in with your Adobe ID in this window once. FontDesk keeps the session for next time. Choose \"Stay signed in\" on Adobe's page if it is shown, then choose Add family on a font."
    }
}

/// WebKit view for Adobe Fonts. Adobe pages and Adobe sign-in stay in this
/// window. Other sites open in the default browser. App links such as
/// creativecloud:// open the app that owns them.
struct AdobeFontsWebView: NSViewRepresentable {
    let startURL: URL
    let styleEnabled: Bool
    @ObservedObject var model: AdobeFontsWebModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, styleEnabled: styleEnabled)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(
            source: AdobeFontsStyleSheet.bootstrapScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        controller.addUserScript(WKUserScript(
            source: AdobeFontsAuthProbe.script,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        controller.add(context.coordinator, name: AdobeFontsWebView.authMessageName)
        configuration.userContentController = controller
        let webView = WKWebView(frame: .zero, configuration: configuration)
        // Some Adobe pages check for a Safari user agent before they show the full site.
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.webView = webView
        model.webView = webView
        webView.load(URLRequest(url: startURL))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        context.coordinator.setStyleEnabled(styleEnabled, in: nsView)
    }

    /// Removes the script message handler and the user scripts when the pop-up
    /// closes, so the coordinator and the web view can be released.
    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: authMessageName)
        nsView.navigationDelegate = nil
        nsView.uiDelegate = nil
        coordinator.webView = nil
    }

    static let authMessageName = "fontdeskAdobeAuth"

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let model: AdobeFontsWebModel
        private var styleEnabled: Bool
        weak var webView: WKWebView?

        init(model: AdobeFontsWebModel, styleEnabled: Bool) {
            self.model = model
            self.styleEnabled = styleEnabled
        }

        /// The probe script reports the Adobe sign-in state of the page here.
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == AdobeFontsWebView.authMessageName,
                  let raw = message.body as? String,
                  let state = AdobeSignInState(rawValue: raw) else { return }
            model.signInState = state
        }

        /// Turns the FontDesk style sheet on or off in the page that is open.
        func setStyleEnabled(_ enabled: Bool, in webView: WKWebView) {
            guard enabled != styleEnabled else { return }
            styleEnabled = enabled
            applyStyle(to: webView)
        }

        /// Adds the style sheet to Adobe Fonts pages only. Sign-in pages keep
        /// Adobe's look. The script checks the page again before it styles it.
        private func applyStyle(to webView: WKWebView) {
            let allowed = styleEnabled && (webView.url.map(AdobeFontsService.allowsStyleSheet) ?? false)
            webView.evaluateJavaScript(AdobeFontsStyleSheet.applyScript(enabled: allowed), completionHandler: nil)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "http" || scheme == "https" {
                if navigationAction.targetFrame?.isMainFrame == true,
                   let host = url.host, !AdobeFontsService.isAdobeHost(host) {
                    noteExternalSignIn(host: host)
                    NSWorkspace.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.allow)
                return
            }
            if scheme == "about" || scheme == "data" || scheme == "blob" || scheme == "javascript" {
                decisionHandler(.allow)
                return
            }
            // creativecloud://, mailto:, tel: and other app links open the app that owns them.
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        }

        /// Links that ask for a new window load in this window when they are
        /// Adobe pages. Other links open in the default browser.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                let scheme = url.scheme?.lowercased() ?? ""
                if (scheme == "http" || scheme == "https"),
                   let host = url.host, AdobeFontsService.isAdobeHost(host) {
                    webView.load(URLRequest(url: url))
                } else {
                    if let host = url.host { noteExternalSignIn(host: host) }
                    NSWorkspace.shared.open(url)
                }
            }
            return nil
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.isLoading = true
            model.signInNote = nil
            syncNavigation(webView)
        }

        /// Adobe's sign-in page can send Google, Apple, Facebook or Microsoft
        /// sign-in to the default browser. That browser session is separate, so
        /// tell the user how to keep the Adobe session inside FontDesk.
        private func noteExternalSignIn(host: String) {
            guard let provider = AdobeFontsService.signInProviderName(for: host) else { return }
            model.signInNote = "\(provider) sign-in opened in your browser. That sign-in does not sign FontDesk in. Sign in with your Adobe ID in this window to keep the session."
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            syncNavigation(webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.isLoading = false
            syncNavigation(webView)
            applyStyle(to: webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            model.isLoading = false
            syncNavigation(webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            model.isLoading = false
            syncNavigation(webView)
        }

        private func syncNavigation(_ webView: WKWebView) {
            model.canGoBack = webView.canGoBack
            model.canGoForward = webView.canGoForward
        }
    }
}
