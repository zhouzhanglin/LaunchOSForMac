import AppKit
import SwiftUI

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 复用的全屏透明浮层；显示/隐藏不反复创建窗口，屏幕参数变化时重算 frame。
@MainActor
final class OverlayWindowController {
    private let store: AppStore
    private var panel: KeyablePanel?
    private var screenObserver: NSObjectProtocol?
    private var pendingHide: DispatchWorkItem?
    private var isHiding = false

    init(store: AppStore) {
        self.store = store
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.updateFrame() }
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    var isVisible: Bool { panel?.isVisible == true }

    func show() {
        pendingHide?.cancel()
        pendingHide = nil
        isHiding = false

        if panel == nil { createPanel() }
        updateFrame()

        // 先回到隐藏态首帧，再在下一个 runloop 打开，确保淡入/缩放动画生效。
        store.overlayPresented = false
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if !store.preferences.rememberPage { store.setCurrentPage(0) }
        NotificationCenter.default.post(name: .launchOSOverlayShown, object: nil)

        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isHiding else { return }
            self.store.overlayPresented = true
        }
    }

    func hide() {
        guard let panel, panel.isVisible, !isHiding else { return }
        isHiding = true
        store.overlayPresented = false

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.panel?.orderOut(nil)
            self.isHiding = false
            self.pendingHide = nil
        }
        pendingHide = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26, execute: item)
    }

    func toggle() {
        if isHiding || !isVisible {
            show()
        } else {
            hide()
        }
    }

    private func createPanel() {
        let panel = KeyablePanel(
            contentRect: targetScreen().frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.animationBehavior = .none
        panel.contentView = NSHostingView(
            rootView: LaunchpadRootView().environmentObject(store)
        )
        self.panel = panel
    }

    private func updateFrame() {
        guard let panel else { return }
        let screen = targetScreen()
        panel.setFrame(screen.frame, display: true)
    }

    private func targetScreen() -> NSScreen {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main ?? screens[0] }
        switch store.preferences.screenStrategy {
        case .main:
            return NSScreen.main ?? screens[0]
        case .active:
            return NSScreen.main ?? screens[0]
        case .pointer:
            let point = NSEvent.mouseLocation
            return screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? screens[0]
        }
    }
}
