import AppKit
import SwiftUI

/// 一次鼠标按下后的意图判定。
enum MouseInteraction {
    case idle
    case undecided
    case pageDrag
    case iconDrag
    case longPress
}

/// 显式创建并持有 delegate：本工程没有 Main.storyboard/xib，
/// 若直接把 @main 放在 AppDelegate 上，系统不会实例化 delegate。
@main
@MainActor
enum LaunchOSMain {
    static var retainedDelegate: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        retainedDelegate = delegate
        app.delegate = delegate
        configureMainMenu(app: app, target: delegate)
        app.run()
    }

    private static func configureMainMenu(app: NSApplication, target: AnyObject) {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()

        appMenu.addItem(NSMenuItem(
            title: "关于 LaunchOS",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        ))
        appMenu.addItem(.separator())

        let open = NSMenuItem(title: "打开启动台", action: #selector(AppDelegate.toggleLaunchpad(_:)), keyEquivalent: "k")
        open.keyEquivalentModifierMask = .command
        open.target = target
        appMenu.addItem(open)

        let settings = NSMenuItem(title: "设置…", action: #selector(AppDelegate.openSettingsWindow(_:)), keyEquivalent: ",")
        settings.keyEquivalentModifierMask = .command
        settings.target = target
        appMenu.addItem(settings)

        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(
            title: "退出 LaunchOS",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        app.mainMenu = mainMenu
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = AppStore.shared
    lazy var overlay = OverlayWindowController(store: store)
    lazy var settings = SettingsWindowController(store: store)
    lazy var statusBar = StatusBarController(store: store)
    var coordinator: ActivationCoordinator?
    var hotKeys: HotKeyManager?
    var hotCorner: HotCornerMonitor?
    var keyMonitor: Any?
    var longPressWorkItem: DispatchWorkItem?
    var dragMonitor: Timer?
    /// 拖动翻页的基础距离阈值（点）。
    private static let pageFlipThreshold: CGFloat = 68
    /// 每多拖一秒，阈值额外增加的点数：慢速拖动需要更大的位移才翻页。
    private static let pageFlipThresholdPerSecond: CGFloat = 300

    var pressStart: CGPoint?
    var pressTime: Date = .distantPast
    var pressOnIcon = false
    var pressEntryID: String?
    var pageDragAllowed = false
    /// 页面拖动开始移动的时刻，用于按拖动快慢调整翻页阈值。
    var pageDragStartedAt: Date = .distantPast
    var lastPageDragMoveAt: Date = .distantPast
    var interaction: MouseInteraction = .idle
    var lastAutoPage: Date = .distantPast
    var preferencesObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        AppIconFactory.apply()

        coordinator = ActivationCoordinator(store: store, overlay: overlay, settings: settings)
        store.onHideOverlay = { [weak self] in self?.coordinator?.hide() }
        store.onOpenSettings = { [weak self] in self?.settings.show() }
        store.onShowOverlay = { [weak self] in self?.coordinator?.show() }

        statusBar.setup(target: self)
        installEventMonitor()
        installDragMonitor()

        hotKeys = HotKeyManager { [weak self] in self?.coordinator?.toggle() }
        hotCorner = HotCornerMonitor(
            onTrigger: { [weak self] in self?.coordinator?.toggle() },
            onPermissionHint: { [weak self] hint in self?.store.permissionHint = hint }
        )
        refreshActivation(preferences: store.preferences)
        observePreferenceChanges()
        store.bootstrap()

        // 首次运行主动呈现一次启动台，确保 ⌘R 后立即可见。
        // --open-settings 便于自动化直接检查设置与应用管理界面。
        if CommandLine.arguments.contains("--open-settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.settings.show()
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.coordinator?.show()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func refreshActivation(preferences: Preferences) {
        store.hotKeyStatus = hotKeys?.register(preferences: preferences) ?? L("sta.off")
        hotCorner?.update(enabled: preferences.hotCornerEnabled, corner: preferences.hotCorner)
        statusBar.rebuildMenu(target: self)
    }

    private func observePreferenceChanges() {
        preferencesObserver = NotificationCenter.default.addObserver(
            forName: .launchOSPreferencesChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshActivation(preferences: self.store.preferences)
            }
        }
    }

    private func installEventMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [
                .keyDown, .flagsChanged, .scrollWheel,
                .leftMouseDown, .leftMouseDragged, .leftMouseUp,
            ]
        ) { [weak self] event in
            // 三类鼠标操作统一交给状态机按起点位置、按住时长与移动距离区分，
            // 只旁路观察、不消费事件，点击与右键仍由 SwiftUI/AppKit 正常处理。
            if event.type == .leftMouseDown || event.type == .leftMouseDragged || event.type == .leftMouseUp {
                let press = MousePressInfo(event)
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.handleMousePress(press)
                }
                return event
            }

            if event.type == .scrollWheel {
                let scroll = ScrollEventInfo(event)
                let consumed = MainActor.assumeIsolated { () -> Bool in
                    guard let self, self.overlay.isVisible else { return false }
                    return self.coordinator?.handleScroll(scroll) ?? false
                }
                return consumed ? nil : event
            }

            let info = KeyEventInfo(event)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                if info.isFlagsChanged {
                    self.store.isMarqueeMode = info.flags.contains(.shift) && self.overlay.isVisible
                    return false
                }
                guard self.overlay.isVisible else { return false }
                return self.coordinator?.handleKey(info) == true
            }
            return consumed ? nil : event
        }
    }

    // MARK: - 鼠标交互状态机

    private func handleMousePress(_ press: MousePressInfo) {
        switch press.kind {
        case .down:
            beginPress(with: press)
        case .moved:
            continuePress(with: press)
        case .up:
            endPress()
        case .other:
            break
        }
    }

    private func beginPress(with press: MousePressInfo) {
        let point = topLeftPoint(from: press.location)
        let entryID = overlay.isVisible ? store.gridEntryID(at: point) : nil
        pressStart = point
        pressTime = Date()
        pressOnIcon = entryID != nil
        pressEntryID = entryID
        interaction = .undecided
        pageDragAllowed = overlay.isVisible
            && store.expandedFolderID == nil
            && entryID == nil
        store.isPageDragging = false
        // 长按只在图标上启动；空白处长按不进入删除模式。
        if entryID != nil { scheduleDeleteModeLongPress(for: press) }
    }

    private func continuePress(with press: MousePressInfo) {
        guard let start = pressStart else { return }
        let current = topLeftPoint(from: press.location)
        let dx = current.x - start.x
        let dy = current.y - start.y
        let distance = hypot(dx, dy)
        let elapsed = Date().timeIntervalSince(pressTime)

        // 超过 4pt 才取消长按，避免手抖误判。
        if distance > 4 { cancelDeleteModeLongPress() }

        // 意图一旦确定，本次按下期间锁定，绝不在翻页与图标拖拽之间来回切换。
        switch interaction {
        case .longPress:
            return
        case .pageDrag:
            if pageDragAllowed {
                // 拖动过程中只跟手移动，是否翻页等鼠标松开时再判断。
                let now = Date()
                // 停顿超过 0.15s 视为重新开始拖动，翻页阈值重新计时。
                if now.timeIntervalSince(lastPageDragMoveAt) > 0.15 {
                    pageDragStartedAt = now
                }
                lastPageDragMoveAt = now
                store.pageScroll.offset = dx
            }
            return
        case .iconDrag:
            store.updateManualDrag()
            return
        case .idle, .undecided:
            break
        }

        // 起点在空白：只有横向拖动才翻页。
        if !pressOnIcon {
            if pageDragAllowed, abs(dx) > 8, abs(dx) > abs(dy) {
                interaction = .pageDrag
                store.isPageDragging = true
                pageDragStartedAt = Date()
                lastPageDragMoveAt = pageDragStartedAt
                store.pageScroll.offset = dx
            }
            return
        }

        // 起点在图标：只可能是拖图标或长按，不再改判为页面翻页。
        guard let entryID = pressEntryID, !store.isDeleteMode else { return }
        // 防止误拖：至少按住 0.1 秒且移动超过 10pt 才启动图标拖拽。
        guard elapsed >= 0.10, distance >= 10 else { return }
        store.beginManualDrag(entryID)
        interaction = .iconDrag
        store.updateManualDrag()
    }

    private func endPress() {
        cancelDeleteModeLongPress()
        if interaction == .pageDrag { finishPageDrag() }
        if interaction == .iconDrag { store.finishManualDrag() }
        // 兜底：不管最终判定为哪种交互，页面位移都要还原。
        if store.pageScroll.offset != 0 {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.95)) {
                store.pageScroll.offset = 0
            }
        }
        resetPressState()
    }

    private func scheduleDeleteModeLongPress(for press: MousePressInfo) {
        longPressWorkItem?.cancel()
        guard overlay.isVisible, pressOnIcon else { return }
        let screenHeight = NSScreen.main?.frame.height ?? 1440
        // 排除顶部搜索框与底部页码区，避免长按输入控件误触发。
        guard press.location.y > 100, press.location.y < screenHeight - 150 else { return }

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.overlay.isVisible, self.interaction == .undecided else { return }
            self.store.isDeleteMode = true
            self.interaction = .longPress
        }
        longPressWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: item)
    }

    private func cancelDeleteModeLongPress() {
        longPressWorkItem?.cancel()
        longPressWorkItem = nil
    }

    private func resetPressState() {
        pressStart = nil
        pressEntryID = nil
        pressOnIcon = false
        pageDragAllowed = false
        store.isPageDragging = false
        interaction = .idle
    }

    /// 窗口坐标（原点左下）转 SwiftUI 窗口坐标（原点左上）。
    private func topLeftPoint(from windowPoint: CGPoint) -> CGPoint {
        let height = NSScreen.main?.frame.height ?? 1440
        return CGPoint(x: windowPoint.x, y: height - windowPoint.y)
    }

    private func finishPageDrag() {
        guard store.isPageDragging else { return }
        // 鼠标松开时才判断是否翻页：位移超过阈值就翻，否则弹回原位。
        // 拖得越久（越慢）需要的距离越大，快速轻甩更容易翻页。
        let dx = store.pageScroll.offset
        let duration = Date().timeIntervalSince(pageDragStartedAt)
        let threshold = Self.pageFlipThreshold
            + CGFloat(min(max(duration, 0), 2.5)) * Self.pageFlipThresholdPerSecond
        if dx < -threshold {
            store.changePage(1)
        } else if dx > threshold {
            store.changePage(-1)
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.95)) {
            store.pageScroll.offset = 0
        }
    }

    /// 拖拽应用靠近屏幕边缘时自动翻页，带节流与超时兜底。
    private func installDragMonitor() {
        dragMonitor = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // 鼠标已松开但页面位移仍有残留时强制还原（mouseUp 丢失的兜底）。
                if NSEvent.pressedMouseButtons & 1 == 0, self.store.pageScroll.offset != 0 {
                    withAnimation(.easeInOut(duration: 0.32)) {
                        self.store.pageScroll.offset = 0
                    }
                }
                guard self.store.isDraggingItem, self.overlay.isVisible else { return }
                if Date().timeIntervalSince(self.store.dragStartedAt) > 12 {
                    self.store.endDrag()
                    return
                }
                // 拖动中即使鼠标静止，也持续刷新目标与边缘翻页；
                // 若手势回调丢失，这里会在鼠标松开后完成放置。
                self.store.updateManualDrag()
            }
        }
    }
}
