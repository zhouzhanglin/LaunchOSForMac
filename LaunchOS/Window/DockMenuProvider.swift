import AppKit

@MainActor
enum DockMenuProvider {
    static func menu(target: AnyObject) -> NSMenu {
        let menu = NSMenu()

        let open = NSMenuItem(
            title: "打开启动台",
            action: #selector(AppDelegate.toggleLaunchpad(_:)),
            keyEquivalent: ""
        )
        open.target = target
        menu.addItem(open)

        let settings = NSMenuItem(
            title: "设置…",
            action: #selector(AppDelegate.openSettingsWindow(_:)),
            keyEquivalent: ""
        )
        settings.target = target
        menu.addItem(settings)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "退出 LaunchOS",
            action: #selector(AppDelegate.quitLaunchOS(_:)),
            keyEquivalent: ""
        )
        quit.target = target
        menu.addItem(quit)
        return menu
    }
}
