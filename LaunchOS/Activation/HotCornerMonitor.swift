import AppKit
import Foundation

/// 使用全局鼠标坐标轮询触发角，不需要辅助功能或输入监控权限。
@MainActor
final class HotCornerMonitor {
    private var timer: Timer?
    private var armed = true
    private var corner: HotCorner = .none
    private let onTrigger: () -> Void
    private let onPermissionHint: (String?) -> Void

    init(onTrigger: @escaping () -> Void, onPermissionHint: @escaping (String?) -> Void) {
        self.onTrigger = onTrigger
        self.onPermissionHint = onPermissionHint
    }

    func update(enabled: Bool, corner: HotCorner) {
        timer?.invalidate()
        timer = nil
        self.corner = corner
        guard enabled, corner != .none else {
            onPermissionHint(nil)
            return
        }
        armed = true
        onPermissionHint("触发角已启用；若与系统「触发角」设置冲突，请在系统设置中调整。")
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        onPermissionHint(nil)
    }

    private func check() {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else { return }
        let frame = screen.frame
        let threshold: CGFloat = 5
        let nearLeft = point.x - frame.minX <= threshold
        let nearRight = frame.maxX - point.x <= threshold
        let nearTop = frame.maxY - point.y <= threshold
        let nearBottom = point.y - frame.minY <= threshold

        let hit: Bool
        switch corner {
        case .none: hit = false
        case .topLeft: hit = nearLeft && nearTop
        case .topRight: hit = nearRight && nearTop
        case .bottomLeft: hit = nearLeft && nearBottom
        case .bottomRight: hit = nearRight && nearBottom
        }

        if hit && armed {
            armed = false
            onTrigger()
        } else if !hit {
            armed = true
        }
    }
}
