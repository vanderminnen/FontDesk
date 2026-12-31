# FontDesk Font Report

Date: December 31, 2026
App build: FontDesk 1.0 (`FontDesk-1.0.dmg`, 48654298 bytes, SHA-256 `829a9e604a644dd52d67da544c09a515e93d93ddcd62946ae58d99dca83ea4cb`)

This report lists:

- the fonts that are inside the FontDesk app package (`FontDesk-FontDesk-FontDesk-FontDesk-1.0.dmg`),
- the fonts that FontDesk can copy into a font set package,
- the fonts that need activation with Creative Cloud and a valid paid Adobe account.

## 1. Fonts inside FontDesk-FontDesk-FontDesk-FontDesk-1.0.dmg

The disk image contains `FontDesk.app`, `Read Me.txt`, and the Applications link.

FontDesk contains no fonts for use in your documents. It contains no Adobe Fonts, no Google Fonts, and no macOS fonts.

The only font files in the app are 6 files inside the FontForge helper app, which FontDesk uses for font conversion:

| Family | Files | Location in app |
| --- | --- | --- |
| Cantarell | Regular, Bold, Oblique, Bold Oblique (4 files) | `FontDesk.app/Contents/Resources/FontForge.app/Contents/Resources/opt/local/share/fontforge/pixmaps/` |
| Inconsolata | Regular, Bold (2 files) | same folder |

- These files are user-interface resources of FontForge. FontDesk does not show them in the font list and does not copy them into font set packages.
- License: SIL Open Font License 1.1. The license text is `OFL.txt` in the same `pixmaps` folder.
- FontForge itself is under the GNU GPL v3 or later. The license text is `FontDesk.app/Contents/Resources/FontForge-COPYING.txt`.

## 2. What FontDesk packages from a font set

FontDesk has a Package Font Set command. It copies font files into one folder with a `Font List.txt` file.

FontDesk copies only:

- font files in My Fonts (`~/Library/Fonts`),
- font files in FontDesk's Inactive Fonts folder.

FontDesk does not copy these fonts. It writes them in `Font List.txt` with the reason:

| Font type | Copied? | Reason |
| --- | --- | --- |
| Adobe Fonts (Creative Cloud) | No | Creative Cloud manages these fonts. Adobe's terms do not allow copying the files. Activate them in Creative Cloud instead. |
| macOS system fonts | No | macOS supplies these fonts. |
| All-users fonts (`/Library/Fonts`) | No | These fonts can belong to other software. |

### Your current font set

Your font set `font set 1` contains one font:

- **Arial Rounded MT Bold** is active. It is a macOS system font (`/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf`).
- If you package `font set 1`, FontDesk copies 0 font files. `Font List.txt` lists Arial Rounded MT Bold as not copied.
- Arial Rounded MT Bold does not need Creative Cloud activation.

### Fonts in My Fonts that can be packaged

| Family | Styles | Files in `~/Library/Fonts` | Source and license |
| --- | --- | --- | --- |
| Montserrat | 17 (Thin to Black, with italics) | `Montserrat-*.ttf` | Installed from Google Fonts in FontDesk. Open license (SIL Open Font License). Free for personal and commercial use. |

- Montserrat is not in `font set 1`. Add Montserrat to a font set first if you want to package it.
- `~/Library/Fonts` is empty right now. Montserrat was removed with Remove Font. Montserrat is not inside `FontDesk-FontDesk-FontDesk-FontDesk-1.0.dmg`.
- There are two older Montserrat files directly in `/Library/Fonts` (`Montserrat-Regular.ttf`, `Montserrat-Bold.ttf`). They are all-users fonts. FontDesk does not copy them.

## 3. Fonts that need Creative Cloud activation

Adobe Fonts from `fonts.adobe.com` are the fonts that need Creative Cloud activation.

### Current state on this Mac

- **Adobe fonts active: 0 families.** The Adobe Fonts library in FontDesk is empty.
- No font on this Mac needs Creative Cloud activation right now.

### How to activate Adobe Fonts legally

Use your own Adobe account with a paid plan:

1. Install the Adobe Creative Cloud desktop app on the Mac.
2. Sign in to the Creative Cloud desktop app with your Adobe ID. The account must have a paid plan that includes Adobe Fonts (for example Creative Cloud All Apps, a paid single-app plan, or Adobe Fonts). A free or trial account gets only a small basic library. Adobe recommends a named-user subscription for desktop font activation.
3. In FontDesk, open the Adobe Fonts pop-up window and sign in with your Adobe ID in that window.
4. Choose Add family (or a style) on `fonts.adobe.com`.
5. Creative Cloud installs the font on the Mac. FontDesk then shows it in the Adobe Fonts library as an active Adobe font.

### License rules for Adobe Fonts

- The license is valid only while your Adobe subscription is paid and active. If the plan ends, the fonts stop working in your documents.
- Do not copy, share, or package Adobe font files. Adobe's terms do not allow this. FontDesk does not copy or convert Adobe fonts for this reason.
- Do not share one Adobe account with other people. Each user needs their own valid subscription.
- A packaged font set that uses Adobe fonts must tell the receiver to activate the same fonts with their own paid Adobe account.

### Important note

`/Library/Fonts` on this Mac contains many fonts with Adobe names (for example Myriad Pro, Minion Pro, Source Sans Pro, Adobe Arabic). These are all-users fonts installed by software on this Mac. They are not Adobe Fonts library fonts. They need no Creative Cloud activation, and FontDesk does not copy them into a package.

### Adobe API keys and the FontDesk session

- Adobe has no API key for desktop font activation. The Adobe Fonts API user token (`fonts.adobe.com/account/tokens`) works only for web projects (kits) and font information. It cannot install fonts on a Mac. Adobe is not accepting new API integrations now.
- Creative Cloud installs Adobe fonts on the Mac. It needs a signed-in Adobe ID. An API key cannot replace this sign-in.
- FontDesk keeps the Adobe session between launches. Sign in one time in the Adobe Fonts window in FontDesk. Select **Stay signed in** on Adobe's page if the page shows it. You sign in again only when Adobe ends the session.
- Do not share your Adobe session, cookie, or token with other people.

## 4. Summary

| Group | Count | Packaged in FontDesk-FontDesk-FontDesk-FontDesk-1.0.dmg | FontDesk can package it | Needs Creative Cloud activation |
| --- | --- | --- | --- | --- |
| Cantarell, Inconsolata (FontForge helper) | 2 families, 6 files | Yes (inside FontForge.app only) | No | No |
| Montserrat (My Fonts) | 1 family, 17 files | No | Yes, if added to a font set | No |
| Arial Rounded MT Bold (macOS system font, in `font set 1`) | 1 family | No | No | No |
| All-users fonts (`/Library/Fonts`) | 130 families | No | No | No |
| macOS system fonts | 174 families | No | No | No |
| Adobe Fonts (fonts.adobe.com) | 0 active | No | No | Yes, with a valid paid Adobe account |

Font library scan on this Mac: 305 families in total.

## Sources

- Font library scan with CoreText on this Mac (December 26, 2026).
- `FontDesk-FontDesk-FontDesk-FontDesk-1.0.dmg` contents, mounted read-only.
- `Sources/FontDesk/FontSetPackager.swift`: copy rules for Package Font Set.
- `Resources/FontForge-NOTICE.txt` and `OFL.txt`: FontForge and bundled font licenses.
- Adobe: Adobe Fonts Product Specific Terms (June 18, 2024); Adobe HelpX "System and subscription requirements for Adobe Fonts"; Adobe Fonts licensing FAQ.
- Adobe Fonts API docs: "Authentication in the Typekit API" (`fonts.adobe.com/docs/api/auth`); Adobe Fonts developer page (`adobedocs.github.io/fonts`), checked December 26, 2026.
- `Sources/FontDesk/AdobeFontsBrowser.swift`: the Adobe Fonts window keeps the Adobe session (`WKWebsiteDataStore.default()`).
