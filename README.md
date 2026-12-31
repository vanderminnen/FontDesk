# FontDesk

FontDesk is a font manager for macOS. It shows the fonts on your Mac and helps you organize, preview, activate, and convert them. FontDesk runs on your Mac. It has no account and no cloud service.

## Features

- **Font library:** My Fonts, all-users fonts, macOS system fonts, Adobe Fonts, and fonts in the FontDesk Inactive Fonts folder.
- **Font sets:** group fonts, drag fonts from the list onto a set in the sidebar to add them, and activate or deactivate a set. Deactivating a set turns off its fonts from My Fonts and keeps their files in the FontDesk Inactive Fonts folder. Activating the set turns them on again. macOS, all-users and Adobe fonts stay as they are.
- **Preview pane and preview window:** try your text in each font before you install it.
- **Font folders and servers:** add local folders and network servers, and save server logins in the macOS Keychain.
- **Adobe Fonts:** sign in to fonts.adobe.com in a FontDesk pop-up window and choose Add family on a font. FontDesk keeps your Adobe session, so you stay signed in next time. The window shows a note when you are signed out of Adobe or still signing in. Sign in with your Adobe ID in the pop-up; sign-in buttons that open Google, Apple, Facebook or Microsoft in your browser do not sign FontDesk in. The Creative Cloud desktop app installs the font on your Mac, and FontDesk shows it as an active Adobe font. Use Open Creative Cloud in the window to open the Creative Cloud desktop app and turn Adobe fonts on or off. No separate web browser is needed. A FontDesk style sheet makes Adobe Fonts pages look like FontDesk; use the FontDesk Style switch in the window to turn it on or off. Adobe sign-in pages are never changed.
- **Google Fonts:** search fonts.google.com in the app and install fonts into My Fonts or straight into a font set. No account or API key is needed.
- **Find font from image:** upload a picture of text and get a list of fonts that look like it. Each match shows a sample, the font type (free or commercial), where to get it, and if the font is on this Mac. You can open an installed match in FontDesk, or search the match name in the Google Fonts or Adobe Fonts window. This feature uses the WhatFontIs.com font finder and needs a free WhatFontIs API key (200 checks a day). FontDesk keeps the key in the macOS Keychain.
- **Font packaging:** copy a font set into one folder with a Font List.txt report. The report lists the packaged fonts and the Adobe Fonts that need activation in Creative Cloud with a valid, paid Adobe account.
- **Font conversion:** convert one font, many fonts, or a whole font set with FontForge. Output formats: TTF, OTF, WOFF, WOFF2, Type 1 (PFB, PFM, AFM), PFB, PFA, PFM, AFM, and SVG.
- **Update check:** FontDesk checks GitHub for a newer version. Use FontDesk > Check for Updates… or the Update Available button in the toolbar.

## Requirements

- macOS 14 or later
- Intel Mac, or Apple silicon Mac. On Apple silicon, font conversion needs Rosetta 2, because the FontForge helper is an Intel app.
- Adobe Fonts need the Adobe Creative Cloud desktop app and an Adobe account with Adobe Fonts
- Find font from image needs a free WhatFontIs.com account and API key
- Find font from image sends the picture to WhatFontIs.com. Font matching by [WhatFontIs.com](https://www.whatfontis.com/).

## Install

1. Open the [Releases page](https://github.com/vanderminnen/FontDesk/releases).
2. Download [FontDesk-1.0.dmg](https://github.com/vanderminnen/FontDesk/releases/download/v1.0/FontDesk-1.0.dmg).
3. Optional: check the download. In Terminal, run `shasum -a 256 FontDesk-1.0.dmg` and compare the result with the `FontDesk-1.0.dmg.sha256` file on the release page.
4. Open the disk image.
5. Drag FontDesk into the Applications folder.
6. Open FontDesk.

FontDesk is not notarized by Apple. If macOS blocks FontDesk:

1. Open System Settings > Privacy & Security.
2. Click "Open Anyway".
3. Click "Open Anyway" again and type your password if asked.

## Build from source

You need macOS 14 or later and the Swift command-line tools.

```bash
bash scripts/build-dmg.sh
```

This script downloads FontForge 2025-10-09 into `Resources/FontForge.app`, builds `FontDesk.app`, and writes `FontDesk-1.0.dmg` in the project folder. The app runs on Intel and Apple silicon Macs. On an Apple silicon Mac, font conversion needs Rosetta 2, because the FontForge helper is an Intel app.

```bash
bash scripts/build-app.sh
```

This script builds only `FontDesk.app`. It downloads FontForge first when `Resources/FontForge.app` is missing.

The app icon (`Resources/AppIcon.icns`) is optional. The build uses it when the file is there.

## Files

- `Sources/FontDesk/`: Swift source code.
- `Resources/`: app information and FontForge license texts.
- `scripts/`: build scripts.

## Font conversion and FontForge

FontDesk uses FontForge 20251009 for font conversion. FontForge is free software under the GNU General Public License, version 3 or later. FontForge is Copyright (c) 2000-2025 by its contributors. See https://github.com/fontforge/fontforge for the source code. The app includes the license text in `FontDesk.app/Contents/Resources/FontForge-COPYING.txt`.

FontDesk converts only fonts that you own or may use: fonts in My Fonts (`~/Library/Fonts`), fonts in the FontDesk Inactive Fonts folder, fonts in folders you add, and files you pick. It does not convert macOS system fonts, all-users fonts, or Adobe Fonts.

## Build scripts and FontForge

`scripts/fetch-fontforge.sh` downloads the official FontForge 2025-10-09 disk image from the FontForge GitHub releases and checks its SHA-256 sum. The FontForge app is not stored in this repository.
