import AppKit

@MainActor
enum DockMenuProvider {
    static func menu(target: AnyObject) -> NSMenu {
        let menu = NSMenu()

        let open = NSMenuItem(
            title: L("act.openlp"),
            action: #selector(AppDelegate.toggleLaunchpad(_:)),
            keyEquivalent: ""
        )
        open.target = target
        menu.addItem(open)

        let settings = NSMenuItem(
            title: L("act.settings"),
            action: #selector(AppDelegate.openSettingsWindow(_:)),
            keyEquivalent: ""
        )
        settings.target = target
        menu.addItem(settings)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: L("act.quit"),
            action: #selector(AppDelegate.quitLaunchOS(_:)),
            keyEquivalent: ""
        )
        quit.target = target
        menu.addItem(quit)
        return menu
    }
}
