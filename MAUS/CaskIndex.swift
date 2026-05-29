import Foundation

// MARK: - CaskEntry

struct CaskEntry: Sendable {
    let token: String
    let version: String
    let appcastURL: URL?
    let homepageURL: URL?
    /// "owner/repo" 形式。homepage または ダウンロード URL から抽出。nil = GitHub 不明
    let githubRepo: String?

    /// formulae.brew.sh の Cask メタデータページ（Updatest と同じ「Metadata」リンク）。
    /// token から組み立てる。例: "transmit" → https://formulae.brew.sh/cask/transmit
    var metadataURL: URL? {
        guard !token.isEmpty else { return nil }
        return URL(string: "https://formulae.brew.sh/cask/\(token)")
    }
}

// MARK: - CaskIndex

/// Homebrew Cask のデータベース（formulae.brew.sh）を
/// bundle_id・アプリ名・トークン の3軸でインデックス化してキャッシュする。
actor CaskIndex {
    static let shared = CaskIndex()

    private var byBundleID: [String: CaskEntry] = [:]  // "com.google.Chrome" → entry
    private var byName:     [String: CaskEntry] = [:]  // "google chrome"     → entry
    private var byToken:    [String: CaskEntry] = [:]  // "google-chrome"     → entry
    /// 正規化キー（小文字+英数字のみ）→ entry。name/token 由来のキーを統合。
    private var normalizedIndex: [String: CaskEntry] = [:]  // "googlechrome" → entry
    /// インメモリへのロード日時。nil = 未ロード。
    private var loadedAt: Date? = nil

    private let apiURL   = URL(string: "https://formulae.brew.sh/api/cask.json")!
    private let cacheTTL: TimeInterval = 86400  // ディスクキャッシュの最大保存期間（24 時間）

    // MARK: - Public

    /// バンドルID → アプリ名 → TLD除去名 → トークン の順でフォールバック照合
    func lookup(bundleID: String, appName: String) -> CaskEntry? {
        if let e = byBundleID[bundleID] { return e }

        let nameLower = appName.lowercased()
        if let e = byName[nameLower] { return e }

        // "zoom.us" → "zoom" のように末尾の TLD 的サフィックスを除いて再照合
        let knownTLDs = [".us", ".io", ".com", ".net", ".org", ".app", ".ai", ".co"]
        let stripped  = knownTLDs.reduce(nameLower) { name, tld in
            name.hasSuffix(tld) ? String(name.dropLast(tld.count)) : name
        }
        if stripped != nameLower {
            if let e = byName[stripped]  { return e }
            if let e = byToken[stripped] { return e }
        }

        // スペースをダッシュに変換してトークン照合（例 "Google Chrome" → "google-chrome"）
        let token = nameLower
            .replacingOccurrences(of: " ", with: "-")
            .components(separatedBy: .alphanumerics.union(CharacterSet(charactersIn: "-")).inverted)
            .joined()
        if let e = byToken[token] { return e }

        // 正規化トークン照合（最終フォールバック）。
        // アプリ名・Cask 名・トークンを「小文字化 + 英数字以外を全除去」した
        // 比較キーに揃えて突き合わせる。表記ゆれ（空白・記号・ローカライズ名の
        // 区切り文字の差）を吸収し、name/token インデックスの取りこぼしを減らす。
        // 例) "Microsoft Word" / "microsoft-word" → "microsoftword"
        let appKey = Self.normalizedKey(appName)
        if !appKey.isEmpty {
            if let e = normalizedIndex[appKey] { return e }
        }
        return nil
    }

    /// インデックス衝突時に既存エントリを維持すべきか判定する。
    /// 同じ bundle ID / 名前を複数の cask が共有する場合（例: parallels と
    /// parallels@14〜@20、node と node@18 等）、`@` 付きのバージョン固定版より
    /// 素のトークン（メイン版）を優先する。
    /// - Returns: true = 既存（メイン版）を残し、新規（@付き）は無視する
    static func shouldKeepExisting(existing: CaskEntry?, newToken: String) -> Bool {
        guard let existing else { return false }                  // 既存なし → 新規を採用
        let existingIsPinned = existing.token.contains("@")
        let newIsPinned      = newToken.contains("@")
        // 既存がメイン版・新規がピン留め版 → 既存を残す
        return !existingIsPinned && newIsPinned
    }

    /// 小文字化して英数字以外を全て除去した比較キーを生成する。
    static func normalizedKey(_ s: String) -> String {
        s.lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    /// Cask インデックスをロード（または再ロード）する。
    /// - Parameter maxAge: インメモリデータの最大有効期間。この時間を超えていたら再取得する。
    ///   チェック間隔と同じ値を渡すことで、Cask の鮮度をチェック頻度に合わせられる。
    func loadIfNeeded(maxAge: TimeInterval = 86400) async {
        // インメモリデータが maxAge 以内なら再取得不要
        if let at = loadedAt, Date().timeIntervalSince(at) < maxAge { return }

        // 新しい有効期間でディスクキャッシュを試みる（maxAge と cacheTTL の小さい方を使用）
        let effectiveTTL = min(maxAge, cacheTTL)
        if let cached = loadFromCache(maxAge: effectiveTTL) {
            byBundleID = cached.byBundleID
            byName     = cached.byName
            byToken    = cached.byToken
            rebuildNormalizedIndex()
            loadedAt   = Date()
            return
        }
        await fetchFromRemote()
    }

    /// byName / byToken から正規化キーのインデックスを構築する。
    /// name 由来を優先し、未登録のキーのみ token 由来で補完する。
    private func rebuildNormalizedIndex() {
        var idx: [String: CaskEntry] = [:]
        for (token, entry) in byToken {
            let key = Self.normalizedKey(token)
            if !key.isEmpty { idx[key] = entry }
        }
        for (name, entry) in byName {
            let key = Self.normalizedKey(name)
            if !key.isEmpty { idx[key] = entry }
        }
        normalizedIndex = idx
    }

    // MARK: - Cache

    private struct CacheData {
        var byBundleID: [String: CaskEntry]
        var byName:     [String: CaskEntry]
        var byToken:    [String: CaskEntry]
    }

    private var cacheFileURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir    = caches.appendingPathComponent("MAUS", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("cask_index_v6.json")   // v6: @付き固定版より素のトークンを優先
    }

    private func loadFromCache(maxAge: TimeInterval) -> CacheData? {
        let url = cacheFileURL
        guard
            FileManager.default.fileExists(atPath: url.path),
            let attrs    = try? FileManager.default.attributesOfItem(atPath: url.path),
            let modified = attrs[.modificationDate] as? Date,
            Date().timeIntervalSince(modified) < maxAge,
            let data = try? Data(contentsOf: url),
            let raw  = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let bid  = raw["byBundleID"] as? [String: [String: String]],
            let bname = raw["byName"]    as? [String: [String: String]],
            let btok  = raw["byToken"]   as? [String: [String: String]]
        else { return nil }

        return CacheData(
            byBundleID: bid.compactMapValues(  { toCaskEntry($0) }),
            byName:     bname.compactMapValues({ toCaskEntry($0) }),
            byToken:    btok.compactMapValues( { toCaskEntry($0) })
        )
    }

    private func toCaskEntry(_ d: [String: String]) -> CaskEntry? {
        guard let ver = d["version"], !ver.isEmpty else { return nil }
        return CaskEntry(
            token:       d["token"]    ?? "",
            version:     ver,
            appcastURL:  d["appcast"].flatMap(URL.init(string:)),
            homepageURL: d["homepage"].flatMap(URL.init(string:)),
            githubRepo:  d["githubRepo"]
        )
    }

    // MARK: - GitHub repo 抽出

    /// URL 文字列から "owner/repo" を抽出する。
    /// github.com/{owner}/{repo} または github.com/{owner}/{repo}/releases/... に対応。
    static func extractGitHubRepo(from urlStr: String) -> String? {
        guard
            !urlStr.isEmpty,
            let url  = URL(string: urlStr),
            let host = url.host,
            host == "github.com"
        else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard parts.count >= 2 else { return nil }
        // {owner}/{repo} — .git サフィックスを除去
        let repo = parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1]
        return "\(parts[0])/\(repo)"
    }

    // MARK: - Remote fetch

    private func fetchFromRemote() async {
        let config  = URLSessionConfiguration.default
        config.timeoutIntervalForRequest  = 120
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config)

        guard
            let (data, _) = try? await session.data(from: apiURL),
            let casks = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return }

        var newByBundleID:  [String: CaskEntry]         = [:]
        var newByName:      [String: CaskEntry]         = [:]
        var newByToken:     [String: CaskEntry]         = [:]
        var cacheByBundleID:[String: [String: String]]  = [:]
        var cacheByName:    [String: [String: String]]  = [:]
        var cacheByToken:   [String: [String: String]]  = [:]

        for cask in casks {
            let rawVer = cask["version"] as? String ?? ""
            // バージョンなし・":latest"/":no_check"（Rubyシンボル）・"latest"（JSON文字列）はスキップ。
            // "latest" は比較できないため誤検知（偽の更新通知）の原因になる。
            guard !rawVer.isEmpty,
                  !rawVer.hasPrefix(":"),
                  rawVer.lowercased() != "latest"
            else { continue }
            let version  = rawVer.components(separatedBy: ",").first?
                .trimmingCharacters(in: .whitespaces) ?? rawVer
            let token    = cask["token"]    as? String ?? ""
            let homepage = cask["homepage"] as? String ?? ""
            let appcast  = cask["appcast"]  as? String ?? ""
            let names    = cask["name"]     as? [String] ?? []

            // GitHub repo を homepage → ダウンロードURL の順で探す
            let downloadURL = extractFirstURL(from: cask["url"])
            let githubRepo  = Self.extractGitHubRepo(from: homepage)
                           ?? Self.extractGitHubRepo(from: downloadURL ?? "")

            let entry = CaskEntry(
                token:       token,
                version:     version,
                appcastURL:  appcast.isEmpty  ? nil : URL(string: appcast),
                homepageURL: homepage.isEmpty ? nil : URL(string: homepage),
                githubRepo:  githubRepo
            )
            var dict: [String: String] = [
                "token": token, "version": version,
                "appcast": appcast, "homepage": homepage
            ]
            if let repo = githubRepo { dict["githubRepo"] = repo }

            // 1. bundle_ids でインデックス
            //    formulae.brew.sh の API には bundle_ids トップレベルフィールドが
            //    存在しない（2026 時点）。bundle ID は artifacts 内の
            //    uninstall/zap の "quit" にのみ含まれるため、そこから抽出する。
            //    将来 API に bundle_ids が追加された場合に備えて旧経路も併用する。
            var bundleIDs = Set(parseBundleIDs(from: cask["bundle_ids"]))
            bundleIDs.formUnion(Self.extractBundleIDs(fromArtifacts: cask["artifacts"]))
            for bid in bundleIDs where !bid.isEmpty {
                // 衝突時はメイン版（@ なしトークン）を優先する。
                // 例) parallels と parallels@20 は同じ bundle ID/名前を持つが、
                //     parallels@20 はピン留め旧版なので parallels を残す。
                if Self.shouldKeepExisting(existing: newByBundleID[bid], newToken: token) { continue }
                newByBundleID[bid]   = entry
                cacheByBundleID[bid] = dict
            }

            // 2. name でインデックス
            //    cask の "name" 配列に加えて、artifacts の "app"（実際の .app
            //    ファイル名）も登録する。Finder 表示名は .app ファイル名と一致する
            //    ことが多く、"name" 配列が表示名とずれているケース（ローカライズ名・
            //    別表記）を補える。
            var nameKeys = Set(names.map { $0.lowercased() })
            nameKeys.formUnion(Self.extractAppNames(fromArtifacts: cask["artifacts"]).map { $0.lowercased() })
            for key in nameKeys where !key.isEmpty {
                // bundle ID 同様、メイン版（@ なし）を優先する。
                if Self.shouldKeepExisting(existing: newByName[key], newToken: token) { continue }
                newByName[key]  = entry
                cacheByName[key] = dict
            }

            // 3. token でインデックス
            if !token.isEmpty {
                newByToken[token]  = entry
                cacheByToken[token] = dict
            }
        }

        byBundleID = newByBundleID
        byName     = newByName
        byToken    = newByToken
        rebuildNormalizedIndex()
        loadedAt   = Date()

        // キャッシュ保存
        let cacheObj: [String: Any] = [
            "byBundleID": cacheByBundleID,
            "byName":     cacheByName,
            "byToken":    cacheByToken
        ]
        if let saveData = try? JSONSerialization.data(withJSONObject: cacheObj) {
            try? saveData.write(to: cacheFileURL)
        }
    }

    /// Cask の "url" フィールドは文字列または配列の場合がある
    private func extractFirstURL(from raw: Any?) -> String? {
        switch raw {
        case let str as String where !str.isEmpty: return str
        case let arr as [String]:                  return arr.first
        default:                                   return nil
        }
    }

    private func parseBundleIDs(from raw: Any?) -> [String] {
        switch raw {
        case let arr as [String]:          return arr
        case let str as String:            return [str]
        case let dict as [String: String]: return Array(dict.values)
        default:                           return []
        }
    }

    /// Cask の "artifacts" 配列から bundle ID を抽出する。
    ///
    /// formulae.brew.sh の API は bundle_ids をトップレベルに持たず、
    /// `artifacts` 配列内の `uninstall` / `zap` ブロックに bundle ID が散在する:
    ///   - quit:     "com.panic.Transmit" / ["ai.elementlabs.lmstudio", ...]
    ///   - signal:   ["TERM", "com.parallels.desktop.console"]（2要素目が bundle ID）
    ///   - pkgutil:  "com.microsoft.OneDrive"
    ///   - launchctl:["com.microsoft.OneDriveStandaloneUpdater", ...]（デーモンラベル）
    ///
    /// これらから「bundle ID 形（逆DNS）」のトークンのみを採用する。
    /// signal の "TERM"/"KILL" 等のシグナル名や、パス・ワイルドカードは
    /// isBundleIDShaped で除外する。launchctl はデーモンラベルでアプリ本体と
    /// 一致しないこともあるが、その場合インストール済みアプリに該当 ID が無いため
    /// 無害（誤マッチしない）。
    static func extractBundleIDs(fromArtifacts raw: Any?) -> [String] {
        guard let artifacts = raw as? [[String: Any]] else { return [] }
        var ids: [String] = []
        func collect(_ value: Any?) {
            switch value {
            case let s as String where isBundleIDShaped(s):
                ids.append(s)
            case let arr as [Any]:
                for case let s as String in arr where isBundleIDShaped(s) {
                    ids.append(s)
                }
            default:
                break
            }
        }
        for artifact in artifacts {
            // uninstall / zap はどちらも辞書の配列
            for key in ["uninstall", "zap"] {
                guard let blocks = artifact[key] as? [[String: Any]] else { continue }
                for block in blocks {
                    collect(block["quit"])
                    collect(block["signal"])
                    collect(block["pkgutil"])
                    collect(block["launchctl"])
                }
            }
        }
        return ids
    }

    /// 文字列が bundle ID（逆DNS）の形をしているか判定する。
    /// 条件: ドットを含む / 空白・スラッシュ・ワイルドカード・チルダを含まない /
    ///       英小文字を含む（"TERM" 等のシグナル名・全大文字を除外） /
    ///       先頭が英数字。
    static func isBundleIDShaped(_ s: String) -> Bool {
        guard s.contains("."),
              !s.contains(" "), !s.contains("/"), !s.contains("*"), !s.contains("~"),
              s.contains(where: { $0.isLowercase }),
              let first = s.first, first.isLetter || first.isNumber
        else { return false }
        return true
    }

    /// Cask の "artifacts" 配列から `app` スタンザのアプリ名（.app 拡張子を除いた
    /// ファイル名）を抽出する。
    /// 例) {"app":["GitHub Desktop.app"]} → ["GitHub Desktop"]
    ///     {"app":["Foo.app",{"target":"..."}]} → ["Foo"]（文字列要素のみ採用）
    static func extractAppNames(fromArtifacts raw: Any?) -> [String] {
        guard let artifacts = raw as? [[String: Any]] else { return [] }
        var names: [String] = []
        for artifact in artifacts {
            guard let apps = artifact["app"] as? [Any] else { continue }
            for case let appName as String in apps where !appName.isEmpty {
                let trimmed = appName.hasSuffix(".app")
                    ? String(appName.dropLast(4))
                    : appName
                if !trimmed.isEmpty { names.append(trimmed) }
            }
        }
        return names
    }
}
