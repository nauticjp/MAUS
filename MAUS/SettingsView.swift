import SwiftUI
import ServiceManagement

// MARK: - SettingsView

struct SettingsView: View {
    var body: some View {
        VStack(spacing: 0) {
            TabView {
                GeneralTabView()
                    .tabItem { Label("settings.tab.general", systemImage: "gearshape") }

                AdvancedTabView()
                    .tabItem { Label("settings.tab.advanced", systemImage: "wrench.and.screwdriver") }
            }
            .padding(.top, 8)

            Divider()

            HStack {
                Spacer()
                Button(String(localized: "alert.ok")) {
                    NSApplication.shared.keyWindow?.close()
                }
                .keyboardShortcut(.defaultAction)
                .padding()
            }
        }
        .frame(width: 480)
    }
}

// MARK: - MAUS 自己更新の状態

private enum MAUSUpdateState: Equatable {
    case idle
    case checking
    case upToDate(String)
    case available(String, URL)
    case error

    static func == (lhs: MAUSUpdateState, rhs: MAUSUpdateState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.checking, .checking), (.error, .error): return true
        case (.upToDate(let a), .upToDate(let b)): return a == b
        case (.available(let a, _), .available(let b, _)): return a == b
        default: return false
        }
    }
}

// MARK: - General Tab

private struct GeneralTabView: View {

    @AppStorage("checkIntervalHours")      private var checkIntervalHours      = 3
    @AppStorage("notificationsEnabled")   private var notificationsEnabled    = true
    @AppStorage("preferredLanguage")      private var preferredLanguage       = "system"
    @State private var showRestartNote    = false
    @State private var mausUpdateState: MAUSUpdateState = .idle
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            // ── チェック間隔 ──────────────────────────────────────
            Section {
                Picker(String(localized: "settings.interval.label"), selection: $checkIntervalHours) {
                    ForEach([1, 3, 6, 12, 24], id: \.self) { h in
                        Text(intervalLabel(h)).tag(h)
                    }
                }
                .onChange(of: checkIntervalHours) {
                    NotificationCenter.default.post(name: .settingsDidChange, object: nil)
                }
            } header: {
                Text("settings.section.interval", bundle: .main)
            }

            // ── 起動 ─────────────────────────────────────────────
            Section {
                Toggle(String(localized: "settings.launchAtLogin"), isOn: launchAtLoginBinding)
            } header: {
                Text("settings.section.launch", bundle: .main)
            }

            // ── 通知 ─────────────────────────────────────────────
            Section {
                Toggle(String(localized: "settings.notifications.enable"), isOn: $notificationsEnabled)
            } header: {
                Text("settings.section.notifications", bundle: .main)
            }

            // ── MAUS アップデート ──────────────────────────────────
            Section {
                HStack(spacing: 8) {
                    Button(String(localized: "settings.checkForUpdates")) {
                        Task { await checkForMAUSUpdate() }
                    }
                    .disabled(mausUpdateState == .checking)

                    if mausUpdateState == .checking {
                        ProgressView().controlSize(.small)
                    }
                }

                switch mausUpdateState {
                case .idle:
                    EmptyView()
                case .checking:
                    EmptyView()
                case .upToDate(let ver):
                    Label(String(format: String(localized: "settings.mausUpToDate"), ver),
                          systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.green)
                case .available(let ver, let url):
                    HStack {
                        Label(String(format: String(localized: "settings.mausUpdateAvailable"), ver),
                              systemImage: "arrow.up.circle.fill")
                            .font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button(String(localized: "row.releaseNotes.help")) { openURL(url) }
                            .font(.caption)
                    }
                case .error:
                    Label(String(localized: "settings.mausUpdateError"),
                          systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("settings.section.mausUpdate", bundle: .main)
            }

            // ── 言語 ─────────────────────────────────────────────
            Section {
                Picker(String(localized: "settings.language.label"), selection: $preferredLanguage) {
                    Text("settings.language.system", bundle: .main).tag("system")
                    Text("日本語").tag("ja")
                    Text("English").tag("en")
                    Text("Deutsch").tag("de")
                    Text("Français").tag("fr")
                    Text("中文（简体）").tag("zh-Hans")
                    Text("Español").tag("es")
                }
                .onChange(of: preferredLanguage) { _, newVal in
                    applyLanguage(newVal)
                    showRestartNote = true
                }
                if showRestartNote {
                    HStack {
                        Label(String(localized: "settings.language.restartNote"),
                              systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button(restartNowLabel(for: preferredLanguage)) { restartApp() }
                            .font(.caption)
                    }
                }
            } header: {
                Text("settings.section.language", bundle: .main)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Helpers

    private func checkForMAUSUpdate() async {
        mausUpdateState = .checking
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        guard let result = await UpdateChecker.checkGitHub(repo: UpdateChecker.selfRepo) else {
            mausUpdateState = .error
            return
        }
        if UpdateChecker.isNewer(installed: current, latest: result.version) {
            let url = result.releaseNotesURL
                   ?? URL(string: "https://github.com/\(UpdateChecker.selfRepo)/releases")!
            mausUpdateState = .available(result.version, url)
        } else {
            mausUpdateState = .upToDate(current)
        }
    }

    private func intervalLabel(_ hours: Int) -> String {
        let fmt = DateComponentsFormatter()
        fmt.allowedUnits = [.hour]
        fmt.unitsStyle = .full
        return fmt.string(from: TimeInterval(hours * 3_600)) ?? "\(hours)h"
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { SMAppService.mainApp.status == .enabled },
            set: { newValue in
                do {
                    if newValue { try SMAppService.mainApp.register() }
                    else        { try SMAppService.mainApp.unregister() }
                } catch {}
            }
        )
    }

    private func applyLanguage(_ code: String) {
        if code == "system" {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            var langs = [code]
            if code != "ja" { langs.append("ja") }
            UserDefaults.standard.set(langs, forKey: "AppleLanguages")
        }
    }

    private func restartNowLabel(for code: String) -> String {
        let langCode = code == "system"
            ? (Locale.current.language.languageCode?.identifier ?? "en")
            : code
        guard let path   = Bundle.main.path(forResource: langCode, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return String(localized: "settings.restartNow")
        }
        return bundle.localizedString(forKey: "settings.restartNow", value: "", table: "Localizable")
    }

    private func restartApp() {
        let url    = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { NSApp.terminate(nil) }
    }
}

// MARK: - Advanced Tab

private struct AdvancedTabView: View {

    @AppStorage("showReleaseNotesButton") private var showReleaseNotesButton = true
    @AppStorage("showSnoozeButton")       private var showSnoozeButton       = true
    @AppStorage("customSelfManagedPrefixes") private var customPrefixesRaw = ""
    @State private var newPrefix = ""

    // JSON 配列として保存・復元する
    private var customPrefixes: [String] {
        guard
            let data = customPrefixesRaw.data(using: .utf8),
            let list = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return list
    }

    private func save(_ list: [String]) {
        guard
            let data = try? JSONEncoder().encode(list),
            let str  = String(data: data, encoding: .utf8)
        else { return }
        customPrefixesRaw = str
    }

    var body: some View {
        VStack(spacing: 0) {
        Form {
            // ── ボタン表示 ────────────────────────────────────────
            Section {
                Toggle(String(localized: "settings.showReleaseNotesButton"), isOn: $showReleaseNotesButton)
                Toggle(String(localized: "settings.showSnoozeButton"),       isOn: $showSnoozeButton)
            } header: {
                Text("settings.section.buttons", bundle: .main)
            }

            Section {
                // 組み込みプレフィックス（読み取り専用）
                VStack(alignment: .leading, spacing: 4) {
                    Text("settings.selfManaged.builtin", bundle: .main)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(UpdateChecker.builtinSelfUpdatingPrefixes, id: \.self) { p in
                        Text(p)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)

                // カスタムプレフィックス
                ForEach(customPrefixes, id: \.self) { p in
                    HStack {
                        Text(p).font(.system(size: 12, design: .monospaced))
                        Spacer()
                        Button {
                            removePrefix(p)
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 追加フィールド
                HStack {
                    TextField("com.example.", text: $newPrefix)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(.roundedBorder)
                    Button(String(localized: "settings.selfManaged.add")) { addPrefix() }
                        .disabled(newPrefix.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("settings.section.selfManaged", bundle: .main)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        Spacer()
        } // VStack
    }

    private func addPrefix() {
        let p = newPrefix.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty, !customPrefixes.contains(p) else { return }
        save(customPrefixes + [p])
        newPrefix = ""
    }

    private func removePrefix(_ p: String) {
        save(customPrefixes.filter { $0 != p })
    }
}

// MARK: - Notification name

extension Notification.Name {
    static let settingsDidChange = Notification.Name("MAUS.settingsDidChange")
}
