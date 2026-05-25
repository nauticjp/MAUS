import AppKit
import SwiftUI

// MARK: - PanelPresenter
// メニューバーポップオーバーとは独立したフローティングパネルを管理する。
// .sheet() と違い、ポップオーバーと重ならず、ポップオーバーを閉じても残らない。

@MainActor
final class PanelPresenter {
    static let shared = PanelPresenter()
    private var panels: [String: NSPanel] = [:]

    func show<Content: View>(
        id: String,
        title: String,
        width: CGFloat = 420,
        height: CGFloat = 520,
        minWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        // すでに表示中なら前面に出すだけ
        if let panel = panels[id], panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.isFloatingPanel = false
        panel.level = .normal
        panel.hidesOnDeactivate = false
        if let mw = minWidth, let mh = minHeight {
            panel.minSize = NSSize(width: mw, height: mh)
        }
        panel.contentViewController = NSHostingController(rootView: content())
        // NSHostingController がコンテンツ都合でウィンドウを縮小しないよう
        // contentViewController を設定した後に明示的にサイズを強制する。
        panel.setContentSize(NSSize(width: width, height: height))

        // メニューバーが表示されているスクリーンの上部中央に配置する
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                  ?? NSScreen.main
                  ?? NSScreen.screens[0]
        let sf = screen.visibleFrame
        panel.layoutIfNeeded()
        let panelHeight = panel.frame.height
        let origin = NSPoint(
            x: sf.midX - width / 2,
            y: sf.maxY - panelHeight - 40   // 上端から40pt下
        )
        panel.setFrameOrigin(origin)

        panels[id] = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
