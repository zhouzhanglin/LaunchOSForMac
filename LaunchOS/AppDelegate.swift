import AppKit
import Foundation

extension AppDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        hotCorner?.stop()
        hotKeys?.unregister()
        dragMonitor?.invalidate()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let preferencesObserver { NotificationCenter.default.removeObserver(preferencesObserver) }
        store.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        coordinator?.toggle()
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        DockMenuProvider.menu(target: self)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        // OverlayWindowController 已监听同一通知并重算窗口 frame。
    }

    @objc func toggleLaunchpad(_ sender: Any?) {
        coordinator?.toggle()
    }

    @objc func openSettingsWindow(_ sender: Any?) {
        coordinator?.openSettings()
    }

    @objc func quitLaunchOS(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    @objc func launchFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let app = store.appByID[id] else { return }
        store.launch(app)
    }
}
