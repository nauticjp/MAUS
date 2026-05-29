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

        // システム全体の外観（ライト/ダーク）変更を監視する。
        NSApp.publisher(for: \.effectiveAppearance)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateButtonAppearance() }
            .store(in: &cancellables)

        // button.effectiveAppearance は壁紙の色に応じてメニューバーの明暗が切り替わると
        // NSApp.effectiveAppearance とは独立して変化する。
        // 両方を監視しないと「ダーク壁紙 → ライト壁紙」に戻した際にアイコンが白のままになる。
        if let button = statusItem?.button {
            button.publisher(for: \.effectiveAppearance)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.updateButtonAppearance() }
                .store(in: &cancellables)
        }
    }

    private func updateButtonAppearance() {
        guard let button = statusItem?.button else { return }

        let count = checker.updates.count

        // アイコンは常に外観（ライト/ダーク）に応じた白/黒で描画する。
        // contentTintColor を使うとアイコンまでアクセントカラーに染まるため nil 固定。
        button.image            = makeMenuBarIcon(for: button.effectiveAppearance)
        button.contentTintColor = nil

        if count > 0 {
            // \u{2009} = thin space でアイコンと数字を近づける。
            // アイコンと同じ色（ライト: 黒 / ダーク: 白）で数字を描画する。
            let isDark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let textColor: NSColor = isDark ? .white : .black
            let attrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: textColor,
                .font: NSFont.menuBarFont(ofSize: 0),
            ]
            button.attributedTitle = NSAttributedString(
                string: "\u{2009}\(count)", attributes: attrs
            )
            button.imagePosition = .imageLeft
        } else {
            button.attributedTitle = NSAttributedString(string: "")
            button.imagePosition   = .imageOnly
        }
    }

    /// NSBezierPath でダウンロードアイコンを描画する。
    /// SVG isTemplate は macOS バージョンや壁紙の条件によって自動反転が失敗することがあるため、
    /// effectiveAppearance を直接参照して stroke 色を決定するプログラム描画に変更。
    /// アクセントカラーはアイコンには使わず、カウント数字（attributedTitle）にのみ適用する。
    private func makeMenuBarIcon(for appearance: NSAppearance) -> NSImage {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        // メニューバーの明暗に合わせて白/黒を切り替える。アクセントカラーは使わない。
        let strokeColor: NSColor = isDark ? .white : .black
        let size = NSSize(width: 18, height: 18)

        let image = NSImage(size: size, flipped: false) { rect in
            // SVG 座標系 (0,0)=左上、NSImage 座標系 (0,0)=左下 のため Y を反転する。
            // 元 SVG: viewBox="0 0 512 512"
            // scale: rect.width / 512
            let s = rect.width / 512.0

            // Y 反転ヘルパー: SVG の y → NSImage の y
            func y(_ svgY: CGFloat) -> CGFloat { rect.height - svgY * s }

            let path = NSBezierPath()
            path.lineWidth      = 48 * s
            path.lineCapStyle   = .round
            path.lineJoinStyle  = .round

            // 縦線: M256,110 L256,330
            path.move(to: NSPoint(x: 256 * s, y: y(110)))
            path.line(to: NSPoint(x: 256 * s, y: y(330)))

            // 矢印の傘: M150,224 L256,330 L362,224
            path.move(to: NSPoint(x: 150 * s, y: y(224)))
            path.line(to: NSPoint(x: 256 * s, y: y(330)))
            path.line(to: NSPoint(x: 362 * s, y: y(224)))

            // 受け線: M130,410 L382,410
            path.move(to: NSPoint(x: 130 * s, y: y(410)))
            path.line(to: NSPoint(x: 382 * s, y: y(410)))

            strokeColor.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = false
        return image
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
