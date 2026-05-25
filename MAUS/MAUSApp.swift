import SwiftUI

@main
struct MAUSApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // UI はすべて AppDelegate の NSStatusItem + NSPopover で管理。
        // SwiftUI App には最低1つのシーンが必要なため空の Settings を置く。
        Settings { EmptyView() }
    }
}
