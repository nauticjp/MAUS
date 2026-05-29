import SwiftUI
import AppKit

// MARK: - MenuBarView (ポップオーバー全体)

struct MenuBarView: View {
    @EnvironmentObject private var checker: UpdateChecker
    @Environment(\.openURL) private var openURL

    private var hasFooter: Bool {
        !checker.allApps.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            if hasFooter {
                Divider()
                footer
            }
        }
        .frame(width: 340)
        .frame(minHeight: 220)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("header.title", bundle: .main)
                    .font(.headline)
                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            // 今すぐ確認ボタン（確認中はスピナーに切り替え）
            // force: true → インメモリ Cask キャッシュを破棄して必ず再取得
            Button {
                Task { await checker.check(force: true) }
            } label: {
                Group {
                    if checker.isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13))
                    }
                }
                .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(checker.isChecking)
            .help(String(localized: "footer.checkNow"))
            .padding(.trailing, 6)

            // 設定ボタン
            Button {
                PanelPresenter.shared.show(id: "settings", title: String(localized: "menu.settings")) {
                    SettingsView()
                }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "menu.settings"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var subtitleText: String {
        if checker.isChecking {
            return String(localized: "header.subtitle.checking")
        }
        guard let date = checker.lastChecked else {
            return String(localized: "header.subtitle.checking")
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        let timeStr = fmt.string(from: date)
        if checker.updates.isEmpty {
            return String(format: String(localized: "header.subtitle.uptodate"), timeStr)
        }
        return String(format: String(localized: "header.subtitle.updates"), timeStr, checker.updates.count)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if checker.isChecking && checker.updates.isEmpty {
            loadingState
        } else if checker.updates.isEmpty {
            emptyState
        } else {
            updateList
        }
    }

    private var loadingState: some View {
        VStack(spacing: 8) {
            ProgressView()
            Text("header.subtitle.checking", bundle: .main)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 32))
                .foregroundStyle(.green)
            Text("empty.title", bundle: .main)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    /// MAUS 自身の更新（他アプリとは別にバナーで最上部に表示）
    private var selfUpdate: UpdateInfo? {
        checker.updates.first { $0.appInfo.bundleID == "com.nautic.MAUS" }
    }

    /// MAUS 自身を除いた更新リスト
    private var thirdPartyUpdates: [UpdateInfo] {
        checker.updates.filter { $0.appInfo.bundleID != "com.nautic.MAUS" }
    }

    private var updateList: some View {
        ScrollView {
            VStack(spacing: 0) {
                // MAUS 自己更新バナー（最上部に目立たせて表示）
                if let su = selfUpdate {
                    MAUSSelfUpdateBanner(update: su)
                    if !thirdPartyUpdates.isEmpty {
                        Divider()
                    }
                }
                ForEach(thirdPartyUpdates) { update in
                    UpdateRowView(update: update)
                    if update.id != thirdPartyUpdates.last?.id {
                        Divider().padding(.leading, 56)
                    }
                }
            }
        }
        .frame(minHeight: 60, maxHeight: 480)
    }

    // MARK: Footer（全アプリ一覧ボタン）

    private var footer: some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                PanelPresenter.shared.show(
                    id: "allApps",
                    title: String(localized: "alert.allApps.title"),
                    width: 1100,
                    height: 740,
                    minWidth: 800,
                    minHeight: 560
                ) { AllAppsContent(apps: checker.allApps) }
            } label: {
                Text(String(format: String(localized: "footer.allApps"), checker.allApps.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

// MARK: - AllAppsContent（NSPanel 内コンテンツ）

struct AllAppsContent: View {
    let apps: [AppEntry]
    @State private var filter: AppListFilter = .all

    private var filtered: [AppEntry] {
        switch filter {
        case .all:         return apps
        case .updates:     return apps.filter { $0.hasUpdate }
        case .selfManaged: return apps.filter { $0.coverage == .selfManaged }
        case .unsupported: return apps.filter { $0.coverage == .unsupported }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // フィルターバー
            HStack {
                Picker("", selection: $filter) {
                    ForEach(AppListFilter.allCases, id: \.self) { f in
                        Text(f.label).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Spacer()

                Text("\(filtered.count) / \(apps.count)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            if filtered.isEmpty {
                Text("該当なし")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    // 800px(minWidth)→2列, 1100px(default)→3列
                    // adaptive(minimum:340): 利用可能幅/(340+12gap) で列数が決まる
                    //   768px(800-32padding): floor(768/352)=2列 ✓
                    //  1068px(1100-32padding): floor(1068/352)=3列 ✓
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 340, maximum: .infinity), spacing: 12)],
                        spacing: 10
                    ) {
                        ForEach(filtered) { entry in
                            AllAppCard(entry: entry)
                        }
                    }
                    .padding(16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            HStack {
                Text(String(format: String(localized: "footer.allApps"), apps.count))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(String(localized: "alert.ok")) {
                    NSApplication.shared.keyWindow?.close()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }
}

enum AppListFilter: CaseIterable {
    case all, updates, selfManaged, unsupported

    var label: String {
        switch self {
        case .all:         return String(localized: "filter.all")
        case .updates:     return String(localized: "filter.updates")
        case .selfManaged: return String(localized: "filter.selfManaged")
        case .unsupported: return String(localized: "filter.unsupported")
        }
    }
}

// MARK: - AllAppCard（グリッド表示用カード・横並び1行レイアウト）

struct AllAppCard: View {
    let entry: AppEntry
    @Environment(\.openURL) private var openURL
    @AppStorage("showReleaseNotesButton") private var showReleaseNotesButton = true
    @State private var badgeHovered = false

    var body: some View {
        HStack(spacing: 10) {
            // アプリアイコン ＋ 名前（クリックでアプリを起動）
            Button {
                NSWorkspace.shared.open(entry.app.path)
            } label: {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: entry.app.path.path))
                        .resizable()
                        .frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    // 名前 + バージョン（伸縮可能）
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.app.name)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                            .foregroundStyle(.primary)

                        if let update = entry.update {
                            HStack(spacing: 4) {
                                Text(entry.app.version)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "arrow.right")
                                    .imageScale(.small)
                                    .foregroundStyle(.orange)
                                Text(update.latestVersion)
                                    .foregroundStyle(.orange)
                                    .fontWeight(.medium)
                            }
                            .font(.system(size: 10))
                            .lineLimit(1)
                        } else {
                            Text(entry.app.version)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help(String(localized: "card.open.help"))

            // 右側：バッジ ＋ リリースノートボタン
            HStack(spacing: 6) {
                cardStatusBadge
                if showReleaseNotesButton, let url = entry.releaseNotesURL {
                    Button { openLocalizedURL(url) } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(String(localized: "row.releaseNotes.help"))
                }
                if let url = entry.metadataURL {
                    Button { openURL(url) } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(String(localized: "row.metadata.help"))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        )
    }

    private func openLocalizedURL(_ url: URL) {
        Task {
            let target = await url.localizedIfAvailable()
            await MainActor.run { openURL(target) }
        }
    }

    // MARK: - Badge（AllAppRow と同じロジック）

    @ViewBuilder
    private var cardStatusBadge: some View {
        HStack(spacing: 4) {
            if !entry.hasUpdate && entry.coverage != .unsupported {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
                    .help(String(localized: "badge.upToDate"))
            }
            if cardShouldShowBadge {
                if let action = cardBadgeAction {
                    Button(action: action) { cardBadgeShape }
                        .buttonStyle(.plain)
                        .help(cardBadgeHelpText)
                        .onHover { h in
                            badgeHovered = h
                            if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                        }
                } else {
                    cardBadgeShape
                }
            }
        }
    }

    private var cardShouldShowBadge: Bool {
        if entry.app.isMAS           { return true }
        if entry.coverage == .selfManaged  { return true }
        if entry.coverage == .unsupported  { return true }
        return entry.hasUpdate
    }

    private var cardBadgeShape: some View {
        Text(cardBadgeLabel)
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(cardBadgeColor.opacity(badgeHovered ? 0.28 : 0.15))
            .foregroundStyle(cardBadgeColor)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var cardBadgeLabel: String {
        if entry.app.isMAS { return String(localized: "source.appStore") }
        switch entry.coverage {
        case .monitored:   return String(localized: "badge.updateAvailable")
        case .selfManaged: return AllAppRow.updaterName(for: entry.app.bundleID)
        case .unsupported: return String(localized: "badge.unsupported")
        }
    }

    private var cardBadgeColor: Color {
        if entry.app.isMAS { return .blue }
        switch entry.coverage {
        case .monitored:   return .orange
        case .selfManaged: return entry.hasUpdate ? .orange : .indigo
        case .unsupported: return .gray
        }
    }

    private var cardBadgeAction: (() -> Void)? {
        if entry.app.isMAS {
            return {
                if let url = URL(string: "macappstore://showUpdatesPage") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        if entry.coverage == .selfManaged {
            return AllAppRow.updaterAction(for: entry.app.bundleID)
        }
        return nil
    }

    private var cardBadgeHelpText: String {
        if entry.app.isMAS { return String(localized: "badge.appStore.help") }
        if entry.coverage == .selfManaged {
            let name = AllAppRow.updaterName(for: entry.app.bundleID)
            return String(format: String(localized: "badge.selfManaged.help"), name)
        }
        return ""
    }
}

// MARK: - AllAppRow

struct AllAppRow: View {
    let entry: AppEntry
    @Environment(\.openURL) private var openURL
    @AppStorage("showReleaseNotesButton") private var showReleaseNotesButton = true
    @State private var badgeHovered = false

    var body: some View {
        HStack(spacing: 12) {
            // アプリアイコン ＋ 名前（クリックでアプリを起動）
            Button {
                NSWorkspace.shared.open(entry.app.path)
            } label: {
                HStack(spacing: 12) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: entry.app.path.path))
                        .resizable()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                    // 名前 + バージョン
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.app.name)
                            .font(.system(size: 14, weight: .medium))
                            .lineLimit(1)
                            .foregroundStyle(.primary)

                        if let update = entry.update {
                            HStack(spacing: 5) {
                                Text(entry.app.version)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "arrow.right")
                                    .imageScale(.small)
                                    .foregroundStyle(.orange)
                                Text(update.latestVersion)
                                    .foregroundStyle(.orange)
                                    .fontWeight(.medium)
                            }
                            .font(.system(size: 11))
                        } else {
                            Text(entry.app.version)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help(String(localized: "card.open.help"))

            Spacer(minLength: 8)

            // ステータスバッジ（クリック可能なものはポインター付き）
            statusBadge

            // リリースノート / ホームページボタン
            if showReleaseNotesButton, let url = entry.releaseNotesURL {
                Button {
                    openLocalizedURL(url)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .controlSize(.regular)
                .buttonStyle(.bordered)
                .help(String(localized: "row.releaseNotes.help"))
            }

            // Metadata（formulae.brew.sh/cask/{token}）
            if let url = entry.metadataURL {
                Button {
                    openURL(url)
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .controlSize(.regular)
                .buttonStyle(.bordered)
                .help(String(localized: "row.metadata.help"))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
    }

    private func openLocalizedURL(_ url: URL) {
        Task {
            let target = await url.localizedIfAvailable()
            await MainActor.run { openURL(target) }
        }
    }

    // MARK: - Badge

    @ViewBuilder
    private var statusBadge: some View {
        HStack(spacing: 4) {
            // 更新なし → チェックマーク（未対応アプリ以外のすべてに表示）
            if !entry.hasUpdate && entry.coverage != .unsupported {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.green)
                    .help(String(localized: "badge.upToDate"))
            }

            // バッジ本体（監視済みで更新なしの場合のみ非表示 — チェックマークで十分）
            if shouldShowBadge {
                if let action = badgeAction {
                    Button(action: action) {
                        badgeShape
                    }
                    .buttonStyle(.plain)
                    .help(badgeHelpText)
                    .onHover { h in
                        badgeHovered = h
                        if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                    }
                } else {
                    badgeShape
                }
            }
        }
    }

    /// バッジを表示するか判定
    /// - MAS / 独自管理 / 未対応 は常に表示（クリックアクションや識別が必要）
    /// - 監視済みで更新なし → チェックマークのみで十分なので非表示
    private var shouldShowBadge: Bool {
        if entry.app.isMAS            { return true }
        if entry.coverage == .selfManaged  { return true }
        if entry.coverage == .unsupported  { return true }
        return entry.hasUpdate   // monitored: 更新ありのときだけ表示
    }

    private var badgeShape: some View {
        Text(badgeLabel)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(badgeColor.opacity(badgeHovered ? 0.28 : 0.15))
            .foregroundStyle(badgeColor)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    // MARK: - Badge label / color

    /// バッジに表示するラベル
    private var badgeLabel: String {
        if entry.app.isMAS { return String(localized: "source.appStore") }
        switch entry.coverage {
        case .monitored:
            return String(localized: "badge.updateAvailable")   // hasUpdate のときだけ表示される
        case .selfManaged:
            return Self.updaterName(for: entry.app.bundleID)
        case .unsupported:
            return String(localized: "badge.unsupported")
        }
    }

    /// バッジの色
    private var badgeColor: Color {
        if entry.app.isMAS { return .blue }
        switch entry.coverage {
        case .monitored:
            return .orange   // このバッジは hasUpdate のときのみ表示
        case .selfManaged:
            return entry.hasUpdate ? .orange : .indigo
        case .unsupported:
            return .gray
        }
    }

    // MARK: - Badge action

    /// クリック時のアクション（nil = クリック不可）
    private var badgeAction: (() -> Void)? {
        if entry.app.isMAS {
            // Mac App Store の「アップデート」タブを開く
            return {
                if let url = URL(string: "macappstore://showUpdatesPage") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        if entry.coverage == .selfManaged {
            return Self.updaterAction(for: entry.app.bundleID)
        }
        return nil
    }

    /// バッジのツールチップ
    private var badgeHelpText: String {
        if entry.app.isMAS { return String(localized: "badge.appStore.help") }
        if entry.coverage == .selfManaged {
            let name = Self.updaterName(for: entry.app.bundleID)
            return String(format: String(localized: "badge.selfManaged.help"), name)
        }
        return ""
    }

    // MARK: - Updater database

    /// バンドル ID プレフィックスからアップデーターの表示名を返す
    static func updaterName(for bundleID: String) -> String {
        for (prefix, name, _) in updaterDatabase {
            if bundleID.hasPrefix(prefix) { return name }
        }
        return String(localized: "badge.selfManaged")
    }

    /// バンドル ID プレフィックスからアップデーターを起動するアクションを返す
    static func updaterAction(for bundleID: String) -> (() -> Void)? {
        for (prefix, _, paths) in updaterDatabase {
            guard bundleID.hasPrefix(prefix) else { continue }
            return {
                for p in paths {
                    let expanded = p.hasPrefix("~/")
                        ? NSHomeDirectory() + p.dropFirst()
                        : p
                    let url = URL(fileURLWithPath: expanded)
                    if FileManager.default.fileExists(atPath: expanded) {
                        NSWorkspace.shared.open(url)
                        return
                    }
                }
            }
        }
        return nil
    }

    /// (bundleID プレフィックス, 表示名, 起動パス候補リスト) のデータベース
    /// 複数パスは前から順に探索して最初に存在したものを起動する。
    private static let updaterDatabase: [(String, String, [String])] = [
        (
            "com.microsoft.",
            "Microsoft AutoUpdate",
            [
                "/Library/Application Support/Microsoft/MAU2.0/Microsoft AutoUpdate.app",
                "~/Library/Application Support/Microsoft/MAU2.0/Microsoft AutoUpdate.app",
            ]
        ),
        (
            "com.adobe.",
            "Adobe CC",
            [
                "/Applications/Utilities/Adobe Creative Cloud/ACC/Creative Cloud.app",
                "/Applications/Adobe Creative Cloud/ACC/Creative Cloud.app",
                "~/Applications/Adobe Creative Cloud/ACC/Creative Cloud.app",
            ]
        ),
        (
            "com.jetbrains.",
            "JetBrains Toolbox",
            [
                "~/Applications/JetBrains Toolbox.app",
                "/Applications/JetBrains Toolbox.app",
            ]
        ),
        (
            "com.docker.",
            "Docker",
            [
                "/Applications/Docker.app",
            ]
        ),
        (
            "com.fujitsu.pfu.",
            "ScanSnap Home",
            [
                "/Applications/ScanSnap Home/ScanSnap Home.app",
                "~/Applications/ScanSnap Home/ScanSnap Home.app",
            ]
        ),
    ]
}

// MARK: - MAUSSelfUpdateBanner

/// MAUS 自身に更新がある場合に最上部に表示するバナー
struct MAUSSelfUpdateBanner: View {
    let update: UpdateInfo
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 12) {
            // MAUS アイコン
            Image(nsImage: NSWorkspace.shared.icon(forFile: update.appInfo.path.path))
                .resizable()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text("MAUS")
                        .font(.system(size: 13, weight: .semibold))
                    Text(String(localized: "selfUpdate.label"))
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                HStack(spacing: 4) {
                    Text(update.currentVersion)
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.right")
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                    Text(update.latestVersion)
                        .foregroundStyle(.primary)
                        .fontWeight(.medium)
                }
                .font(.caption)
            }

            Spacer(minLength: 8)

            // GitHub Releases ページを開く
            if let url = update.releaseNotesURL {
                Button(String(localized: "selfUpdate.download")) {
                    openURL(url)
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.07))
    }
}

// MARK: - UpdateRowView

struct UpdateRowView: View {
    let update: UpdateInfo
    @Environment(\.openURL)    private var openURL
    @EnvironmentObject         private var checker: UpdateChecker

    var body: some View {
        HStack(spacing: 12) {
            appIcon
            info
            Spacer(minLength: 8)
            openButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var appIcon: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: update.appInfo.path.path))
            .resizable()
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onTapGesture { NSWorkspace.shared.open(update.appInfo.path) }
            .help(String(localized: "card.open.help"))
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(update.appName)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(.primary)

            HStack(spacing: 4) {
                Text(update.currentVersion)
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                Text(update.latestVersion)
                    .foregroundStyle(.primary)
            }
            .font(.caption)

            sourceBadge
        }
        .onTapGesture { NSWorkspace.shared.open(update.appInfo.path) }
        .help(String(localized: "card.open.help"))
        .contentShape(Rectangle())
    }

    private var sourceBadge: some View {
        let key: String
        switch update.source {
        case .appStore:            key = "source.appStore"
        case .sparkle:             key = "source.sparkle"
        case .homebrewCask:        key = "source.homebrewCask"
        case .website:             key = "source.website"
        case .microsoftAutoUpdate: key = "source.microsoftAutoUpdate"
        }
        return Text(String(localized: String.LocalizationValue(key)))
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(badgeColor.opacity(0.15))
            .foregroundStyle(badgeColor)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var badgeColor: Color {
        switch update.source {
        case .appStore:            return .blue
        case .sparkle:             return .green
        case .homebrewCask:        return .orange
        case .website:             return .purple
        case .microsoftAutoUpdate: return .cyan
        }
    }

    @AppStorage("showReleaseNotesButton") private var showReleaseNotesButton = true
    @AppStorage("showSnoozeButton")       private var showSnoozeButton       = true

    @ViewBuilder
    private var openButton: some View {
        HStack(spacing: 4) {
            // 開くボタン（fixedSize で「開く」が「…」に切れるのを防ぐ）
            Button(String(localized: "row.open")) {
                handleOpen()
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
            .fixedSize()

            // リリースノートボタン（URL がある場合のみ表示）
            if showReleaseNotesButton, let notesURL = update.releaseNotesURL {
                Button {
                    openLocalizedURL(notesURL)
                } label: {
                    Image(systemName: "exclamationmark.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help(String(localized: "row.releaseNotes.help"))
            }

            // スヌーズ（サブメニューで期間を選択）
            if showSnoozeButton {
                Menu {
                    Button(String(localized: "row.defer.1day")) {
                        checker.snooze(bundleID: update.appInfo.bundleID, hours: 24)
                    }
                    Button(String(localized: "row.defer.1week")) {
                        checker.snooze(bundleID: update.appInfo.bundleID, hours: 168)
                    }
                } label: {
                    Image(systemName: "clock")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .controlSize(.small)
                .menuStyle(.borderedButton)
                .fixedSize()
                .help(String(localized: "row.defer.help"))
            }
        }
    }

    private func handleOpen() {
        switch update.source {
        case .appStore:
            if let url = update.downloadURL { openURL(url) }
        case .sparkle:
            NSWorkspace.shared.open(update.appInfo.path)
        case .homebrewCask:
            openWithUpdater()
        case .website:
            if let url = update.downloadURL { openURL(url) }
        case .microsoftAutoUpdate:
            // Microsoft AutoUpdate を起動してアップデートを適用する
            if let action = AllAppRow.updaterAction(for: update.appInfo.bundleID) {
                action()
            } else if let url = update.downloadURL {
                openURL(url)
            }
        }
    }

    private func openWithUpdater() {
        // updaterDatabase を使ってアップデーターを起動（AllAppRow と同じロジック）
        if let action = AllAppRow.updaterAction(for: update.appInfo.bundleID) {
            action()
            return
        }
        // フォールバック: アプリ本体を開く
        NSWorkspace.shared.open(update.appInfo.path)
    }

    private func openLocalizedURL(_ url: URL) {
        Task {
            let target = await url.localizedIfAvailable()
            await MainActor.run { openURL(target) }
        }
    }
}

// MARK: - URL Localization Helper

private extension URL {
    /// URLに英語ロケールパスが含まれていれば、現在の言語に置き換えたURLを試みる。
    /// 候補が到達可能な場合はそちらを返し、そうでなければ元のURLを返す。
    func localizedIfAvailable() async -> URL {
        guard let langCode = Locale.current.language.languageCode?.identifier,
              langCode != "en" else { return self }

        let urlString = self.absoluteString
        // よくある英語ロケールのパスパターン → 現在の言語コードに置き換える
        let substitutions: [(String, String)] = [
            ("/en/",    "/\(langCode)/"),
            ("/en-US/", "/\(langCode)/"),
            ("/en_US/", "/\(langCode)/"),
            ("/en-us/", "/\(langCode)/"),
        ]

        for (from, to) in substitutions {
            guard urlString.contains(from),
                  let candidate = URL(string: urlString.replacingOccurrences(of: from, with: to))
            else { continue }

            if await candidate.isReachable() { return candidate }
        }
        return self
    }

    private func isReachable() async -> Bool {
        var request = URLRequest(url: self)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 3
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return false }
        return (200..<400).contains(http.statusCode)
    }
}

// MARK: - MenuBarLabel

struct MenuBarLabel: View {
    let updateCount: Int
    let isChecking: Bool

    var body: some View {
        HStack(spacing: 1) {
            Image(systemName: iconName)
            if updateCount > 0 {
                Text("\(updateCount)")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
            }
        }
        .foregroundStyle(updateCount > 0 ? Color.accentColor : Color.primary)
    }

    private var iconName: String {
        if isChecking      { return "arrow.triangle.2.circlepath" }
        if updateCount > 0 { return "arrow.up.circle.fill" }
        return "checkmark.circle"
    }
}
