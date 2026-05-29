import Foundation
import AppKit

// MARK: - AppInfo

struct AppInfo: Identifiable, Hashable, Sendable {
    let id = UUID()
    let name: String
    let path: URL
    let bundleID: String
    let version: String
    let buildNumber: String
    let sparkleURL: URL?
    let isMAS: Bool
    let isElectron: Bool

    func hash(into hasher: inout Hasher) { hasher.combine(bundleID) }
    static func == (lhs: AppInfo, rhs: AppInfo) -> Bool { lhs.bundleID == rhs.bundleID }
}

// MARK: - UpdateSource

enum UpdateSource: String, Sendable {
    case appStore            = "App Store"
    case sparkle             = "Sparkle"
    case homebrewCask        = "Homebrew Cask"
    case website             = "Web"
    case microsoftAutoUpdate = "Microsoft AutoUpdate"
}

// MARK: - UpdateInfo

struct UpdateInfo: Identifiable, Sendable {
    let id = UUID()
    let appInfo: AppInfo
    let latestVersion: String
    let source: UpdateSource
    let downloadURL: URL?
    let releaseNotesURL: URL?   // リリースノートページ（GitHub / App Store / Sparkle appcast）

    var appName: String        { appInfo.name }
    var currentVersion: String { appInfo.version }
}

// MARK: - AppEntry

/// スキャンしたアプリ 1件分のスナップショット（監視状況 + 更新情報）
struct AppEntry: Identifiable, Sendable {
    let id = UUID()
    let app: AppInfo
    let update: UpdateInfo?         // nil = 更新なし / 更新検知不能
    let coverage: CoverageKind
    let homepageURL: URL?
    let metadataURL: URL?           // formulae.brew.sh/cask/{token}（Cask 追跡アプリのみ）

    var hasUpdate: Bool { update != nil }

    /// アプリの監視カバレッジ
    enum CoverageKind: Sendable, Equatable {
        case monitored    // Cask / Sparkle / MAS / Web / Electron / DevMate で追跡中
        case selfManaged  // 独自アップデーター（Microsoft AutoUpdate, Creative Cloud 等）
        case unsupported  // 追跡不能
    }

    /// リリースノートとして開くべき URL（更新情報 > homepage の優先順）
    var releaseNotesURL: URL? { update?.releaseNotesURL ?? homepageURL }
}
