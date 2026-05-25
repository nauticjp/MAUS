import Foundation
import Combine
import UserNotifications

// MARK: - UpdateChecker

@MainActor
final class UpdateChecker: ObservableObject {
    @Published var updates:   [UpdateInfo] = []   // 更新が検知されたアプリ（スヌーズ除く）
    @Published var allApps:   [AppEntry]   = []   // スキャンした全アプリ（監視状況付き）
    @Published var isChecking = false
    @Published var lastChecked: Date?

    nonisolated(unsafe) private var timer: Timer?
    nonisolated(unsafe) private var settingsObserver: NSObjectProtocol?

    private var checkIntervalHours: Int {
        let h = UserDefaults.standard.integer(forKey: "checkIntervalHours")
        return h > 0 ? h : 3
    }
    private var notificationsEnabled: Bool {
        let val = UserDefaults.standard.object(forKey: "notificationsEnabled")
        return val == nil ? true : UserDefaults.standard.bool(forKey: "notificationsEnabled")
    }

    init() {
        Task { await requestNotificationPermission() }
        startAutoCheck()
        // 設定変更でタイマーを再起動
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .settingsDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.restartTimer() }
        }
    }

    // MARK: - Scheduling

    func startAutoCheck() {
        Task { await check() }
        restartTimer()
    }

    private func restartTimer() {
        timer?.invalidate()
        let interval = TimeInterval(checkIntervalHours * 3_600)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { await self?.check() }
        }
    }

    // MARK: - Main check loop

    func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        await CaskIndex.shared.loadIfNeeded()

        let apps = Self.filterCompanions(Self.filterWebApps(AppScanner.scan()))

        let results = await withTaskGroup(
            of: CheckResult.self,
            returning: [CheckResult].self
        ) { group in
            for app in apps {
                group.addTask { await Self.checkOne(app: app) }
            }
            var out: [CheckResult] = []
            for await r in group { out.append(r) }
            return out
        }

        // CheckResult → AppEntry に変換して統合リストを構築
        allApps = results.map { r in
            let coverage: AppEntry.CoverageKind =
                r.app.isMAS    ? .monitored  :   // MAS は selfManaged プレフィックスより優先
                r.selfManaged  ? .selfManaged :
                r.covered      ? .monitored  :
                                 .unsupported
            return AppEntry(
                app:        r.app,
                update:     r.update,
                coverage:   coverage,
                homepageURL: r.homepageURL
            )
        }
        .sorted { $0.app.name < $1.app.name }

        updates = allApps
            .compactMap(\.update)
            .filter { !isSnoozed(bundleID: $0.appInfo.bundleID) }
            .sorted { $0.appName < $1.appName }
        lastChecked = Date()

        if !updates.isEmpty && notificationsEnabled {
            await sendNotification(updates: updates)
        }
    }

    // MARK: - Snooze

    private static let snoozedKey = "snoozedUpdates"

    /// bundleID を 24 時間スヌーズし、現在の更新リストからも即座に除去する
    func snooze(bundleID: String, hours: Int = 24) {
        var raw = (UserDefaults.standard.dictionary(forKey: Self.snoozedKey) as? [String: Double]) ?? [:]
        raw[bundleID] = Date().addingTimeInterval(TimeInterval(hours * 3600)).timeIntervalSince1970
        UserDefaults.standard.set(raw, forKey: Self.snoozedKey)
        // メイン更新リストからだけ除去（allApps は実態なので保持）
        updates.removeAll { $0.appInfo.bundleID == bundleID }
    }

    private func isSnoozed(bundleID: String) -> Bool {
        guard
            let raw    = UserDefaults.standard.dictionary(forKey: Self.snoozedKey) as? [String: Double],
            let expiry = raw[bundleID]
        else { return false }
        return Date().timeIntervalSince1970 < expiry
    }

    // MARK: - Per-app check

    // MARK: - Web check configs

    /// URL を fetch → 正規表現でバージョンを抽出する汎用チェック設定
    struct WebCheckConfig: Sendable {
        let bundleID:        String
        let url:             String
        let versionRegex:    String   // キャプチャグループ 1 = バージョン文字列
        let homepageURL:     URL?
        let releaseNotesURL: URL?
    }

    /// 組み込みの Web チェック設定（Homebrew Cask 未登録 / Sparkle 非対応のアプリ）
    static let builtinWebChecks: [WebCheckConfig] = [
        // DaVinci Resolve: Homebrew Cask 未登録・Sparkle なし
        // Blackmagic Design の downloads JSON API から安定版バージョンを抽出する。
        // {"name":"DaVinci Resolve","version":"20.3.3",...} 形式。
        // "DaVinci Resolve Studio" は閉じクォートが "e" の直後なので
        // "DaVinci Resolve" (閉じクォート付き) の正規表現でマッチを除外できる。
        // ベータ版は version が "21 Public Beta 3" のようにドットなし表記のため
        // \d+\.\d+\.\d+ で自動除外される。
        WebCheckConfig(
            bundleID:        "com.blackmagic-design.DaVinciResolve",
            url:             "https://www.blackmagicdesign.com/api/support/us/downloads.json",
            versionRegex:    #""name"\s*:\s*"DaVinci Resolve (\d+\.\d+\.\d+)""#,
            homepageURL:     URL(string: "https://www.blackmagicdesign.com/products/davinciresolve"),
            releaseNotesURL: URL(string: "https://www.blackmagicdesign.com/support/family/davinci-resolve-and-fusion")
        ),
        // dspMixFx UR-C: Yamaha ダウンロードページに "Steinberg dspMixFx UR-C V3.3.0" 形式で掲載
        // App Store では配布されていないため Web チェックで追跡する
        WebCheckConfig(
            bundleID:        "com.yamaha.dspMixFx_UR-C",
            url:             "https://jp.yamaha.com/support/updates/tools-for-urx-c-ur-c-mac.html",
            versionRegex:    #"Steinberg dspMixFx UR-C V(\d+\.\d+\.\d+)"#,
            homepageURL:     URL(string: "https://jp.yamaha.com/support/updates/tools-for-urx-c-ur-c-mac.html"),
            releaseNotesURL: URL(string: "https://jp.yamaha.com/support/updates/tools-for-urx-c-ur-c-mac.html")
        ),
    ]

    // MARK: - Electron check configs

    /// Electron アプリの GitHub リリースによる更新チェック設定
    struct ElectronCheckConfig: Sendable {
        let bundleID:    String
        let githubRepo:  String   // "owner/repo" 形式
        let homepageURL: URL?
    }

    /// GitHub Releases で更新を配布している既知の Electron アプリ
    /// （Homebrew Cask に登録されていない / Cask より GitHub が信頼できるアプリ）
    static let builtinElectronChecks: [ElectronCheckConfig] = [
        // GitHub Desktop は Cask でも追跡可能だが GitHub Releases を直接参照する
        ElectronCheckConfig(
            bundleID:    "com.github.GitHubClient",
            githubRepo:  "desktop/desktop",
            homepageURL: URL(string: "https://desktop.github.com")
        ),
    ]

    // MARK: - MAS lookup by numeric ID

    /// MAS レシートなしだが App Store でも配布されているアプリ用 iTunes Lookup 設定
    struct MASLookupConfig: Sendable {
        let bundleID:    String   // インストール済みアプリの bundle ID
        let appStoreID:  Int?     // nil = bundleId で検索、non-nil = 数値 ID で検索
        let homepageURL: URL?
    }

    /// App Store でも配布されているが直接ダウンロード版として検出されるアプリ
    static let builtinMASLookup: [MASLookupConfig] = [
        // GoPro Webcam: bundle ID と App Store 登録名が異なるため数値 ID で検索
        MASLookupConfig(
            bundleID:    "GoPro.GoPro-Webcam",
            appStoreID:  6_477_835_262,
            homepageURL: URL(string: "https://gopro.com/update/gopro-webcam")
        ),
        // dspMixFx UR-C は日本 App Store では配布されていない。
        // Yamaha/Steinberg の直接ダウンロード版のみ。
        // builtinWebChecks に Web チェックエントリを追加すること。
    ]

    // MARK: - Companion app filtering

    /// メインアプリとセットでインストール・更新されるアプリのグループ定義。
    /// mainBundleIDs のいずれかがインストール済みであれば、同プレフィックスの他アプリは非表示にする。
    struct CompanionGroup: Sendable {
        /// このプレフィックスで始まる bundle ID が除外候補となる
        let bundleIDPrefix: String
        /// インストール済みの場合にコンパニオンを非表示にするメインアプリ群
        let mainBundleIDs: Set<String>
        /// nil = プレフィックスに合致する全アプリ（mainBundleIDs 以外）を非表示
        /// non-nil = この Set に含まれる bundle ID のみ非表示（プレフィックスが広い場合に限定）
        let companionBundleIDs: Set<String>?

        init(
            bundleIDPrefix: String,
            mainBundleIDs: Set<String>,
            companionBundleIDs: Set<String>? = nil
        ) {
            self.bundleIDPrefix     = bundleIDPrefix
            self.mainBundleIDs      = mainBundleIDs
            self.companionBundleIDs = companionBundleIDs
        }
    }

    static let builtinCompanionGroups: [CompanionGroup] = [
        // Blackmagic Design:
        //   DaVinci Resolve / Resolve Studio がメイン。
        //   RAW Speed Test・Desktop Video Setup 等のユーティリティは付属扱い。
        CompanionGroup(
            bundleIDPrefix: "com.blackmagic-design.",
            mainBundleIDs: [
                "com.blackmagic-design.DaVinciResolve",
                "com.blackmagic-design.DaVinciResolveStudio",
            ]
        ),
        // Fujitsu ScanSnap:
        //   ScanSnapHome がメイン（bundle ID: com.fujitsu.pfu.ScanSnapHome、表示名: ScanSnap Home）。
        //   Cask 追跡対象・builtinSelfManagedExclusions に追加済み。
        //   AutoOnlineUpdater（com.fujitsu.pfu.ScanSnap.OnlineUpdate）、
        //   AOUNotificationHistory・AOUSetting は付属扱いで非表示にする。
        CompanionGroup(
            bundleIDPrefix: "com.fujitsu.pfu.",
            mainBundleIDs: ["com.fujitsu.pfu.ScanSnapHome"]
            // companionBundleIDs = nil → ScanSnapHome 以外の全 com.fujitsu.pfu.* を非表示
        ),
        // Adobe Acrobat Distiller:
        //   Acrobat Pro に付属するコンパニオンアプリ。
        //   com.adobe. プレフィックスは広いため companionBundleIDs で Distiller のみに限定。
        //   Acrobat DC の実際の bundle ID は com.adobe.Acrobat.Pro（Pro 版）。
        CompanionGroup(
            bundleIDPrefix: "com.adobe.",
            mainBundleIDs: ["com.adobe.Acrobat.Pro", "com.adobe.Acrobat"],
            companionBundleIDs: ["com.adobe.distiller"]
        ),
    ]

    // MARK: - Web app (PWA) filtering

    /// Chrome / Edge などのブラウザが生成した PWA ラッパーアプリを除外する。
    /// これらはウェブサイトをアプリ化したものであり独立したバージョン管理を持たない。
    /// パス（インストール先ディレクトリ名）または bundle ID プレフィックスで判定する。
    private static let webAppPathKeywords: [String] = [
        "/Chrome Apps/",
        "/Edge Apps/",
        "/Safari Apps/",    // Safari の Web App（macOS Sonoma 以降）
    ]

    /// ブラウザ生成 Web ショートカット / PWA の bundle ID プレフィックス
    private static let webAppBundleIDPrefixes: [String] = [
        "com.google.Chrome.app.",         // Chrome PWA（拡張機能ID形式）
        "com.microsoft.edgemac.app.",     // Edge PWA
        "com.google.drivefs.shortcuts.",  // Google Drive が /Applications に置くショートカット
                                          // （Google Docs / Sheets / Slides 等）
                                          // 独立したバージョン管理を持たず MAUS の追跡対象外
    ]

    static func filterWebApps(_ apps: [AppInfo]) -> [AppInfo] {
        apps.filter { app in
            let path = app.path.path
            if webAppPathKeywords.contains(where: { path.contains($0) }) { return false }
            if webAppBundleIDPrefixes.contains(where: { app.bundleID.hasPrefix($0) }) { return false }
            return true
        }
    }

    // MARK: - Companion app filtering

    /// インストール済み Bundle ID セットを使ってコンパニオンアプリを除外する。
    /// - メインアプリが存在しない場合はコンパニオンもそのまま表示する（単体インストール時の考慮）。
    static func filterCompanions(_ apps: [AppInfo]) -> [AppInfo] {
        let installedIDs = Set(apps.map(\.bundleID))
        return apps.filter { app in
            for group in builtinCompanionGroups {
                guard app.bundleID.hasPrefix(group.bundleIDPrefix),
                      !group.mainBundleIDs.contains(app.bundleID),
                      group.mainBundleIDs.contains(where: { installedIDs.contains($0) })
                else { continue }
                // companionBundleIDs 指定あり → その中にある場合のみ除外
                if let companions = group.companionBundleIDs {
                    if companions.contains(app.bundleID) { return false }
                } else {
                    return false   // 指定なし → プレフィックス全体を除外
                }
            }
            return true
        }
    }

    // MARK: - Silent auto-updater detection

    /// 完全自動更新アプリ（Chrome/Keystone 型）。
    /// 独自のバックグラウンドアップデーターが常に最新に保つため、
    /// MAUS によるバージョン比較・更新通知は不要。
    /// Cask に登録されていても beta 版が拾われることがあるため、比較自体をスキップする。
    static let builtinAutoUpdaters: Set<String> = [
        "com.getdropbox.dropbox",  // Dropbox: DropboxUpdate がバックグラウンドで自動更新
                                   // Cask が beta バージョンを追跡することがあるため除外
    ]

    // MARK: - Self-managing app detection

    /// 組み込みの独自アップデーターバンドル ID プレフィックス（設定画面で参照）
    /// com.microsoft. プレフィックスを持つが MAU を使わず Cask / MAS で追跡できるアプリ
    static let builtinSelfManagedExclusions: Set<String> = [
        "com.microsoft.VSCode",           // VS Code → 組み込み updater だが Cask で追跡可能
        "com.microsoft.rdc.macos",        // Windows App → Cask / MAS で追跡可能
        "com.fujitsu.pfu.ScanSnapHome",   // ScanSnap Home → Cask で追跡可能（コンパニオン除外で付属 app は非表示）
    ]

    static let builtinSelfUpdatingPrefixes: [String] = [
        "com.microsoft.",     // Office, Teams, OneDrive → Microsoft AutoUpdate（別アプリ）
                              //   ※ VS Code・Windows App は builtinSelfManagedExclusions で除外
        "com.adobe.",         // CC apps → Creative Cloud（別アプリ）
        "com.jetbrains.",     // JetBrains IDEs → Toolbox（別アプリ）
        "com.docker.",        // Docker Desktop → 独自アップデーター
        "com.fujitsu.pfu.",   // ScanSnap AutoOnlineUpdater 等の付属アプリ
                              //   ※ ScanSnapHome（本体）は builtinSelfManagedExclusions で除外して Cask 追跡
                              //   ※ 付属アプリはそもそも filterCompanions() で除外されるため到達しない
        // com.google. は除外: Chrome / Android Studio は Cask 監視で追跡できる
        // （Keystone はバックグラウンドで透過的に動作し、別途起動するアップデーターはない）
    ]

    private static func isSelfUpdating(bundleID: String) -> Bool {
        // 除外リスト（プレフィックスは広いが Cask / MAS で追跡できるアプリ）
        guard !builtinSelfManagedExclusions.contains(bundleID) else { return false }
        // 組み込み + ユーザー追加カスタムプレフィックスで判定
        let raw    = UserDefaults.standard.string(forKey: "customSelfManagedPrefixes") ?? ""
        let custom: [String]
        if let data = raw.data(using: .utf8),
           let list = try? JSONDecoder().decode([String].self, from: data) {
            custom = list
        } else {
            custom = []
        }
        let all = builtinSelfUpdatingPrefixes + custom
        return all.contains { bundleID.hasPrefix($0) }
    }

    private static func checkOne(app: AppInfo) async -> CheckResult {
        // 完全自動更新アプリ（Dropbox 等）はバージョン比較をスキップ。
        // これらのアプリは独自のバックグラウンドアップデーターが常に最新を保つため、
        // Cask に beta バージョンが掲載されていても誤通知しない。
        if builtinAutoUpdaters.contains(app.bundleID) {
            return CheckResult(app: app, update: nil, covered: true, selfManaged: false, homepageURL: nil)
        }

        let selfManaged = isSelfUpdating(bundleID: app.bundleID)

        let cask           = await CaskIndex.shared.lookup(bundleID: app.bundleID, appName: app.name)
        let webConfig      = builtinWebChecks.first     { $0.bundleID == app.bundleID }
        let electronConfig = builtinElectronChecks.first { $0.bundleID == app.bundleID }
        let masLookup      = builtinMASLookup.first      { $0.bundleID == app.bundleID }

        // 独自アップデーター持ちは Cask になくても covered 扱い
        var covered = app.isMAS || app.sparkleURL != nil || cask != nil || selfManaged
                      || webConfig != nil || electronConfig != nil || masLookup != nil

        var update: UpdateInfo?
        var homepageURL: URL? = cask?.homepageURL
        if app.isMAS {
            update = await checkMAS(app: app)
        } else if let url = app.sparkleURL {
            update = await checkSparkle(app: app, feedURL: url, source: .sparkle)
        } else if let cask {
            if let appcastURL = cask.appcastURL, !selfManaged {
                // 独自アップデーター持ちには Sparkle appcast を使わない（MAU/Keystone が管理）
                update = await checkSparkle(app: app, feedURL: appcastURL, source: .homebrewCask)
            } else {
                // Microsoft 系は MAU とのバージョン体系のズレが大きいため major.minor のみ比較
                let limit = app.bundleID.hasPrefix("com.microsoft.") ? 2 : Int.max

                // GitHub Releases API を正式リリースの基準として取得
                // （Cask は formula PR がマージされるタイミングで「先走り」することがある）
                let ghResult: (version: String, releaseNotesURL: URL?)?
                if let repo = cask.githubRepo {
                    ghResult = await checkGitHub(repo: repo)
                } else {
                    ghResult = nil
                }

                if let gh = ghResult, !isPreRelease(gh.version),
                   isNewer(installed: app.version, latest: gh.version, componentLimit: limit) {
                    // GitHub Releases を信頼する（Cask より高い数字でも GitHub が正解）
                    update = UpdateInfo(
                        appInfo:         app,
                        latestVersion:   gh.version,
                        source:          .homebrewCask,
                        downloadURL:     cask.homepageURL,
                        releaseNotesURL: gh.releaseNotesURL ?? cask.homepageURL
                    )
                } else {
                    // GitHub が取得できない / GitHub も更新なし → Cask にフォールバック
                    let caskIsNewer = !isPreRelease(cask.version)
                        && isNewer(installed: app.version, latest: cask.version, componentLimit: limit)
                    if caskIsNewer {
                        // Sonos 等は CFBundleShortVersionString と CFBundleVersion で体系が異なり
                        // Cask が後者を追跡することがある。
                        // → ビルド番号でも古い場合のみ更新と判定し、誤検知を防ぐ。
                        let buildAlsoNewer = app.buildNumber.isEmpty
                            || isNewer(installed: app.buildNumber, latest: cask.version, componentLimit: limit)
                        if buildAlsoNewer {
                            let notesURL = ghResult?.releaseNotesURL ?? cask.homepageURL
                            update = UpdateInfo(
                                appInfo:         app,
                                latestVersion:   cask.version,
                                source:          .homebrewCask,
                                downloadURL:     cask.homepageURL,
                                releaseNotesURL: notesURL
                            )
                        }
                    }
                }
            }
        } else if let config = webConfig {
            // 独自管理アプリでも Web チェックは実行する（更新があれば通知したい）
            update = await checkWebsite(app: app, config: config)
            homepageURL = config.homepageURL
        } else if let config = electronConfig {
            // GitHub Releases で更新を確認（Cask 未登録の Electron アプリ向け）
            if let gh = await checkGitHub(repo: config.githubRepo),
               !isPreRelease(gh.version),
               isNewer(installed: app.version, latest: gh.version) {
                update = UpdateInfo(
                    appInfo:         app,
                    latestVersion:   gh.version,
                    source:          .website,
                    downloadURL:     config.homepageURL,
                    releaseNotesURL: gh.releaseNotesURL ?? config.homepageURL
                )
            }
            homepageURL = config.homepageURL
        } else if let config = masLookup {
            // App Store でも配布されているが直接ダウンロード版として検出されるアプリ
            if let appStoreID = config.appStoreID {
                update = await checkMASByID(app: app, appStoreID: appStoreID)
            } else {
                update = await checkMASByBundleID(app: app)
            }
            homepageURL = config.homepageURL
        } else {
            // DevMate フォールバック：未対応アプリに DevMate フィードが存在するか確認
            // フィードが HTTP 200 で返った場合のみ covered 扱いにする
            let (devMateUpdate, feedFound) = await checkDevMate(app: app)
            if feedFound {
                covered = true
                update = devMateUpdate
            }
        }
        return CheckResult(app: app, update: update, covered: covered, selfManaged: selfManaged, homepageURL: homepageURL)
    }

    // MARK: - Web check

    /// URL を fetch → 正規表現でバージョン文字列を抽出してインストール済みと比較する
    private static func checkWebsite(app: AppInfo, config: WebCheckConfig) async -> UpdateInfo? {
        guard let url = URL(string: config.url) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        guard
            let (data, _) = try? await URLSession.shared.data(for: req),
            let body  = String(data: data, encoding: .utf8),
            let regex = try? NSRegularExpression(pattern: config.versionRegex),
            let match = regex.firstMatch(
                in: body, range: NSRange(body.startIndex..., in: body)
            ),
            let range = Range(match.range(at: 1), in: body)
        else { return nil }

        let latest = String(body[range])
        guard !isPreRelease(latest), isNewer(installed: app.version, latest: latest) else { return nil }

        return UpdateInfo(
            appInfo:         app,
            latestVersion:   latest,
            source:          .website,
            downloadURL:     config.homepageURL,
            releaseNotesURL: config.releaseNotesURL ?? config.homepageURL
        )
    }

    // MARK: - App Store check

    private static func checkMAS(app: AppInfo) async -> UpdateInfo? {
        let urlStr = "https://itunes.apple.com/lookup?bundleId=\(app.bundleID)&country=jp"
        guard
            let url  = URL(string: urlStr),
            let (data, _) = try? await URLSession.shared.data(from: url),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let results  = json["results"] as? [[String: Any]],
            let first    = results.first,
            let latest   = first["version"] as? String, !latest.isEmpty,
            !isPreRelease(latest),
            isNewer(installed: app.version, latest: latest)
        else { return nil }

        let appID    = first["trackId"] as? Int ?? 0
        let dlURL    = URL(string: "macappstore://itunes.apple.com/app/id\(appID)")
        // App Store ページをリリースノートとして使用
        let notesURL = appID > 0 ? URL(string: "https://apps.apple.com/app/id\(appID)") : nil
        return UpdateInfo(
            appInfo:         app,
            latestVersion:   latest,
            source:          .appStore,
            downloadURL:     dlURL,
            releaseNotesURL: notesURL
        )
    }

    // MARK: - App Store lookup by numeric ID（非 MAS アプリ用）

    /// App Store 数値 ID で iTunes lookup を行う（bundle ID が異なるアプリ向け）
    private static func checkMASByID(app: AppInfo, appStoreID: Int) async -> UpdateInfo? {
        let urlStr = "https://itunes.apple.com/lookup?id=\(appStoreID)&country=jp"
        return await performMASLookup(app: app, urlStr: urlStr)
    }

    /// bundle ID で iTunes lookup を行う（MAS レシートなし・直接ダウンロード版向け）
    private static func checkMASByBundleID(app: AppInfo) async -> UpdateInfo? {
        let urlStr = "https://itunes.apple.com/lookup?bundleId=\(app.bundleID)&country=jp"
        return await performMASLookup(app: app, urlStr: urlStr)
    }

    private static func performMASLookup(app: AppInfo, urlStr: String) async -> UpdateInfo? {
        guard
            let url      = URL(string: urlStr),
            let (data, _) = try? await URLSession.shared.data(from: url),
            let json     = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let results  = json["results"] as? [[String: Any]],
            let first    = results.first,
            let latest   = first["version"] as? String, !latest.isEmpty,
            !isPreRelease(latest),
            isNewer(installed: app.version, latest: latest)
        else { return nil }

        let appID    = first["trackId"] as? Int ?? 0
        let dlURL    = URL(string: "macappstore://itunes.apple.com/app/id\(appID)")
        let notesURL = appID > 0 ? URL(string: "https://apps.apple.com/app/id\(appID)") : nil
        return UpdateInfo(
            appInfo:         app,
            latestVersion:   latest,
            source:          .appStore,
            downloadURL:     dlURL,
            releaseNotesURL: notesURL
        )
    }

    // MARK: - Sparkle appcast check

    /// Sparkle appcast XML から UpdateInfo を生成する共通ヘルパー
    private static func parseSparkleXML(
        app: AppInfo, xmlDoc: XMLDocument, source: UpdateSource
    ) -> UpdateInfo? {
        guard
            let items     = try? xmlDoc.nodes(forXPath: "//item"),
            let firstItem = items.first as? XMLElement
        else { return nil }

        let ns = "http://www.andymatuschak.org/xml-namespaces/sparkle"
        guard let enclosure = firstItem.elements(forName: "enclosure").first else { return nil }

        let buildVer = enclosure.attribute(forLocalName: "version",            uri: ns)?.stringValue ?? ""
        let shortVer = enclosure.attribute(forLocalName: "shortVersionString", uri: ns)?.stringValue ?? buildVer
        let dlURLStr = enclosure.attribute(forName: "url")?.stringValue ?? ""

        // <sparkle:releaseNotesLink> を優先、なければ <link> タグにフォールバック
        let rnStr = firstItem.elements(forLocalName: "releaseNotesLink", uri: ns).first?.stringValue
                 ?? firstItem.elements(forName: "link").first?.stringValue
                 ?? ""

        let displayVer = shortVer.isEmpty ? buildVer : shortVer
        guard !displayVer.isEmpty,
              !isPreRelease(displayVer),
              isNewer(installed: app.version, latest: displayVer) else { return nil }

        return UpdateInfo(
            appInfo:         app,
            latestVersion:   displayVer,
            source:          source,
            downloadURL:     URL(string: dlURLStr),
            releaseNotesURL: rnStr.isEmpty ? nil : URL(string: rnStr)
        )
    }

    private static func checkSparkle(
        app: AppInfo,
        feedURL: URL,
        source: UpdateSource
    ) async -> UpdateInfo? {
        var req = URLRequest(url: feedURL, timeoutInterval: 12)
        req.setValue("\(app.name)/\(app.version) (macOS) Sparkle/2.0", forHTTPHeaderField: "User-Agent")
        guard
            let (data, _) = try? await URLSession.shared.data(for: req),
            let xmlDoc    = try? XMLDocument(data: data, options: [])
        else { return nil }
        return parseSparkleXML(app: app, xmlDoc: xmlDoc, source: source)
    }

    // MARK: - DevMate check

    /// DevMate フィードの存在確認と更新チェックを 1 リクエストで行う
    /// - Returns: (更新情報, DevMate フィードが存在するか)
    private static func checkDevMate(app: AppInfo) async -> (update: UpdateInfo?, feedFound: Bool) {
        guard let feedURL = URL(string: "https://updates.devmate.com/\(app.bundleID).xml")
        else { return (nil, false) }

        var req = URLRequest(url: feedURL, timeoutInterval: 8)
        req.setValue("\(app.name)/\(app.version) (macOS) Sparkle/2.0", forHTTPHeaderField: "User-Agent")

        guard
            let (data, resp) = try? await URLSession.shared.data(for: req),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let xmlDoc = try? XMLDocument(data: data, options: [])
        else { return (nil, false) }

        // HTTP 200 + 有効な XML → DevMate フィードが存在する（更新がなくても covered 扱い）
        let update = parseSparkleXML(app: app, xmlDoc: xmlDoc, source: .sparkle)
        return (update, true)
    }

    // MARK: - GitHub Releases check

    /// MAUS 自身の GitHub リポジトリ（"owner/repo" 形式）
    /// ※ 配布前にご自身のユーザー名・リポジトリ名に書き換えてください
    static let selfRepo = "nauticjp/MAUS"

    /// GitHub Releases API から最新バージョンとリリースノート URL を取得する。
    /// - Parameter repo: "owner/repo" 形式
    /// - Returns: (バージョン文字列, リリースノートURL) または nil
    static func checkGitHub(repo: String) async -> (version: String, releaseNotesURL: URL?)? {
        guard let apiURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return nil }

        var req = URLRequest(url: apiURL, timeoutInterval: 10)
        req.setValue("MAUS/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        guard
            let (data, resp) = try? await URLSession.shared.data(for: req),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json    = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tagName = json["tag_name"] as? String,
            !(json["prerelease"] as? Bool ?? false),
            !(json["draft"]      as? Bool ?? false)
        else { return nil }

        // "v1.2.3" → "1.2.3"（プレフィックスを除去）
        let version = tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName
        let htmlURL = (json["html_url"] as? String).flatMap(URL.init(string:))
        return (version: version, releaseNotesURL: htmlURL)
    }

    // MARK: - Version comparison

    /// バージョン文字列を整数コンポーネントの配列に正規化する
    /// 例: "5.4.0 (1234)"  → [5, 4, 0]
    ///     "3.2"            → [3, 2]
    ///     "2024.1"         → [2024, 1]
    ///     "80.2.56513"     → [80, 2]   （56513 ≥ 10000 → ビルド番号とみなして打ち切り）
    ///     "16.96.25050411" → [16, 96]  （同上）
    ///     "6.4.6.50027"    → [6, 4, 6] （同上）
    private static func versionComponents(_ raw: String) -> [Int] {
        var v = raw.trimmingCharacters(in: .whitespaces)
        // "1.2.3 (456)" → "1.2.3"（カッコ内ビルド番号を除去）
        if let r = v.range(of: " (") { v = String(v[v.startIndex..<r.lowerBound]) }
        // "1.2.3-beta" → "1.2.3"（ダッシュ以降を除去）
        if let r = v.range(of: "-") { v = String(v[v.startIndex..<r.lowerBound]) }
        // "1.2.3 build4" → "1.2.3"（スペース以降を除去）
        if let r = v.range(of: " ") { v = String(v[v.startIndex..<r.lowerBound]) }
        // コンポーネントが 10,000 以上になったらビルド番号とみなして打ち切る
        var result: [Int] = []
        for part in v.split(separator: ".") {
            guard let n = Int(part) else { break }
            if n >= 10_000 { break }
            result.append(n)
        }
        return result
    }

    /// latest が installed より新しければ true
    /// - componentLimit: 比較するコンポーネント数の上限（デフォルト: 無制限）
    ///   例) 2 を指定すると major.minor だけ比較し、patch/build の差を無視する
    /// "5.4" vs "5.4.0"         → false（同じ）
    /// "5.3" vs "5.4.0"         → true （更新あり）
    /// "6.4.6" vs "6.4.6.50027" → false（ビルド番号差は無視）
    /// "16.95" vs "16.96.x", limit=2 → true （minor が違う）
    /// "16.96" vs "16.96.x", limit=2 → false（minor が同じ）
    static func isNewer(installed: String, latest: String, componentLimit: Int = .max) -> Bool {
        let lhs = versionComponents(installed)
        let rhs = versionComponents(latest)
        // どちらかが解析できない場合は文字列比較にフォールバック
        if lhs.isEmpty || rhs.isEmpty {
            return installed.compare(latest, options: .numeric) == .orderedAscending
        }
        // 短い方 / componentLimit の小さい方に揃えて比較する
        let len = min(min(lhs.count, rhs.count), componentLimit)
        for i in 0..<len {
            if lhs[i] < rhs[i] { return true }
            if lhs[i] > rhs[i] { return false }
        }
        return false  // 共通コンポーネントが全て同じ → 更新なし
    }

    /// beta / alpha / RC / プレビュー版を除外する
    static func isPreRelease(_ version: String) -> Bool {
        let v = version.lowercased()
        return v.contains("beta")    || v.contains("alpha")
            || v.contains("nightly") || v.contains("preview")
            || v.contains("canary")  || v.contains("dev")
            || v.contains(" rc")     || v.contains("-rc")
            || v.contains("prerelease")
    }

    // MARK: - Notifications

    private func requestNotificationPermission() async {
        do { try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) } catch {}
    }

    private func sendNotification(updates: [UpdateInfo]) async {
        let content   = UNMutableNotificationContent()
        content.title = String(format: String(localized: "notification.title"), updates.count)
        content.body  = updates.prefix(4)
            .map { "• \($0.appName)  \($0.currentVersion) → \($0.latestVersion)" }
            .joined(separator: "\n")
        content.sound = .default

        let req = UNNotificationRequest(
            identifier: "update-\(Date().timeIntervalSince1970)",
            content:    content,
            trigger:    nil
        )
        do { try await UNUserNotificationCenter.current().add(req) } catch {}
    }
}

// MARK: - Internal

private struct CheckResult {
    let app:         AppInfo
    let update:      UpdateInfo?
    let covered:     Bool
    let selfManaged: Bool   // 独自アップデーター管理（Cask 比較対象外）
    let homepageURL: URL?   // Cask homepage（パネルのリンクボタン用）
}
