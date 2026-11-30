import AppKit
import SwiftUI

/// 标准 macOS 设置窗口；与全屏浮层分离，避免焦点争抢。
@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let store: AppStore

    init(store: AppStore) { self.store = store }

    func hideIfNeeded() {
        window?.orderOut(nil)
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1080, height: 760),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = L("set.title")
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 900, height: 560)
            window.center()
            window.contentViewController = NSHostingController(
                rootView: SettingsView().environmentObject(store)
            )
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        store.ensureSizes()
    }
}
