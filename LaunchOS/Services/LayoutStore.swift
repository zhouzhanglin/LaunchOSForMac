import Foundation
import OSLog

/// 布局 JSON 与轻量偏好的本地持久化：原子写入、防抖、损坏回退。
final class LayoutStore {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "storage")
    private static let preferencesKey = "com.launchos.local.preferences"
    private static let launchCountsKey = "com.launchos.local.launchCounts"

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
    private let decoder = JSONDecoder()
    private let defaults = UserDefaults.standard
    private let layoutURL: URL
    private var pendingLayout: LaunchpadLayout?
    private var saveWorkItem: DispatchWorkItem?

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LaunchOS", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        layoutURL = base.appendingPathComponent("layout.json")
    }

    func loadLayout() -> LaunchpadLayout {
        guard let data = try? Data(contentsOf: layoutURL),
              let decoded = try? decoder.decode(LaunchpadLayout.self, from: data) else {
            return .empty
        }
        guard decoded.schemaVersion == LaunchpadLayout.currentSchema else {
            Self.logger.warning("布局版本不匹配，使用默认布局")
            return .empty
        }
        return decoded
    }

    func saveLayout(_ layout: LaunchpadLayout) {
        pendingLayout = layout
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.flush() }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    /// 应用退出或关键操作前立即落盘，避免防抖窗口内丢失布局。
    func flush() {
        guard let layout = pendingLayout else { return }
        saveWorkItem?.cancel()
        saveWorkItem = nil
        pendingLayout = nil
        do {
            let data = try encoder.encode(layout)
            try data.write(to: layoutURL, options: .atomic)
        } catch {
            Self.logger.error("布局写入失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    func loadPreferences() -> Preferences {
        guard let data = defaults.data(forKey: Self.preferencesKey),
              let decoded = try? decoder.decode(Preferences.self, from: data) else {
            return Preferences()
        }
        return decoded.clamped
    }

    func savePreferences(_ preferences: Preferences) {
        guard let data = try? encoder.encode(preferences) else { return }
        defaults.set(data, forKey: Self.preferencesKey)
    }

    func loadLaunchCounts() -> [String: Int] {
        defaults.dictionary(forKey: Self.launchCountsKey) as? [String: Int] ?? [:]
    }

    func saveLaunchCounts(_ counts: [String: Int]) {
        defaults.set(counts, forKey: Self.launchCountsKey)
    }

    // MARK: - 默认虚拟文件夹迁移标记

    private static let defaultGroupsKey = "com.launchos.local.defaultGroupsApplied"

    func loadDefaultGroupsApplied() -> Bool {
        defaults.bool(forKey: Self.defaultGroupsKey)
    }

    func saveDefaultGroupsApplied(_ applied: Bool) {
        defaults.set(applied, forKey: Self.defaultGroupsKey)
    }
}
