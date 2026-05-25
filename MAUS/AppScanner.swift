import Foundation

struct AppScanner {

    // スキャン対象ディレクトリ
    static let searchDirs: [URL] = {
        var dirs = [URL(fileURLWithPath: "/Applications")]
        // ~/Applications（ユーザーインストール）
        let userApps = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications")
        if FileManager.default.fileExists(atPath: userApps.path) {
            dirs.append(userApps)
        }
        // /Library/Input Methods（Google 日本語入力・ATOK 等のサードパーティ IME）
        // ※ /Applications に置かれているエイリアスではなく実体をスキャンする
        let inputMethods = URL(fileURLWithPath: "/Library/Input Methods")
        if FileManager.default.fileExists(atPath: inputMethods.path) {
            dirs.append(inputMethods)
        }
        return dirs
    }()

    /// /Applications をスキャンして AppInfo の配列を返す
    /// - 直下の .app を収集
    /// - 直下のサブフォルダ内の .app も収集（Adobe 系など /Applications/Adobe Photoshop 2024/*.app）
    /// - ただしサブフォルダ内の .framework や .app/Contents は再帰しない
    static func scan() -> [AppInfo] {
        var seen = Set<String>()   // bundleID 重複除去
        var result: [AppInfo] = []

        for dir in searchDirs {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: .skipsHiddenFiles
            )) ?? []

            for entry in entries {
                if entry.pathExtension == "app" {
                    // 直下の .app
                    if let info = readApp(at: entry), seen.insert(info.bundleID).inserted {
                        result.append(info)
                    }
                } else {
                    // サブフォルダ → 1階層だけ掘る（Adobe 等）
                    let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                    guard isDir else { continue }
                    let sub = (try? FileManager.default.contentsOfDirectory(
                        at: entry,
                        includingPropertiesForKeys: nil,
                        options: .skipsHiddenFiles
                    )) ?? []
                    for subEntry in sub where subEntry.pathExtension == "app" {
                        if let info = readApp(at: subEntry), seen.insert(info.bundleID).inserted {
                            result.append(info)
                        }
                    }
                }
            }
        }
        return result
    }

    private static func readApp(at url: URL) -> AppInfo? {
        // Finder エイリアス・シンボリックリンクはスキップ
        // （Google 日本語入力等が /Applications に置くショートカットを除外する）
        let resVals = try? url.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey])
        if resVals?.isAliasFile == true || resVals?.isSymbolicLink == true { return nil }

        let plistURL = url
            .appendingPathComponent("Contents")
            .appendingPathComponent("Info.plist")

        guard
            let data  = try? Data(contentsOf: plistURL),
            let plist = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil
            ) as? [String: Any],
            let bundleID = plist["CFBundleIdentifier"] as? String, !bundleID.isEmpty,
            let version  = plist["CFBundleShortVersionString"] as? String, !version.isEmpty,
            // Apple純正アプリはSoftware Updateが管理するので除外
            !bundleID.hasPrefix("com.apple.")
        else { return nil }

        let build = (plist["CFBundleVersion"] as? String ?? "")
            .trimmingCharacters(in: .whitespaces)

        // 表示名: FileManager.displayName(atPath:) で Finder と同じ名前を取得する。
        // CFBundleDisplayName・InfoPlist.strings のローカライズ名を反映し、
        // .app 拡張子も自動で除去してくれる。
        let rawDisplayName = FileManager.default.displayName(atPath: url.path)
        // displayName が ".app" を残す場合（稀）に備えて除去
        let name = rawDisplayName.hasSuffix(".app")
            ? String(rawDisplayName.dropLast(4))
            : rawDisplayName

        // Sparkle フィード URL（SUFeedURL または SUUpdateURL）
        let feedString = (plist["SUFeedURL"] as? String)
            ?? (plist["SUUpdateURL"] as? String)
            ?? ""
        let sparkleURL = feedString.isEmpty ? nil : URL(string: feedString)

        // _MASReceipt の存在で App Store 経由と判定
        let receiptPath = url
            .appendingPathComponent("Contents/_MASReceipt/receipt")
        let isMAS = FileManager.default.fileExists(atPath: receiptPath.path)

        // Electron Framework の存在か Resources 内の .asar でエレクトロン製アプリを判定
        let electronFramework = url.appendingPathComponent(
            "Contents/Frameworks/Electron Framework.framework")
        let resourcesDir = url.appendingPathComponent("Contents/Resources")
        let hasElectronFramework = FileManager.default.fileExists(atPath: electronFramework.path)
        let hasAsar = (try? FileManager.default.contentsOfDirectory(atPath: resourcesDir.path))?
            .contains { $0.hasSuffix(".asar") } ?? false
        let isElectron = hasElectronFramework || hasAsar

        return AppInfo(
            name:        name,
            path:        url,
            bundleID:    bundleID,
            version:     version.trimmingCharacters(in: .whitespaces),
            buildNumber: build,
            sparkleURL:  sparkleURL,
            isMAS:       isMAS,
            isElectron:  isElectron
        )
    }
}
