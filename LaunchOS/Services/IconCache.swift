import AppKit
import Foundation
import OSLog

/// 按路径缓存应用图标，异步加载后合并刷新 SwiftUI。
/// LaunchServices 对新落盘的应用有注册延迟，期间系统图标接口只返回「禁止符号」占位图；
/// 这里用 bundle id 注册状态判断，未注册时直读 icns 临时顶上，注册完成后换回系统图标。
@MainActor
final class IconCache: ObservableObject {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "icons")

    /// LaunchServices 注册通常在应用落盘后几秒内完成，重试超过这个次数就接受现状缓存。
    private nonisolated static let maxRetryAttempts = 6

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
            // 用 bundle id 在 LaunchServices 中是否能反查到该路径，判断注册是否完成。
            // 比像素比对可靠：未注册时系统图标接口返回的是「禁止符号」而非通用纸片图标。
            let registered = Self.isRegistered(path)
            // 已注册走系统管线（自带正确遮罩）；未注册直读 icns 作为临时图标。
            // 未注册且读不到 icns 时用占位图，绝不用系统返回的「禁止符号」占位图。
            let image: NSImage
            if registered {
                image = NSWorkspace.shared.icon(forFile: path)
            } else {
                image = Self.provisionalIcon(for: path)
                    ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
                    ?? NSImage(size: NSSize(width: 64, height: 64))
            }
            let needsRetry = !registered && attempt < Self.maxRetryAttempts

            DispatchQueue.main.async {
                guard let self else { return }
                self.cache.setObject(image, forKey: path as NSString, cost: Self.cost(of: image))
                self.scheduleFlush()
                guard needsRetry else {
                    self.pending.remove(path)
                    return
                }
                // 注册完成后重新走系统管线，换掉临时图标。
                let delay = 0.6 * pow(2, Double(attempt))
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.pending.contains(path) else { return }
                    self.performLoad(path, attempt: attempt + 1)
                }
            }
        }
    }

    /// 判断 bundle id 是否已在 LaunchServices 注册到这个路径。
    private nonisolated static func isRegistered(_ path: String) -> Bool {
        guard let bundle = Bundle(url: URL(fileURLWithPath: path)),
              let bundleID = bundle.bundleIdentifier
        else { return false }
        guard let registeredURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return false
        }
        return registeredURL.resolvingSymlinksInPath().standardizedFileURL.path
            == URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// 临时图标：直读 bundle 内声明的 icns。全出血方形图需按系统模板补圆角；
    /// 旧格式图标四角透明，保持原样。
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

    /// 渲染到小尺寸 RGBA 位图，用于四角采样。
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
