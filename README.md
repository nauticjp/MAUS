# MAUS — Mac App Update Supporter

A macOS menu bar utility that automatically checks for updates across all your installed apps.

[日本語版はこちら](README.ja.md)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/en/notification.png" width="460" alt="System notification when an update is found">
  &nbsp;&nbsp;
  <img src="docs/screenshots/en/popover.png" width="460" alt="Menu bar popover showing available updates">
</p>

<p align="center">
  <img src="docs/screenshots/en/all-apps.png" width="700" alt="All Apps window showing 110 installed apps with tracking badges">
</p>

<p align="center">
  <img src="docs/screenshots/en/settings-general.png" width="340" alt="Settings — General">
  &nbsp;&nbsp;
  <img src="docs/screenshots/en/settings-advanced.png" width="340" alt="Settings — Advanced">
</p>

---

## Features

### Update Detection Methods

| Method | Target Apps |
|--------|-------------|
| **Mac App Store** | Apps with a MAS receipt |
| **Sparkle** | Apps with `SUFeedURL` / `SUUpdateURL` in their `Info.plist` |
| **Homebrew Cask** | Apps registered in Homebrew Cask (cross-referenced with GitHub Releases to suppress false positives) |
| **GitHub Releases** | Electron apps not in Cask (e.g. GitHub Desktop) |
| **Web Check** | Apps unsupported by Cask or Sparkle (e.g. DaVinci Resolve, dspMixFx UR-C) |
| **iTunes Lookup** | Apps available on the App Store but without a MAS receipt (e.g. GoPro Webcam) |

### Coverage Display

The All Apps window shows a badge for each app indicating its tracking status.

| Badge | Meaning |
|-------|---------|
| ✅ Checkmark | Tracked and up to date |
| 🟠 Update Available | A newer version has been detected |
| 🔵 App Store | Managed via Mac App Store |
| 🟣 Updater Name | Managed by a dedicated updater (MAU / Adobe CC / JetBrains Toolbox, etc.) |
| ⬜ Unsupported | No tracking method found |

### Smart Filtering

Irrelevant apps are automatically excluded from the list.

- **Companion app filtering** — Hides bundled utilities that ship alongside a main app (e.g. ScanSnap Online Update, Adobe Distiller, Blackmagic Design utilities)
- **Web app filtering** — Excludes Chrome / Edge PWAs and Google Drive shortcuts (Docs, Sheets, Slides, etc.)
- **Silent auto-updater filtering** — Apps like Dropbox that maintain themselves transparently in the background are skipped to avoid false notifications

### Other Features

- Menu bar icon, badge, and system notification when updates are found
- Snooze individual updates for **1 day or 1 week**
- Configurable check interval, notifications, and custom updater prefixes via the Settings panel
- Localized in Japanese, English, German, Spanish, French, and Simplified Chinese

---

## Requirements

- macOS 14 Sonoma or later
- Apple Silicon and Intel both supported

---

## Installation

1. Download the latest `MAUS-1.0.dmg` from [Releases](https://github.com/nauticjp/MAUS/releases/latest)
2. Open the DMG and drag `MAUS.app` to your `/Applications` folder
3. Launch `MAUS.app` — the icon will appear in your menu bar

> **Gatekeeper warning on first launch:**
> Right-click `MAUS.app` → select **Open**, then click **Open** in the dialog.
> On subsequent launches it will open normally.

---

## Usage

### Menu Bar Popover

| Action | Description |
|--------|-------------|
| Click icon | Show the updates popover |
| ↻ button | Check for updates now |
| ⚙ button | Open Settings |
| **Open** button | Launch the app (or its dedicated updater for Homebrew-managed apps) |
| 🕐 button | Snooze that update for 1 day or 1 week |
| ↗ button | Open release notes in browser |

### All Apps Window

Opened from the link at the bottom of the popover. Displays all scanned apps in a grid.

| Filter Tab | Shows |
|------------|-------|
| All | Every scanned app |
| Updates | Only apps with available updates |
| Unsupported | Only apps with no tracking method found |

---

## Dedicated Updater Support

The following app families are tracked via Cask / GitHub Releases. Clicking **Open** launches their dedicated updater rather than the app itself.

| Updater | Managed Apps |
|---------|--------------|
| Microsoft AutoUpdate | Office, Teams, OneDrive, etc. |
| Adobe Creative Cloud | Photoshop, Illustrator, Premiere, etc. |
| JetBrains Toolbox | IntelliJ, PyCharm, WebStorm, etc. |
| Docker | Docker Desktop |
| ScanSnap Home | ScanSnap drivers and utilities |

You can add custom bundle ID prefixes in the Settings panel to treat additional apps the same way.

> **Apps with version comparison skipped:** Apps like Dropbox that maintain themselves transparently (via a background auto-updater) have version comparison disabled entirely, so beta versions appearing in Cask won't trigger false notifications.

---

## Feedback

Found a bug or have a feature request? Please [open an issue](https://github.com/nauticjp/MAUS/issues/new/choose) — feedback is welcome.

---

## License

[MIT License + Commons Clause](LICENSE)

You are free to view, use, and modify the source code for personal use. However, **selling or distributing a product or service that substantially derives its value from this software is not permitted**.
