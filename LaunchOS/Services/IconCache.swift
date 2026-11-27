import AppKit
import Foundation

/// bundle 关键文件的一次采样，用于判断是否还在复制。
/// ctime 不会被任何复制工具保留（mtime、创建时间都会），反映文件最后一次被真实修改的时间。
private struct BundleStat: Equatable {
    let size: Int64
    let modified: Date
    let changed: Date

    var lastWrite: Date { max(modified, changed) }
}

private enum IconProbe {
    /// 可执行文件与至少一个声明的图标资源都已存在。
    case ready([BundleStat])
    /// 还没复制完：Info.plist 读不了、可执行文件或图标资源缺失。
    case waiting
    /// 应用已不存在。
    case missing
}

/// 按路径缓存应用图标，异步加载后合并刷新 SwiftUI。
///
/// 实测：应用复制进 /Applications 的过程中 LaunchOS 就会扫描到它，此时向系统请求图标会拿到
/// 「禁止符号」或「未识别文档」的错误图标，并且本进程内对该路径永久生效，无法清除，只能重启恢复。
/// 触发条件有三个：
/// 1. bundle 不完整（可执行文件缺失或刚创建、声明的图标文件缺失）；
/// 2. 新 bundle 复制完后的约 3 秒内；
/// 3. 两个新 bundle 的首次图标请求间隔不足约 3 秒（系统对新 bundle 的识别是串行限速的）。
/// 因此这里确认 bundle 齐备且稳定后才请求，并对新出现的 bundle 做全局串行节流。
@MainActor
final class IconCache: ObservableObject {
    /// 早已存在的应用的稳定窗口：配合扫描后的预先采样，冷启动不必等待。
    nonisolated private static let settleInterval: TimeInterval = 1
    /// 本进程内新出现的应用的稳定窗口。
    nonisolated private static let freshInterval: TimeInterval = 4
    /// 系统对新 bundle 的识别串行限速，相邻两次请求的最小间隔。
    nonisolated private static let requestGap: TimeInterval = 3.5
    nonisolated private static let maxRetryAttempts = 900

    private let cache = NSCache<NSString, NSImage>()
    private var pending = Set<String>()
    /// 上一次采样。复制中的文件大小会持续变化，只有与上一次采样一致才算稳定。
    private var samples: [String: (at: Date, stats: [BundleStat])] = [:]
    /// 已确认复制完的应用，之后重新加载不必再等。
    private var settled = Set<String>()
    /// 本进程内正在复制或刚出现的应用，使用更长的稳定窗口和串行节流。
    private var arriving = Set<String>()
    /// 串行节流：排队路径、是否需要通知外部重新扫描。
    private var queued: [(path: String, needsRescan: Bool)] = []
    /// 真正观察到 bundle 不完整的路径：就绪后需要通知外部重新扫描补全名称。
    private var needsRescan = Set<String>()
    private var lastRequestAt: Date = .distantPast
    private let queue = DispatchQueue(label: "com.launchos.local.icons", qos: .userInitiated, attributes: .concurrent)
    private let placeholder: NSImage
    private var flushWorkItem: DispatchWorkItem?
    private var gapWorkItem: DispatchWorkItem?

    /// 图标批量加载完成后通知外部状态源刷新 SwiftUI 视图。
    var onChanged: (() -> Void)?

    /// 复制中的应用就绪后通知外部重新扫描，刷新扫描时还读不到的名称等信息。
    var onBundleReady: ((String) -> Void)?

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

    /// 扫描完成后预先采样，并立即为存量应用发起图标加载。
    /// 只等采样落库会让第一屏多等一个稳定窗口，因此这里直接加载；
    /// 刚复制完的应用仍走正常等待 + 串行节流路径。
    func prime(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        let sampled: [(String, [BundleStat], Bool)] = await withCheckedContinuation { continuation in
            queue.async {
                var result: [(String, [BundleStat], Bool)] = []
                for path in paths {
                    if case .ready(let stats) = Self.probe(path) {
                        result.append((path, stats, Self.isFresh(stats, now: Date())))
                    }
                }
                continuation.resume(returning: result)
            }
        }
        for (path, stats, fresh) in sampled {
            guard !self.pending.contains(path), !self.settled.contains(path) else { continue }
            if fresh {
                // 刚出现的应用：记录采样，随后的请求按慢路径等满窗口。
                self.arriving.insert(path)
                self.samples[path] = (Date(), stats)
            } else {
                // 存量应用：bundle 早已稳定，立即请求系统图标。
                self.settled.insert(path)
                self.pending.insert(path)
                self.loadSystemIcon(path, needsRescan: false)
            }
        }
    }

    func invalidate(path: String) {
        cache.removeObject(forKey: path as NSString)
        settled.remove(path)
        objectWillChange.send()
        onChanged?()
    }

    func invalidateAll() {
        cache.removeAllObjects()
        pending.removeAll()
        samples.removeAll()
        settled.removeAll()
        arriving.removeAll()
        needsRescan.removeAll()
        queued.removeAll()
        gapWorkItem?.cancel()
        gapWorkItem = nil
        lastRequestAt = .distantPast
        flushWorkItem?.cancel()
        flushWorkItem = nil
        objectWillChange.send()
        onChanged?()
    }

    private func load(_ path: String) {
        // prime() 可能已把该路径放入 pending 并直接发起系统请求，不要重复加载。
        guard pending.insert(path).inserted else { return }
        performLoad(path, attempt: 0)
    }

    /// 调用方必须已把 path 放入 pending；重试期间保持占位，防止视图重复触发并发加载。
    private func performLoad(_ path: String, attempt: Int) {
        queue.async { [weak self] in
            let probe = Self.probe(path)
            DispatchQueue.main.async {
                guard let self else { return }
                switch probe {
                case .missing:
                    self.pending.remove(path)
                    self.samples[path] = nil
                    self.settled.remove(path)
                    self.arriving.remove(path)
                    self.needsRescan.remove(path)
                    self.queued.removeAll { $0.path == path }
                case .waiting:
                    // 真正观察到 bundle 不完整：这是唯一需要事后重新扫描的情况。
                    self.needsRescan.insert(path)
                    self.samples[path] = nil
                    self.arriving.insert(path)
                    self.scheduleRetry(path, attempt: attempt)
                case .ready(let stats):
                    // 关键文件刚被改动过：可能是扫描到时已复制完整、但还没过系统识别期的应用。
                    if Self.isFresh(stats, now: Date()) { self.arriving.insert(path) }
                    if self.settled.contains(path)
                        || Self.isStable(self.samples[path], stats, interval: self.settleInterval(for: path)) {
                        self.settled.insert(path)
                        self.samples[path] = nil
                        let needsRescan = self.needsRescan.remove(path) != nil
                        if self.arriving.remove(path) != nil {
                            // 新出现的 bundle：进入串行队列，避免相邻请求让系统认错。
                            self.queued.append((path, needsRescan))
                        }
                        self.requestIcon(path, needsRescan: needsRescan)
                    } else {
                        // 内容变了说明还在复制，重新计时；内容没变则保留原采样时间，继续等满窗口。
                        if self.samples[path]?.stats != stats { self.samples[path] = (Date(), stats) }
                        self.scheduleRetry(path, attempt: attempt)
                    }
                }
            }
        }
    }

    /// 已就绪且不在限速队列中的应用，直接请求；新应用按队列顺序错开请求。
    private func requestIcon(_ path: String, needsRescan: Bool) {
        if queued.contains(where: { $0.path == path }) {
            scheduleNextRequest()
        } else {
            loadSystemIcon(path, needsRescan: needsRescan)
        }
    }

    private func scheduleNextRequest() {
        guard gapWorkItem == nil, !queued.isEmpty else { return }
        let wait = max(0, Self.requestGap - Date().timeIntervalSince(lastRequestAt))
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.gapWorkItem = nil
            guard let head = self.queued.first else { return }
            self.queued.removeFirst()
            self.lastRequestAt = Date()
            self.loadSystemIcon(head.path, needsRescan: head.needsRescan)
            self.scheduleNextRequest()
        }
        gapWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: item)
    }

    /// 到这一步 bundle 已经复制完并稳定了一段时间，向系统请求才是安全的。
    private func loadSystemIcon(_ path: String, needsRescan: Bool) {
        queue.async { [weak self] in
            let image = NSWorkspace.shared.icon(forFile: path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.pending.remove(path)
                self.cache.setObject(image, forKey: path as NSString, cost: Self.cost(of: image))
                self.scheduleFlush()
                // 只有真正观察到 bundle 不完整时才重新扫描；普通重试不再触发全量 refresh。
                if needsRescan { self.onBundleReady?(path) }
            }
        }
    }

    private func settleInterval(for path: String) -> TimeInterval {
        arriving.contains(path) ? Self.freshInterval : Self.settleInterval
    }

    private nonisolated static func isStable(
        _ prior: (at: Date, stats: [BundleStat])?,
        _ stats: [BundleStat],
        interval: TimeInterval
    ) -> Bool {
        guard let prior, Date().timeIntervalSince(prior.at) >= interval else { return false }
        return prior.stats == stats
    }

    /// 关键文件在余量窗口内被改动过，视为刚复制出来的应用。
    private nonisolated static func isFresh(_ stats: [BundleStat], now: Date) -> Bool {
        stats.contains { now.timeIntervalSince($0.lastWrite) < freshInterval }
    }

    /// 复制可能持续数分钟，按稳定窗口的节奏重试，最长约一小时。
    private func scheduleRetry(_ path: String, attempt: Int) {
        guard attempt < Self.maxRetryAttempts else {
            pending.remove(path)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + settleInterval(for: path)) { [weak self] in
            guard let self, self.pending.contains(path) else { return }
            self.performLoad(path, attempt: attempt + 1)
        }
    }

    // MARK: - 资源探测
    // 只用文件系统 API，不走 Bundle：Bundle 会缓存 Info.plist 与资源目录，复制完成后仍读到旧结果。

    private nonisolated static func probe(_ path: String) -> IconProbe {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .missing
        }
        let contents = path + "/Contents"
        guard let data = fm.contents(atPath: contents + "/Info.plist"),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return .waiting }

        var stats: [BundleStat] = []
        // 可执行文件刚创建时是空文件，同样会被系统判为不完整。
        if let executable = plist["CFBundleExecutable"] as? String, !executable.isEmpty {
            guard let stat = stat(at: URL(fileURLWithPath: contents + "/MacOS/" + executable)), stat.size > 0 else {
                return .waiting
            }
            stats.append(stat)
        }

        // 系统优先用 asset catalog，否则用 icns。两者都声明时，已出现的资源必须全部稳定：
        // 只要其中一个还在写入，就视为复制未完成。
        let resources = URL(fileURLWithPath: contents + "/Resources")
        var iconStats: [BundleStat] = []
        if plist["CFBundleIconName"] != nil, let stat = stat(at: resources.appendingPathComponent("Assets.car")) {
            iconStats.append(stat)
        }
        if let file = plist["CFBundleIconFile"] as? String, !file.isEmpty,
           let url = iconResource(named: file, under: resources), let stat = stat(at: url) {
            iconStats.append(stat)
        }
        let declaresIcon = plist["CFBundleIconName"] != nil
            || ((plist["CFBundleIconFile"] as? String)?.isEmpty == false)
        if declaresIcon, iconStats.isEmpty { return .waiting }

        return .ready(stats + iconStats)
    }

    private nonisolated static func stat(at url: URL) -> BundleStat? {
        guard let values = try? url.resourceValues(
            forKeys: [.fileSizeKey, .contentModificationDateKey, .attributeModificationDateKey, .isRegularFileKey]
        ), values.isRegularFile == true
        else { return nil }
        return BundleStat(
            size: Int64(values.fileSize ?? 0),
            modified: values.contentModificationDate ?? .distantPast,
            changed: values.attributeModificationDate ?? .distantPast
        )
    }

    /// CFBundleIconFile 可带也可不带扩展名，旧式图标还可能放在 lproj 目录里。
    private nonisolated static func iconResource(named name: String, under resources: URL) -> URL? {
        let names = (name as NSString).pathExtension.isEmpty ? [name, name + ".icns"] : [name]
        let directories = [resources]
            + ((try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "lproj" }
        for directory in directories {
            for candidate in names where FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
                return directory.appendingPathComponent(candidate)
            }
        }
        return nil
    }

    /// 启动时可能同时加载上百张图标，合并为每 80ms 一次刷新，避免逐张重绘。
    /// 这里是「节流」而不是「防抖」：持续加载时仍保证每 80ms 一次刷新，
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
