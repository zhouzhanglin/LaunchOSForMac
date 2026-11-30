import AppKit

/// 菜单栏入口：不依赖任何系统权限，始终可用的基础唤起方式。
@MainActor
final class StatusBarController {
    private var item: NSStatusItem?
    private weak var target: AnyObject?
    private let store: AppStore

    init(store: AppStore) { self.store = store }

    func setup(target: AnyObject) {
        self.target = target
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: L("lp.title"))
        item.button?.toolTip = L("lp.tip")
        item.button?.target = target
        item.button?.action = #selector(AppDelegate.toggleLaunchpad(_:))
        item.behavior = [.removalAllowed, .terminationOnRemoval]
        self.item = item
        rebuildMenu(target: target)
    }

    func rebuildMenu(target: AnyObject) {
        let menu = NSMenu()
        let open = NSMenuItem(title: L("act.openlp"), action: #selector(AppDelegate.toggleLaunchpad(_:)), keyEquivalent: "")
        open.target = target
        menu.addItem(open)

        menu.addItem(.separator())
        let apps = Array(store.dockMenuApps().prefix(8))
        if !apps.isEmpty {
            let heading = NSMenuItem(title: L("lp.apps"), action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            for app in apps {
                let entry = NSMenuItem(title: app.displayName, action: #selector(AppDelegate.launchFromMenu(_:)), keyEquivalent: "")
                entry.target = target
                entry.representedObject = app.id
                entry.image = Self.smallIcon(for: app.path)
                menu.addItem(entry)
            }
            menu.addItem(.separator())
        }

        let settings = NSMenuItem(title: L("act.settings"), action: #selector(AppDelegate.openSettingsWindow(_:)), keyEquivalent: ",")
        settings.keyEquivalentModifierMask = .command
        settings.target = target
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("act.quit"), action: #selector(AppDelegate.quitLaunchOS(_:)), keyEquivalent: "q")
        quit.target = target
        menu.addItem(quit)
        item?.menu = menu
    }

    private static func smallIcon(for path: String) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 18, height: 18)
        return image
    }
}
