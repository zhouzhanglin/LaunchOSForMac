import AppKit
import Foundation
import OSLog
import UniformTypeIdentifiers

/// 按路径缓存应用图标，异步加载后合并刷新 SwiftUI。
/// 已注册的应用走 `NSWorkspace` 系统管线（自带圆角遮罩）；LaunchServices 尚未注册的
/// 新装应用先直读 bundle 内 icns 临时顶上（补系统遮罩），并退避重试等注册完成后换回正式图标。
@MainActor
final class IconCache: ObservableObject {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "icons")

    /// LaunchServices 注册通常在应用落盘后几秒内完成，重试超过这个次数就接受现状缓存。
    private static let maxRetryAttempts = 4

    private let cache = NSCache<NSString, NSImage>()
    private var pending = Set<String>()
    private let queue = DispatchQueue(label: "com.launchos.local.icons", qos: .userInitiated, attributes: .concurrent)
    private let placeholder: NSImage
    private var flushWorkItem: DispatchWorkItem?

    /// 图标批量加载完成后通知外部状态源刷新 SwiftUI 视图。
    var onChanged: (() -> Void)?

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
        onChanged?()
    }

    func invalidateAll() {
        cache.removeAllObjects()
        pending.removeAll()
        flushWorkItem?.cancel()
        flushWorkItem = nil
        objectWillChange.send()
        onChanged?()
    }

    private func load(_ path: String) {
        guard pending.insert(path).inserted else { return }
        performLoad(path, attempt: 0)
    }

    /// 调用方必须已把 path 放入 pending；重试期间保持占位，防止视图重复触发并发加载。
    private func performLoad(_ path: String, attempt: Int) {
        queue.async { [weak self] in
            // 已注册的应用必须走系统管线：macOS 11+ 的 icns 存的是未套遮罩的全出血方形原图，
            // 圆角遮罩由 NSWorkspace 在返回时套上，直读 icns 会得到直角方块。
            let image = NSWorkspace.shared.icon(forFile: path)
            DispatchQueue.main.async {
                guard let self else { return }
                if Self.isGenericOrEmpty(image), attempt < Self.maxRetryAttempts {
                    // LaunchServices 尚未注册刚落盘的应用：先缓存 bundle 内 icns 的临时图标顶上，
                    // 并继续退避重试，注册完成后自动换回带系统遮罩的正式图标。
                    if let provisional = Self.provisionalIcon(for: path) {
                        self.cache.setObject(provisional, forKey: path as NSString, cost: Self.cost(of: provisional))
                        self.scheduleFlush()
                    }
                    let delay = 0.6 * pow(2, Double(attempt))
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.pending.contains(path) else { return }
                        self.performLoad(path, attempt: attempt + 1)
                    }
                    return
                }
                // 重试用尽仍拿不到正式图标，就用临时图标兜底，避免一直显示占位符。
                let final = Self.isGenericOrEmpty(image) ? (Self.provisionalIcon(for: path) ?? image) : image
                self.pending.remove(path)
                self.cache.setObject(final, forKey: path as NSString, cost: Self.cost(of: final))
                self.scheduleFlush()
            }
        }
    }

    /// 临时图标：直读 bundle 内声明的 icns。icns 里是未套遮罩的全出血方形图，
    /// 需按系统模板补圆角；旧格式图标四角透明，保持原样。
    private nonisolated static func provisionalIcon(for path: String) -> NSImage? {
        guard let raw = bundledIcon(for: path) else { return nil }
        return needsCornerMask(raw) ? maskedAppIcon(from: raw) : raw
    }

    private nonisolated static func bundledIcon(for path: String) -> NSImage? {
        guard let bundle = Bundle(url: URL(fileURLWithPath: path)),
              let iconFile = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
              !iconFile.isEmpty
        else { return nil }
        let base = (iconFile as NSString).deletingPathExtension
        // url(forResource:) 会自动搜索 lproj 本地化目录。
        guard let url = bundle.url(forResource: base, withExtension: "icns") else { return nil }
        return NSImage(contentsOf: url)
    }

    /// 采样四角像素：全出血方形图四角不透明，已带圆角的图四角透明。
    private nonisolated static func needsCornerMask(_ image: NSImage) -> Bool {
        guard let rep = render(image, side: 16), let data = rep.bitmapData else { return false }
        let row = rep.bytesPerRow
        let corners = [0, 15].flatMap { y in [0, 15].map { x in Int(data[y * row + x * 4 + 3]) } }
        return corners.filter { $0 > 200 }.count >= 3
    }

    /// 按 macOS 11+ 图标模板补遮罩：1024 画布内 824 见方的圆角方块，圆角半径约 185。
    private nonisolated static func maskedAppIcon(from image: NSImage) -> NSImage {
        let inset: CGFloat = 100
        let side: CGFloat = 1024
        let rect = NSRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2)
        let result = NSImage(size: NSSize(width: side, height: side))
        result.lockFocus()
        NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185).addClip()
        image.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
        result.unlockFocus()
        return result
    }

    /// 判断图标是否是 LaunchServices 未注册时返回的空图/通用图标。
    private nonisolated static func isGenericOrEmpty(_ image: NSImage) -> Bool {
        if image.representations.isEmpty || image.size.width <= 0 || image.size.height <= 0 {
            return true
        }
        guard let generic = genericAppIconSignature,
              let signature = pixelSignature(of: image) else { return false }
        return signature == generic
    }

    /// 通用应用图标的像素签名，只计算一次。
    private nonisolated static let genericAppIconSignature: Data? = {
        pixelSignature(of: NSWorkspace.shared.icon(for: UTType.application))
    }()

    /// 渲染到小尺寸 RGBA 位图，用于像素签名与四角采样。
    private nonisolated static func render(_ image: NSImage, side: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.current = nil
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// 渲染到 24×24 位图后取像素字节，用于比较两张图是否为同一张图。
    private nonisolated static func pixelSignature(of image: NSImage, side: Int = 24) -> Data? {
        guard let rep = render(image, side: side), let data = rep.bitmapData else { return nil }
        return Data(bytes: data, count: rep.bytesPerRow * rep.pixelsHigh)
    }

    /// 启动时可能同时加载上百张图标，合并为每 80ms 一次刷新，避免逐张重绘。
    /// 这里是「节流」而不是「防抖」：持续加载时仍保证每 80ms 刷新一次，
    /// 不会因每次加载都重置计时器而把首屏图标无限延后。
    private func scheduleFlush() {
        guard flushWorkItem == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.flushWorkItem = nil
            self.objectWillChange.send()
            self.onChanged?()
        }
        flushWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    private nonisolated static func cost(of image: NSImage) -> Int {
        let pixels = Int(image.size.width * image.size.height)
        return max(1024, pixels * 4)
    }
}
