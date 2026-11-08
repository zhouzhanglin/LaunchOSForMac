import AppKit
import Foundation

/// 从 NSEvent 提取的可安全跨隔离边界传递的按键信息。
struct KeyEventInfo: Sendable {
    let keyCode: UInt16
    let modifierFlagsRawValue: UInt
    let isFlagsChanged: Bool

    init(_ event: NSEvent) {
        keyCode = event.keyCode
        modifierFlagsRawValue = event.modifierFlags.rawValue
        isFlagsChanged = event.type == .flagsChanged
    }

    var flags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifierFlagsRawValue)
    }
}

/// 滚动事件的可安全传递摘要，用于鼠标滚轮与触控板翻页。
struct ScrollEventInfo: Sendable {
    let deltaX: Double
    let deltaY: Double
    let hasPreciseScrollingDeltas: Bool
    let isDirectionInvertedFromDevice: Bool
    let didBegin: Bool
    let didEnd: Bool
    let isMomentum: Bool

    init(_ event: NSEvent) {
        deltaX = event.scrollingDeltaX
        deltaY = event.scrollingDeltaY
        hasPreciseScrollingDeltas = event.hasPreciseScrollingDeltas
        isDirectionInvertedFromDevice = event.isDirectionInvertedFromDevice
        didBegin = event.phase.contains(.began)
        didEnd = event.phase.contains(.ended) || event.phase.contains(.cancelled)
        isMomentum = !event.momentumPhase.isEmpty
    }
}

/// 鼠标按下/拖动/抬起的轻量摘要，用于旁路检测长按进入删除模式。
/// 通过事件监听而非 SwiftUI 长按手势，避免占用拖拽手势。
struct MousePressInfo: Sendable {
    enum Kind: Sendable {
        case down
        case moved
        case up
        case other
    }

    let kind: Kind
    let location: CGPoint

    init(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            kind = .down
        case .leftMouseDragged, .rightMouseDragged:
            kind = .moved
        case .leftMouseUp:
            kind = .up
        default:
            kind = .other
        }
        location = event.locationInWindow
    }
}

extension Notification.Name {
    static let launchOSOverlayShown = Notification.Name("LaunchOS.overlayShown")
    static let launchOSHotKey = Notification.Name("LaunchOS.hotKey")
    static let launchOSHotCorner = Notification.Name("LaunchOS.hotCorner")
    static let launchOSPreferencesChanged = Notification.Name("LaunchOS.preferencesChanged")
}

/// 统一显示/隐藏语义与键盘分层取消，避免各唤起入口各自处理状态。
@MainActor
final class ActivationCoordinator {
    private let store: AppStore
    private let overlay: OverlayWindowController
    private let settings: SettingsWindowController
    private var scrollAccumulator: CGFloat = 0
    private var lastScrollPageAt: Date = .distantPast

    init(store: AppStore, overlay: OverlayWindowController, settings: SettingsWindowController) {
        self.store = store
        self.overlay = overlay
        self.settings = settings
    }

    func show() {
        settings.hideIfNeeded()
        overlay.show()
    }

    func hide() {
        overlay.hide()
        // 等淡出动画结束再清理状态，避免关闭过程中网格内容突然跳变。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            guard let self, !self.overlay.isVisible else { return }
            self.store.query = ""
            self.store.expandedFolderID = nil
            self.store.isDeleteMode = false
            self.store.clearSelection()
        }
    }

    func toggle() {
        overlay.isVisible ? hide() : show()
    }

    func openSettings() {
        hide()
        settings.show()
    }

    /// 返回 true 表示按键已被消费，不再传递给控件。
    func handleKey(_ info: KeyEventInfo) -> Bool {
        let flags = info.flags.intersection(.deviceIndependentFlagsMask)
        let keyCode = info.keyCode

        if flags.contains(.command) {
            switch keyCode {
            case 123: store.changePage(-1); return true
            case 124: store.changePage(1); return true
            case 43: openSettings(); return true
            case 0: store.selectAllVisible(); return true
            case 12: NSApp.terminate(nil); return true
            default: break
            }
        }

        switch keyCode {
        case 53: // Esc
            store.endDrag()
            if store.handleEscape() { return true }
            hide()
            return true
        case 36: // Return
            store.handleEnter()
            return true
        case 123: store.navigate(dx: -1, dy: 0); return true
        case 124: store.navigate(dx: 1, dy: 0); return true
        case 125: store.navigate(dx: 0, dy: 1); return true
        case 126: store.navigate(dx: 0, dy: -1); return true
        case 49: // Space：无搜索内容时保持搜索框输入，不拦截
            return false
        default:
            return false
        }
    }

    /// 分页模式下用滚轮或触控板滑动翻页；按累计量触发，并用短节流控制节奏。
    /// 返回 true 表示事件已被消费。
    func handleScroll(_ info: ScrollEventInfo) -> Bool {
        // 文件夹展开时把滚轮让给面板内部的 ScrollView。
        // 若拖拽状态因手势回调丢失而残留，先清理，避免滚轮翻页被永久禁用。
        if store.isDraggingItem, NSEvent.pressedMouseButtons & 1 == 0 {
            store.cancelManualDrag()
        }

        guard store.expandedFolderID == nil,
              !store.isDraggingItem,
              store.preferences.browseMode == .paged,
              !store.isSearching,
              store.pageCount > 1 else { return false }

        if info.didBegin { scrollAccumulator = 0 }
        if info.didEnd { scrollAccumulator = 0 }
        guard !info.isMomentum else { return true }

        let delta = abs(info.deltaY) >= abs(info.deltaX) ? info.deltaY : info.deltaX
        guard delta != 0 else { return true }

        let precise = info.hasPreciseScrollingDeltas
        // 阈值与节流都放宽：鼠标滚轮一格即翻页，触控板小幅滑动也能翻，
        // 连续滚动时保留累计量，不会在节流窗口内被吞掉。
        let threshold: CGFloat = precise ? 10 : 0.6
        let interval: TimeInterval = precise ? 0.22 : 0.12
        scrollAccumulator += delta
        guard abs(scrollAccumulator) >= threshold else { return true }
        guard Date().timeIntervalSince(lastScrollPageAt) > interval else { return true }

        // 统一为「设备向下滚 / 向左滑 = 下一页」：
        // 自然滚动开启时 delta 为负，关闭时为正，需要用 isDirectionInvertedFromDevice 校正。
        let deviceForward = info.isDirectionInvertedFromDevice
            ? scrollAccumulator < 0
            : scrollAccumulator > 0
        let forward = store.preferences.pageScrollReversed ? !deviceForward : deviceForward
        store.changePage(forward ? 1 : -1)
        lastScrollPageAt = Date()
        scrollAccumulator = 0
        return true
    }
}
