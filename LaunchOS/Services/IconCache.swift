import AppKit
import Foundation
import OSLog

/// 按路径缓存应用图标，异步加载后合并刷新 SwiftUI。
@MainActor
final class IconCache: ObservableObject {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "icons")

    private let cache = NSCache<NSString, NSImage>()
    private var pending = Set<String>()
    private let queue = DispatchQueue(label: "com.launchos.local.icons", qos: .userInitiated, attributes: .concurrent)
    private let placeholder: NSImage
    private var flushWorkItem: DispatchWorkItem?

    init() {
        cache.countLimit = 600
        cache.totalCostLimit = 96 * 1024 * 1024
        placeholder = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: 64, height: 64))
    }

    /// 缓存未命中时返回占位图并触发一次后台加载。
    func image(for path: String) -> NSImage {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        load(path)
        return placeholder
    }

    func invalidate(path: String) {
        cache.removeObject(forKey: path as NSString)
        objectWillChange.send()
    }

    func invalidateAll() {
        cache.removeAllObjects()
        pending.removeAll()
        objectWillChange.send()
    }

    private func load(_ path: String) {
        guard pending.insert(path).inserted else { return }
        queue.async { [weak self] in
            let image = NSWorkspace.shared.icon(forFile: path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.cache.setObject(image, forKey: path as NSString, cost: Self.cost(of: image))
                self.pending.remove(path)
                self.scheduleFlush()
            }
        }
    }

    /// 启动时可能同时加载上百张图标，合并为每 80ms 一次刷新，
    /// 避免每张图标都触发一次整页 SwiftUI 重算。
    private func scheduleFlush() {
        flushWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.objectWillChange.send()
        }
        flushWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    private nonisolated static func cost(of image: NSImage) -> Int {
        let pixels = Int(image.size.width * image.size.height)
        return max(1024, pixels * 4)
    }
}
