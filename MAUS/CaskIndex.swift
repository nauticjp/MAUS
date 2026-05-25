import Foundation

// MARK: - CaskEntry

struct CaskEntry: Sendable {
    let token: String
    let version: String
    let appcastURL: URL?
    let homepageURL: URL?
    /// "owner/repo" 形式。homepage または ダウンロード URL から抽出。nil = GitHub 不明
    let githubRepo: String?
}

// MARK: - CaskIndex

/// Homebrew Cask のデータベース（formulae.brew.sh）を
/// bundle_id・アプリ名・トークン の3軸でインデックス化してキャッシュする。
actor CaskIndex {
    static let shared = CaskIndex()

    private var byBundleID: [String: CaskEntry] = [:]  // "com.google.Chrome" → entry
    private var byName:     [String: CaskEntry] = [:]  // "google chrome"     → entry
    private var byToken:    [String: CaskEntry] = [:]  // "google-chrome"     → entry
    private var loaded = false

    private let apiURL   = URL(string: "https://formulae.brew.sh/api/cask.json")!
    private let cacheTTL: TimeInterval = 86400  // 24 時間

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
        return nil
    }

    func loadIfNeeded() async {
        guard !loaded else { return }
        loaded = true

        if let cached = loadFromCache() {
            byBundleID = cached.byBundleID
            byName     = cached.byName
            byToken    = cached.byToken
            return
        }
        await fetchFromRemote()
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
        return dir.appendingPathComponent("cask_index_v3.json")   // v3: githubRepo 追加
    }

    private func loadFromCache() -> CacheData? {
        let url = cacheFileURL
        guard
            FileManager.default.fileExists(atPath: url.path),
            let attrs    = try? FileManager.default.attributesOfItem(atPath: url.path),
            let modified = attrs[.modificationDate] as? Date,
            Date().timeIntervalSince(modified) < cacheTTL,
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
            for bid in parseBundleIDs(from: cask["bundle_ids"]) where !bid.isEmpty {
                newByBundleID[bid]   = entry
                cacheByBundleID[bid] = dict
            }

            // 2. name でインデックス
            for name in names where !name.isEmpty {
                let key = name.lowercased()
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
}
