# Changelog

[日本語版 (Japanese)](CHANGELOG.ja.md)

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
