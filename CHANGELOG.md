# Changelog

[日本語版 (Japanese)](CHANGELOG.ja.md)

## v1.1.2

### Fixes
- Fixed Microsoft Office / Teams staying flagged as "update available" after they were already updated. The Microsoft AutoUpdate manifest is now the sole source of truth for these apps; the Homebrew cask fallback (which compared the short version against the cask's build-style version and always reported an update) has been removed.

## v1.1.1

### Improvements
- When an app matches a Homebrew Cask, treat the cask version as the authoritative latest and no longer consult the app's own Sparkle feed (which can advertise newer beta / pre-release builds). Sparkle is now used only for apps without a cask.
- Use GitHub Releases only to lower the reported version when the cask is ahead of the actual release (never to raise it above the cask).
- Detect Microsoft Office (Word / Excel / PowerPoint / Outlook / OneNote) and Teams updates directly from the Microsoft AutoUpdate manifest, so updates appear immediately instead of waiting for the Homebrew cask to catch up (compared against the app's build number).
- Detect Adobe Acrobat / Acrobat Reader updates from Adobe's public ARM version manifest (other Creative Cloud apps remain self-managed, as Adobe provides no public manifest for them).

### Fixes
- Fixed BetterDisplay being flagged for a beta version (4.4.0) from its Sparkle feed when the stable cask version is 4.3.4

## v1.1.0

### Improvements
- Greatly improved Homebrew Cask matching
  - Extract bundle IDs from artifacts (quit / signal / pkgutil / launchctl) for matching
  - Also index the cask's `.app` name to handle naming variations
  - Prefer the plain token (e.g. `parallels`) over pinned versions (e.g. `parallels@20`)
- Better Sparkle support
  - Resolve the appcast version with fallbacks: enclosure attribute → item child element → title
  - Fall back to Cask comparison when Sparkle returns no update
- More robust version comparison
  - Correctly parse versions with build metadata such as `0.4.13+1`
  - Detect whether the cask tracks the short or build version and compare accordingly (fixes false positives like Sonos)
- Added an ⓘ link to the formulae.brew.sh Cask metadata page
- Improved GitHub Releases tag parsing (supports the `release-3.4.13` format)
- Aligned the Cask cache lifetime with the check interval, and excluded `latest` / pre-release versions to prevent false detections

### Fixes
- Fixed apps not being detected, including Google Chrome / LM Studio / Parallels Desktop / Microsoft Office
- Fixed Sonos being incorrectly flagged as having an update due to a version/build scheme mismatch

## v1.0.0
- Initial release
