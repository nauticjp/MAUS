import AppKit
import SwiftUI
import Combine

// MARK: - AppDelegate（NSStatusItem + NSPopover でメニューバーを管理）

final class AppDelegate: NSObject, NSApplicationDelegate {

    // MARK: - Properties

    let checker = UpdateChecker()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 多重起動防止
        // forceTerminate() (SIGKILL) で即時に旧インスタンスを消し、
        // status item が OS から取り除かれるまで少し待ってから自分を立ち上げる
        let others = NSRunningApplication.runningApplications(
            withBundleIdentifier: Bundle.main.bundleIdentifier ?? ""
        ).filter { $0 != NSRunningApplication.current }

        if !others.isEmpty {
            others.forEach { $0.forceTerminate() }
            // 旧インスタンスの NSStatusItem が消えるのを待つ（UI スレッドは起動前なので sleep 可）
            Thread.sleep(forTimeInterval: 0.35)
        }

        // ツールチップの初回表示までの遅延を短縮（デフォルト約 1500ms → 500ms）
        UserDefaults.standard.set(500, forKey: "NSInitialToolTipDelay")

        setupStatusItem()
        setupPopover()
        observeChecker()

        Task { await checker.check() }
    }

    // MARK: - NSStatusItem セットアップ

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }

        // 左クリック・右クリック両方をアクションで受け取る
        button.target = self
        button.action = #selector(handleClick(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])

        updateButtonAppearance()
    }

    // MARK: - NSPopover セットアップ

    private func setupPopover() {
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates  = true
        popover.contentViewController = NSHostingController(
            rootView: MenuBarView().environmentObject(checker)
        )
    }

    // MARK: - コンテキストメニュー生成

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()

        // 設定
        let settingsItem = NSMenuItem(
            title: NSLocalizedString("menu.settings", comment: ""),
            action: #selector(showSettingsPanel),
            keyEquivalent: ","
        )
        settingsItem.keyEquivalentModifierMask = .command
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        // 終了
        let quitItem = NSMenuItem(
            title: NSLocalizedString("footer.quit", comment: ""),
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = .command
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    // MARK: - UpdateChecker を監視してボタン表示を更新

    private func observeChecker() {
        checker.$updates
            .combineLatest(checker.$isChecking)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in self?.updateButtonAppearance() }
            .store(in: &cancellables)
    }

    private func updateButtonAppearance() {
        guard let button = statusItem?.button else { return }

        let count = checker.updates.count

        if let icon = NSImage(named: "MenuBarIcon") {
            icon.isTemplate = true
            icon.size = NSSize(width: 18, height: 18)
            button.image = icon
        }

        if count > 0 {
            // \u{2009} = thin space（通常スペースより約 1/3 幅）でアイコンと数字を近づける
            button.title            = "\u{2009}\(count)"
            button.imagePosition    = .imageLeft
            button.contentTintColor = .controlAccentColor
        } else {
            button.title            = ""
            button.imagePosition    = .imageOnly
            button.contentTintColor = .labelColor
        }
    }

    // MARK: - クリックハンドラ（左 / 右 を pressedMouseButtons で判定）

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        // pressedMouseButtons: bit0 = 左ボタン, bit1 = 右ボタン
        if NSEvent.pressedMouseButtons & (1 << 1) != 0 {
            // 右クリック
            if popover.isShown { popover.performClose(nil) }
            showContextMenu(from: sender)
        } else {
            // 左クリック
            if popover.isShown {
                popover.performClose(nil)
            } else {
                popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
                popover.contentViewController?.view.window?.makeKey()
            }
        }
    }

    // MARK: - 右クリックコンテキストメニュー

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = buildContextMenu()
        let point = NSPoint(x: 0, y: button.frame.height)
        menu.popUp(positioning: nil, at: point, in: button)
    }

    // MARK: - Actions

    @objc private func showSettingsPanel() {
        PanelPresenter.shared.show(
            id: "settings",
            title: NSLocalizedString("menu.settings", comment: ""),
            width: 480
        ) { SettingsView() }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
