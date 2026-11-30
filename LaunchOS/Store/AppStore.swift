import AppKit
import Foundation
import OSLog
import SwiftUI

struct FolderMenuEntry: Identifiable, Hashable {
    let id: String
    let name: String
}

enum DropIntent: Equatable {
    case none
    case insert
    case folder
    case merge
}

/// 拖拽时跟随鼠标的虚拟图标状态。单独作为 ObservableObject，
/// 让位置更新只重绘预览视图，而不是整页网格。
@MainActor
final class DragPreviewState: ObservableObject {
    @Published var location: CGPoint = .zero
    @Published var image: NSImage?
    @Published var title: String = ""
    /// 与当前网格图标保持一致的边长。
    @Published var size: CGFloat = 96
}

/// 翻页拖拽的实时位移。单独作为 ObservableObject，
/// 让高频位移只重绘翻页容器（PagedGridView），不唤醒每个图标 cell。
@MainActor
final class PageScrollState: ObservableObject {
    /// 页面空白区横向滑动时的实时位移。
    @Published var offset: CGFloat = 0
}

/// 全应用唯一可变状态入口：视图只读取状态并调用意图方法，不直接访问磁盘或系统 API。
@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()

    private static let logger = Logger(subsystem: "com.launchos.local", category: "store")

    @Published private(set) var apps: [AppItem] = []
    @Published private(set) var appByID: [String: AppItem] = [:]
    @Published private(set) var isLoading = false
    @Published var layout: LaunchpadLayout = .empty {
        didSet { invalidateDerivedCaches() }
    }
    @Published var preferences: Preferences = Preferences() {
        didSet { invalidateDerivedCaches() }
    }
    @Published var query: String = "" {
        didSet { searchCache = nil }
    }
    @Published var currentPage: Int = 0
    @Published var selectedEntryIDs: Set<String> = []
    @Published var highlightedEntryID: String?
    @Published var expandedFolderID: String?
    @Published var statusMessage: String?
    @Published var lastRefresh: Date?
    @Published var hotKeyStatus: String = "未注册"
    @Published var permissionHint: String?
    /// 驱动全屏浮层的淡入/缩放进出场动画。
    @Published var overlayPresented = false
    @Published var pendingRenameAppID: String?
    @Published var pendingTrashAppID: String?
    @Published var pendingFolderRenameID: String?
    @Published var isMarqueeMode = false
    @Published var isDeleteMode = false
    @Published var isDraggingItem = false
    @Published var draggingEntryIDs: [String] = []
    @Published var dropTargetID: String?
    @Published var dropIntent: DropIntent = .none
    /// 当前页网格在窗口中的 frame，由网格视图上报，用于拖拽命中计算。
    @Published var gridFrame: CGRect = .zero
    /// 各图标在窗口中的精确矩形，用于拖拽命中与展开动画。
    @Published var iconFrames: [String: CGRect] = [:]

    let dragPreview = DragPreviewState()
    /// 翻页位移独立成对象，避免高频更新触发全网格重绘。
    let pageScroll = PageScrollState()
    /// 翻页拖拽是否进行中。普通属性（非 @Published）：只供 frame 上报回调旁路读取，
    /// 不参与视图刷新，避免拖拽状态翻转唤醒整棵视图树。
    var isPageDragging = false
    private var manualDragEntryID: String?
    private var lastAutoPageAt: Date = .distantPast
    var dragStartedAt: Date = .distantPast

    let icons = IconCache()

    private let scanner = AppScanner()
    private let index = SearchIndex()
    private let storage = LayoutStore()
    private let watcher = FileSystemWatcher()
    private let actions = AppActions()
    private var launchCounts: [String: Int] = [:]
    private var refreshGeneration = 0
    private var sizeTask: Task<Void, Never>?
    private var visiblePagesCache: [[GridEntry]]?
    private var searchCache: (query: String, results: [AppItem])?
    private var sizesRequested = false

    private func invalidateDerivedCaches() {
        visiblePagesCache = nil
        searchCache = nil
    }

    /// 由 AppDelegate 注入，避免状态层直接持有窗口对象。
    var onHideOverlay: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onShowOverlay: (() -> Void)?

    private init() {
        layout = storage.loadLayout()
        preferences = storage.loadPreferences()
        launchCounts = storage.loadLaunchCounts()
        // 图标缓存不是 @EnvironmentObject，加载完成需转发通知才能重绘视图。
        icons.onChanged = { [weak self] in
            MainActor.assumeIsolated {
                self?.objectWillChange.send()
            }
        }
        // 复制中的应用刚被扫描到时可能连 Info.plist 都读不全，名称只能暂用文件名；
        // 图标资源就绪后重新扫描一次，把名称、bundle id 等补全。
        icons.onBundleReady = { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    // MARK: - 生命周期

    func bootstrap() {
        applyAppearance()
        restartWatching()
        Task {
            await refresh()
        }
    }

    /// 体积统计需要递归遍历每个应用包，开销较大；
    /// 延迟到打开设置窗口时再计算，避免和启动扫描争抢磁盘 I/O。
    func ensureSizes() {
        guard !sizesRequested, !apps.isEmpty else { return }
        sizesRequested = true
        scheduleSizeCalculation()
    }

    func shutdown() {
        watcher.stop()
        storage.flush()
        storage.saveLaunchCounts(launchCounts)
    }

    func refresh(calculateSizes: Bool = false) async {
        refreshGeneration += 1
        let generation = refreshGeneration
        isLoading = true
        let scanned = await scanner.scan(customDirectories: preferences.customDirectories)
        guard generation == refreshGeneration else { return }
        // 先为存量应用发起图标加载，再让视图出现，避免第一屏先显示占位图再等一个稳定窗口。
        await icons.prime(scanned.map(\.path))
        guard generation == refreshGeneration else { return }
        merge(scanned)
        isLoading = false
        lastRefresh = Date()
        if calculateSizes { scheduleSizeCalculation() }
    }

    private func merge(_ scanned: [AppItem]) {
        var merged = scanned
        for i in merged.indices {
            merged[i].alias = layout.aliases[merged[i].id]
            merged[i].launchCount = launchCounts[merged[i].id] ?? 0
        }
        apps = merged
        appByID = Dictionary(uniqueKeysWithValues: merged.map { ($0.id, $0) })
        layout = reconcile(layout, with: merged)
        applyDefaultGroupsIfNeeded(&layout, apps: merged)
        storage.saveLayout(layout)
        index.rebuild(from: apps)
        clampPage()
        if sizesRequested { scheduleSizeCalculation() }
    }

    private func reconcile(_ source: LaunchpadLayout, with apps: [AppItem]) -> LaunchpadLayout {
        let known = Set(apps.map(\.id))
        var result = source.normalized(knownAppIDs: known)
        var placed = Set<String>()
        for page in result.pages {
            for entry in page {
                if let appID = entry.appID { placed.insert(appID) }
                if let folder = entry.folder { placed.formUnion(folder.appIDs) }
            }
        }
        let hidden = Set(result.hiddenAppIDs)
        let missing = apps
            .filter { !placed.contains($0.id) && !hidden.contains($0.id) }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }

        let capacity = preferences.pageSize
        for app in missing {
            if result.pages[result.pages.count - 1].count >= capacity {
                result.pages.append([])
            }
            result.pages[result.pages.count - 1].append(.app(app.id))
        }
        normalizePages(&result.pages, capacity: capacity)
        return result
    }

    /// 首次迁移：把系统应用的子目录（如 Utilities）组成虚拟文件夹。
    /// 仅修改启动台布局，不移动应用本体；迁移只执行一次，用户解散后不会自动重建。
    private func applyDefaultGroupsIfNeeded(_ layout: inout LaunchpadLayout, apps: [AppItem]) {
        guard !storage.loadDefaultGroupsApplied() else { return }
        storage.saveDefaultGroupsApplied(true)

        let hidden = Set(layout.hiddenAppIDs)
        let grouped = Dictionary(grouping: apps.filter { $0.groupName != nil }, by: { $0.groupName! })
        var changed = false

        for (name, members) in grouped.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
            let ids = members.map(\.id).filter { !hidden.contains($0) }
            guard ids.count >= 2 else { continue }
            let idSet = Set(ids)

            let alreadyGrouped = layout.pages.flatMap { $0 }.contains { entry in
                entry.folder.map { folder in folder.appIDs.contains(where: idSet.contains) } ?? false
            }
            guard !alreadyGrouped else { continue }

            var targetPage = 0
            for page in layout.pages.indices where layout.pages[page].contains(where: { $0.appID.map(idSet.contains) ?? false }) {
                targetPage = page
                break
            }

            for page in layout.pages.indices {
                layout.pages[page].removeAll { entry in
                    guard let appID = entry.appID else { return false }
                    return idSet.contains(appID)
                }
            }

            if layout.pages.isEmpty { layout.pages = [[]] }
            let page = min(targetPage, layout.pages.count - 1)
            layout.pages[page].insert(.folder(FolderItem(id: UUID(), name: name, appIDs: ids)), at: 0)
            changed = true
        }

        if changed {
            normalizePages(&layout.pages, capacity: preferences.pageSize)
        }
    }

    private func scheduleSizeCalculation() {
        sizeTask?.cancel()
        let snapshot = apps
        let scanner = self.scanner
        sizeTask = Task.detached(priority: .utility) { [weak self] in
            let sizes = await scanner.sizes(for: snapshot)
            guard let self else { return }
            await self.applySizes(sizes)
        }
    }

    private func applySizes(_ sizes: [String: Int64]) {
        guard !sizes.isEmpty else { return }
        for i in apps.indices {
            if let size = sizes[apps[i].id], apps[i].fileSize == 0 {
                apps[i].fileSize = size
            }
        }
        appByID = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
    }

    private func restartWatching() {
        let directories = AppScanner.directories(custom: preferences.customDirectories).map { $0.0 }
        watcher.start(directories: directories) { [weak self] in
            Task { @MainActor in
                await self?.refresh()
            }
        }
    }

    func applyAppearance() {
        switch preferences.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func updatePreferences(_ mutate: (inout Preferences) -> Void) {
        var value = preferences
        mutate(&value)
        value = value.clamped
        let capacityChanged = value.pageSize != preferences.pageSize
        let directoriesChanged = value.customDirectories != preferences.customDirectories
        let shortcutChanged = value.hotKeyEnabled != preferences.hotKeyEnabled
            || value.hotKeyKeyCode != preferences.hotKeyKeyCode
            || value.hotKeyModifiers != preferences.hotKeyModifiers
            || value.f4Enabled != preferences.f4Enabled
            || value.hotCornerEnabled != preferences.hotCornerEnabled
            || value.hotCorner != preferences.hotCorner
            || value.dockMenuMode != preferences.dockMenuMode
        preferences = value
        storage.savePreferences(value)
        if shortcutChanged {
            NotificationCenter.default.post(name: .launchOSPreferencesChanged, object: nil)
        }
        applyAppearance()
        if capacityChanged { reflow() }
        if directoriesChanged {
            restartWatching()
            Task { await refresh(calculateSizes: true) }
        }
        clampPage()
    }

    func flush() {
        storage.flush()
        storage.saveLaunchCounts(launchCounts)
    }

    // MARK: - 展示数据

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var searchResults: [AppItem] {
        guard isSearching else { return [] }
        if let searchCache, searchCache.query == query { return searchCache.results }
        let hidden = Set(layout.hiddenAppIDs)
        let results = index.rankedMatches(query: query).filter { !hidden.contains($0.id) }
        searchCache = (query, results)
        return results
    }

    /// 当前可见的分页条目；滚动模式合并为单页。隐藏应用已从布局中移出。
    /// 结果会被缓存，直到布局、偏好或搜索词变化。
    var visiblePages: [[GridEntry]] {
        if let visiblePagesCache { return visiblePagesCache }
        let result = computeVisiblePages()
        visiblePagesCache = result
        return result
    }

    private func computeVisiblePages() -> [[GridEntry]] {
        let hidden = Set(layout.hiddenAppIDs)
        let filtered = layout.pages.map { page in
            page.filter { entry in entry.appID.map { !hidden.contains($0) } ?? true }
        }
        let flat = filtered.flatMap { $0 }

        if preferences.browseMode == .scroll { return [flat] }

        switch preferences.sortMode {
        case .manual:
            return normalizeEmptyPages(filtered)
        default:
            let sorted = sortEntries(flat)
            return chunk(sorted, capacity: preferences.pageSize)
        }
    }

    var pageCount: Int { visiblePages.count }

    var currentEntries: [GridEntry] {
        guard pageCount > 0 else { return [] }
        return visiblePages[min(currentPage, pageCount - 1)]
    }

    func app(for entry: GridEntry) -> AppItem? {
        guard let id = entry.appID else { return nil }
        return appByID[id]
    }

    func apps(in folder: FolderItem) -> [AppItem] {
        folder.appIDs.compactMap { appByID[$0] }
    }

    var managedApps: [AppItem] { apps }

    var hiddenApps: [AppItem] {
        let hidden = Set(layout.hiddenAppIDs)
        return apps.filter { hidden.contains($0.id) }
    }

    func dockMenuApps() -> [AppItem] {
        let hidden = Set(layout.hiddenAppIDs)
        let visible = apps.filter { !hidden.contains($0.id) }
        switch preferences.dockMenuMode {
        case .all:
            return visible.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        case .recent:
            return visible
                .filter { $0.lastOpenedDate != nil || $0.launchCount > 0 }
                .sorted { ($0.lastOpenedDate ?? .distantPast) > ($1.lastOpenedDate ?? .distantPast) }
                .prefix(12)
                .map { $0 }
        }
    }

    private func sortEntries(_ entries: [GridEntry]) -> [GridEntry] {
        entries.sorted { lhs, rhs in
            let left = app(for: lhs) ?? lhs.folder.flatMap { appByID[$0.appIDs.first ?? ""] }
            let right = app(for: rhs) ?? rhs.folder.flatMap { appByID[$0.appIDs.first ?? ""] }
            switch preferences.sortMode {
            case .manual: return false
            case .name:
                let l = lhs.folder?.name ?? left?.displayName ?? ""
                let r = rhs.folder?.name ?? right?.displayName ?? ""
                return l.localizedStandardCompare(r) == .orderedAscending
            case .dateAdded:
                return (left?.addedDate ?? .distantPast) > (right?.addedDate ?? .distantPast)
            case .lastOpened:
                return (left?.lastOpenedDate ?? .distantPast) > (right?.lastOpenedDate ?? .distantPast)
            case .frequency:
                return (left?.launchCount ?? 0) > (right?.launchCount ?? 0)
            }
        }
    }

    private func chunk(_ entries: [GridEntry], capacity: Int) -> [[GridEntry]] {
        guard !entries.isEmpty else { return [[]] }
        var result: [[GridEntry]] = []
        for (offset, entry) in entries.enumerated() {
            if offset % max(1, capacity) == 0 { result.append([]) }
            result[result.count - 1].append(entry)
        }
        return result
    }

    private func normalizeEmptyPages(_ pages: [[GridEntry]]) -> [[GridEntry]] {
        let nonEmpty = pages.filter { !$0.isEmpty }
        return nonEmpty.isEmpty ? [[]] : nonEmpty
    }

    private func normalizePages(_ pages: inout [[GridEntry]], capacity: Int) {
        var index = 0
        while index < pages.count {
            if pages[index].count > capacity {
                let overflow = Array(pages[index].dropFirst(capacity))
                pages[index] = Array(pages[index].prefix(capacity))
                if index + 1 < pages.count {
                    pages[index + 1].insert(contentsOf: overflow, at: 0)
                } else {
                    pages.append(overflow)
                }
            }
            index += 1
        }
        let nonEmpty = pages.filter { !$0.isEmpty }
        pages = nonEmpty.isEmpty ? [[]] : nonEmpty
    }

    private func clampPage() {
        let count = max(1, visiblePages.count)
        if currentPage >= count { currentPage = count - 1 }
        if currentPage < 0 { currentPage = 0 }
    }

    private func reflow() {
        let flat = layout.pages.flatMap { $0 }
        var pages = chunk(flat, capacity: preferences.pageSize)
        normalizePages(&pages, capacity: preferences.pageSize)
        layout.pages = pages
        persistLayout()
    }

    // MARK: - 启动与关闭

    /// 收起动画进行中的文件夹条目；动画结束前仍需渲染面板。
    @Published private(set) var collapsingFolder: GridEntry?
    @Published private(set) var isFolderCollapsing = false

    func open(entry: GridEntry) {
        if entry.isFolder {
            collapsingFolder = nil
            isFolderCollapsing = false
            expandedFolderID = entry.id
            return
        }
        guard let app = self.app(for: entry) else { return }
        launch(app)
    }

    func launch(_ app: AppItem) {
        noteLaunch(app)
        onHideOverlay?()
        actions.launch(app) { [weak self] error in
            guard let self, let error else { return }
            Task { @MainActor in
                self.statusMessage = error.localizedDescription
            }
        }
    }

    private func noteLaunch(_ app: AppItem) {
        launchCounts[app.id, default: 0] += 1
        storage.saveLaunchCounts(launchCounts)
        guard let index = apps.firstIndex(where: { $0.id == app.id }) else { return }
        apps[index].lastOpenedDate = Date()
        apps[index].launchCount = launchCounts[app.id] ?? 1
        appByID[app.id] = apps[index]
        searchCache = nil
        self.index.rebuild(from: apps)
    }

    func revealInFinder(_ app: AppItem) {
        actions.revealInFinder(app)
    }

    /// 仅由 UI 完成二次确认后调用；删除只走废纸篓。
    func moveToTrash(_ app: AppItem) throws {
        try actions.moveToTrash(app, customDirectories: preferences.customDirectories)
        statusMessage = String(format: L("sta.trashed"), app.displayName)
        Task { await refresh() }
    }

    // MARK: - 编辑意图

    func setAlias(_ alias: String?, for appID: String) {
        let trimmed = alias?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            layout.aliases.removeValue(forKey: appID)
        } else {
            layout.aliases[appID] = trimmed
        }
        if let index = apps.firstIndex(where: { $0.id == appID }) {
            apps[index].alias = trimmed.isEmpty ? nil : trimmed
            appByID[appID] = apps[index]
        }
        index.rebuild(from: apps)
        persistLayout()
    }

    func hide(_ appIDs: [String]) {
        guard !appIDs.isEmpty else { return }
        for page in layout.pages.indices {
            layout.pages[page].removeAll { entry in
                guard let id = entry.appID else { return false }
                return appIDs.contains(id)
            }
        }
        var hidden = Set(layout.hiddenAppIDs)
        hidden.formUnion(appIDs)
        layout.hiddenAppIDs = Array(hidden).sorted()
        let hiddenSet = Set(appIDs)
        selectedEntryIDs = selectedEntryIDs.filter { entryID in
            guard let id = appIDForEntry(entryID) else { return true }
            return !hiddenSet.contains(id)
        }
        if let highlighted = highlightedEntryID,
           appIDForEntry(highlighted).map({ hiddenSet.contains($0) }) == true {
            highlightedEntryID = nil
        }
        normalizePages(&layout.pages, capacity: preferences.pageSize)
        persistLayout()
        clampPage()
    }

    func unhide(_ appIDs: [String]) {
        guard !appIDs.isEmpty else { return }
        let hidden = Set(layout.hiddenAppIDs)
        let toRestore = appIDs.filter { hidden.contains($0) }
        guard !toRestore.isEmpty else { return }
        layout.hiddenAppIDs = Array(hidden.subtracting(Set(toRestore))).sorted()
        for id in toRestore {
            if layout.pages[layout.pages.count - 1].count >= preferences.pageSize {
                layout.pages.append([])
            }
            layout.pages[layout.pages.count - 1].append(.app(id))
        }
        persistLayout()
        clampPage()
    }

    func createFolder(appIDs: [String], name: String = "新建文件夹") {
        let valid = appIDs.filter { appByID[$0] != nil }
        guard valid.count >= 2 else { return }
        let folder = FolderItem(id: UUID(), name: name, appIDs: valid)
        guard let (page, index) = locate(firstOf: Set(valid)) else { return }
        remove(appIDs: Set(valid))
        let insert = min(index, layout.pages[min(page, layout.pages.count - 1)].count)
        layout.pages[min(page, layout.pages.count - 1)].insert(.folder(folder), at: insert)
        normalizePages(&layout.pages, capacity: preferences.pageSize)
        persistLayout()
        clampPage()
    }

    func addToFolder(appIDs: [String], folderEntryID: String) {
        guard let (page, index) = locate(entryID: folderEntryID),
              var folder = layout.pages[page][index].folder else { return }
        let valid = appIDs.filter { appByID[$0] != nil && !folder.appIDs.contains($0) }
        guard !valid.isEmpty else { return }
        remove(appIDs: Set(valid))
        folder.appIDs.append(contentsOf: valid)
        guard let (newPage, newIndex) = locate(entryID: folderEntryID) else { return }
        layout.pages[newPage][newIndex] = .folder(folder)
        persistLayout()
    }

    func removeFromFolder(appID: String, folderEntryID: String) {
        guard let (page, index) = locate(entryID: folderEntryID),
              var folder = layout.pages[page][index].folder else { return }
        folder.appIDs.removeAll { $0 == appID }
        layout.pages[page][index] = .folder(folder)
        if folder.appIDs.count <= 1 {
            dissolveFolder(entryID: folderEntryID)
        } else {
            layout.pages[page].append(.app(appID))
            normalizePages(&layout.pages, capacity: preferences.pageSize)
            persistLayout()
        }
    }

    func dissolveFolder(entryID: String) {
        guard let (page, index) = locate(entryID: entryID),
              let folder = layout.pages[page][index].folder else { return }
        layout.pages[page].remove(at: index)
        layout.pages[page].insert(contentsOf: folder.appIDs.map { .app($0) }, at: min(index, layout.pages[page].count))
        normalizePages(&layout.pages, capacity: preferences.pageSize)
        expandedFolderID = nil
        persistLayout()
        clampPage()
    }

    func renameFolder(entryID: String, name: String) {
        guard let (page, index) = locate(entryID: entryID),
              var folder = layout.pages[page][index].folder else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        folder.name = trimmed
        var updated = layout
        updated.pages[page][index] = .folder(folder)
        // 整体赋值确保发布刷新并让分页缓存失效，展开面板能立即显示新名称。
        layout = updated
        invalidateDerivedCaches()
        persistLayout()
    }

    func deleteFolder(entryID: String) {
        guard let (page, index) = locate(entryID: entryID),
              let folder = layout.pages[page][index].folder else { return }
        hide(folder.appIDs)
        guard let (newPage, newIndex) = locate(entryID: entryID) else { return }
        layout.pages[newPage].remove(at: newIndex)
        normalizePages(&layout.pages, capacity: preferences.pageSize)
        persistLayout()
    }

    /// 拖拽排序：把若干条目移动到目标页的指定位置，超容量的条目自动溢到下一页。
    func move(entryIDs: [String], toPage pageIndex: Int, before targetID: String?) {
        let ids = Set(entryIDs)
        var moving: [GridEntry] = []
        for page in layout.pages.indices {
            layout.pages[page].removeAll { entry in
                guard ids.contains(entry.id) else { return false }
                moving.append(entry)
                return true
            }
        }
        guard !moving.isEmpty else { return }
        while layout.pages.count <= pageIndex { layout.pages.append([]) }
        let target = min(max(pageIndex, 0), layout.pages.count - 1)
        var insertIndex = layout.pages[target].count
        if let targetID,
           let found = layout.pages[target].firstIndex(where: { $0.id == targetID }) {
            insertIndex = found
        }
        layout.pages[target].insert(contentsOf: moving, at: min(insertIndex, layout.pages[target].count))
        normalizePages(&layout.pages, capacity: preferences.pageSize)
        persistLayout()
        clampPage()
    }

    private func locate(entryID: String) -> (Int, Int)? {
        for page in layout.pages.indices {
            if let index = layout.pages[page].firstIndex(where: { $0.id == entryID }) {
                return (page, index)
            }
        }
        return nil
    }

    private func locate(firstOf ids: Set<String>) -> (Int, Int)? {
        for page in layout.pages.indices {
            if let index = layout.pages[page].firstIndex(where: { $0.appID.map { ids.contains($0) } ?? false }) {
                return (page, index)
            }
        }
        return nil
    }

    private func remove(appIDs: Set<String>) {
        for page in layout.pages.indices {
            layout.pages[page].removeAll { entry in
                guard let id = entry.appID else { return false }
                return appIDs.contains(id)
            }
        }
    }

    private func persistLayout() {
        storage.saveLayout(layout)
    }

    // MARK: - 键盘与选择

    func setCurrentPage(_ page: Int) {
        let clamped = min(max(page, 0), max(0, pageCount - 1))
        if currentPage != clamped { currentPage = clamped }
        if highlightedEntryID != nil { highlightedEntryID = nil }
    }

    func changePage(_ delta: Int) {
        setCurrentPage(currentPage + delta)
    }

    func select(_ entryID: String, additive: Bool) {
        if additive {
            if selectedEntryIDs.contains(entryID) { selectedEntryIDs.remove(entryID) }
            else { selectedEntryIDs.insert(entryID) }
        } else {
            selectedEntryIDs = [entryID]
        }
        highlightedEntryID = entryID
    }

    func clearSelection() {
        selectedEntryIDs.removeAll()
        highlightedEntryID = nil
    }

    func selectAllVisible() {
        selectedEntryIDs = Set(currentEntries.map(\.id))
    }

    var activeEntries: [GridEntry] {
        if isSearching { return searchResults.map { .app($0.id) } }
        return currentEntries
    }

    func navigate(dx: Int, dy: Int) {
        guard expandedFolderID == nil else { return }
        let entries = activeEntries
        guard !entries.isEmpty else { return }
        let columns = max(1, preferences.columns)
        guard let current = entries.firstIndex(where: { $0.id == highlightedEntryID }) else {
            highlightedEntryID = entries.first?.id
            return
        }
        let step = dx + dy * columns
        let next = current + step
        if next < 0 || next >= entries.count {
            if !isSearching, dx != 0, pageCount > 1 {
                changePage(dx > 0 ? 1 : -1)
                highlightedEntryID = currentEntries.first?.id
            }
            return
        }
        highlightedEntryID = entries[next].id
    }

    func handleEnter() {
        guard expandedFolderID == nil, !isDeleteMode else { return }
        let entries = activeEntries
        guard !entries.isEmpty else { return }
        let entry = entries.first { $0.id == highlightedEntryID } ?? entries[0]
        open(entry: entry)
    }

    /// 返回 true 表示本次 Esc 已被内部状态消费，无需关闭浮层。
    func handleEscape() -> Bool {
        if isDraggingItem {
            cancelManualDrag()
            return true
        }
        if isSearching {
            query = ""
            highlightedEntryID = nil
            return true
        }
        if expandedFolderID != nil {
            requestCloseFolder()
            return true
        }
        if isDeleteMode {
            isDeleteMode = false
            return true
        }
        if !selectedEntryIDs.isEmpty {
            clearSelection()
            return true
        }
        return false
    }

    func openSettings() {
        onHideOverlay?()
        onOpenSettings?()
    }

    func showStatus(_ message: String) {
        statusMessage = message
    }

    // MARK: - 菜单与批量操作意图

    var folderEntries: [FolderMenuEntry] {
        layout.pages.flatMap { $0 }.compactMap { entry in
            entry.folder.map { FolderMenuEntry(id: entry.id, name: $0.name) }
        }
    }

    func folderEntry(with id: String) -> GridEntry? {
        layout.pages.flatMap { $0 }.first { $0.id == id && $0.isFolder }
    }

    func appIDForEntry(_ entryID: String) -> String? {
        if entryID.hasPrefix("app:") { return String(entryID.dropFirst(4)) }
        return layout.pages.flatMap { $0 }.first { $0.id == entryID }?.appID
    }

    func requestRename(_ appID: String) { pendingRenameAppID = appID }
    func requestTrash(_ appID: String) { pendingTrashAppID = appID }

    /// 请求关闭展开的文件夹：先播放缩回原位的动画，再移除面板。
    func requestCloseFolder() {
        guard expandedFolderID != nil, !isFolderCollapsing else { return }
        collapsingFolder = expandedFolder
        isFolderCollapsing = true
        expandedFolderID = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
            self?.collapsingFolder = nil
            self?.isFolderCollapsing = false
        }
    }

    func requestFolderRename(_ entryID: String) {
        expandedFolderID = entryID
        pendingFolderRenameID = entryID
    }

    func hideSelected() {
        var ids: [String] = []
        for entryID in selectedEntryIDs {
            if let appID = appIDForEntry(entryID) {
                ids.append(appID)
            } else if let folder = folderEntry(with: entryID)?.folder {
                ids.append(contentsOf: folder.appIDs)
            }
        }
        hide(ids)
        clearSelection()
        showStatus("已隐藏 \(ids.count) 个应用，可在设置中恢复")
    }

    func createFolderFromSelection() {
        let ids = selectedEntryIDs.compactMap { appIDForEntry($0) }
        guard ids.count >= 2 else {
            showStatus("请按住 ⌘ 或 Shift 框选至少两个应用")
            return
        }
        createFolder(appIDs: ids)
        clearSelection()
    }

    func moveSelectionToFolder(_ folderEntryID: String) {
        let ids = selectedEntryIDs.compactMap { appIDForEntry($0) }
        guard !ids.isEmpty else { return }
        addToFolder(appIDs: ids, folderEntryID: folderEntryID)
        clearSelection()
    }

    func selectMultiple(_ ids: [String]) {
        selectedEntryIDs = Set(ids)
        highlightedEntryID = ids.last
    }

    // MARK: - 手动拖拽（虚拟图标 + 边缘自动翻页）

    func beginManualDrag(_ entryID: String) {
        // 只在左键确实按下时进入拖拽，避免布局刷新时手势误触发。
        guard !isDeleteMode, NSEvent.pressedMouseButtons & 1 != 0 else { return }
        manualDragEntryID = entryID
        isDraggingItem = true
        dragStartedAt = Date()
        draggingEntryIDs = selectedEntryIDs.contains(entryID) && selectedEntryIDs.count > 1
            ? Array(selectedEntryIDs)
            : [entryID]
        dropTargetID = nil
        dropIntent = .none

        dragPreview.size = iconSide
        if let appID = appIDForEntry(entryID), let app = appByID[appID] {
            dragPreview.image = icons.image(for: app.path)
            dragPreview.title = app.displayName
        } else if let name = folderEntry(with: entryID)?.folder?.name {
            dragPreview.image = nil
            dragPreview.title = name
        }
        dragPreview.location = Self.windowPoint(from: NSEvent.mouseLocation)
    }

    /// 按当前网格的实际布局反推出图标边长，与页面上的图标保持一致。
    /// 当前网格图标的边长（按网格实际布局反推）。
    /// 文件夹展开面板里的图标直接使用它，尺寸与主网格完全相同。
    var iconSide: CGFloat {
        guard gridFrame.width > 0, gridFrame.height > 0 else { return 96 }
        let cols = max(1, preferences.columns)
        let rows = max(1, preferences.rows)
        let hSpacing = CGFloat(preferences.iconHorizontalSpacing)
        let vSpacing = CGFloat(preferences.iconVerticalSpacing)
        let cellWidth = (gridFrame.width - hSpacing * CGFloat(cols - 1)) / CGFloat(cols)
        let cellHeight = (gridFrame.height - vSpacing * CGFloat(rows - 1)) / CGFloat(rows)
        let cell = min(cellWidth, cellHeight)
        let nameSpace: CGFloat = preferences.showAppNames ? 50 : 14
        let base = min(max(28, cell - nameSpace - 10), 200)
        let scale = min(max(CGFloat(preferences.iconSizeScale), 0.4), 1.0)
        return max(24, base * scale)
    }

    /// 当前展开的文件夹条目；条目已失效时返回 nil，界面据此恢复正常网格。
    var expandedFolder: GridEntry? {
        guard let id = expandedFolderID else { return nil }
        return visiblePages.flatMap { $0 }.first { $0.id == id }
    }

    /// 返回窗口坐标命中的网格条目；落在格子空隙或网格外时返回 nil。
    func gridEntryID(at point: CGPoint) -> String? {
        var hitID: String?
        var hitArea: CGFloat = .greatestFiniteMagnitude
        for (id, frame) in iconFrames where frame.contains(point) {
            let area = frame.width * frame.height
            if area < hitArea {
                hitArea = area
                hitID = id
            }
        }
        return hitID
    }

    func isPointOnGridCell(_ point: CGPoint) -> Bool {
        gridEntryID(at: point) != nil
    }

    func updateManualDrag() {
        guard isDraggingItem, manualDragEntryID != nil else { return }
        // 鼠标已松开但 onEnded 未到达时兜底结束拖拽，避免残留空位提示。
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            finishManualDrag()
            return
        }
        let point = Self.windowPoint(from: NSEvent.mouseLocation)
        dragPreview.location = point
        updateDropTarget(at: point)
        autoPageIfNeeded(at: point)
    }

    func finishManualDrag() {
        guard isDraggingItem, let sourceEntryID = manualDragEntryID else { return }
        let targetID = dropTargetID
        let intent = dropIntent
        let dragged = draggingEntryIDs
        cancelManualDrag()
        applyManualDrop(
            draggedIDs: dragged,
            sourceEntryID: sourceEntryID,
            targetID: targetID,
            intent: intent
        )
    }

    func cancelManualDrag() {
        isDraggingItem = false
        dragStartedAt = .distantPast
        draggingEntryIDs = []
        dropTargetID = nil
        dropIntent = .none
        manualDragEntryID = nil
    }

    func updateDropTarget(_ id: String?, intent: DropIntent) {
        if dropTargetID != id || dropIntent != intent {
            dropTargetID = id
            dropIntent = intent
        }
    }

    /// 兼容旧的拖拽会话清理入口（超时监视器仍会调用）。
    func endDrag() {
        cancelManualDrag()
    }

    private func updateDropTarget(at point: CGPoint) {
        guard gridFrame.width > 0, gridFrame.height > 0 else { return }

        let cols = max(1, preferences.columns)
        let rows = max(1, preferences.rows)
        let hSpacing = CGFloat(preferences.iconHorizontalSpacing)
        let vSpacing = CGFloat(preferences.iconVerticalSpacing)
        let cellWidth = max(1, (gridFrame.width - hSpacing * CGFloat(cols - 1)) / CGFloat(cols))
        let cellHeight = max(1, (gridFrame.height - vSpacing * CGFloat(rows - 1)) / CGFloat(rows))
        let local = CGPoint(x: point.x - gridFrame.minX, y: point.y - gridFrame.minY)

        guard local.x >= 0, local.y >= 0,
              local.x < gridFrame.width, local.y < gridFrame.height else {
            updateDropTarget(nil, intent: .insert)
            return
        }

        let col = min(cols - 1, max(0, Int(local.x / (cellWidth + hSpacing))))
        let row = min(rows - 1, max(0, Int(local.y / (cellHeight + vSpacing))))
        let index = row * cols + col
        let entries = currentEntries
        guard index < entries.count else {
            updateDropTarget(nil, intent: .insert)
            return
        }

        let entry = entries[index]
        if draggingEntryIDs.contains(entry.id) {
            // 拖回自己所在的格子等于放回原处，不应触发任何重排。
            updateDropTarget(entry.id, intent: .none)
            return
        }
        if entry.isFolder {
            updateDropTarget(entry.id, intent: .merge)
            return
        }

        let x = (local.x - CGFloat(col) * (cellWidth + hSpacing)) / cellWidth
        let y = (local.y - CGFloat(row) * (cellHeight + vSpacing)) / cellHeight
        if (0.22...0.78).contains(x) && (0.10...0.90).contains(y) {
            updateDropTarget(entry.id, intent: .folder)
        } else {
            updateDropTarget(entry.id, intent: .insert)
        }
    }

    private func autoPageIfNeeded(at point: CGPoint) {
        let width = NSScreen.main?.frame.width ?? 2560
        guard Date().timeIntervalSince(lastAutoPageAt) > 0.7 else { return }
        if point.x < 80, currentPage > 0 {
            lastAutoPageAt = Date()
            changePage(-1)
        } else if point.x > width - 80, currentPage < pageCount - 1 {
            lastAutoPageAt = Date()
            changePage(1)
        }
    }

    private func applyManualDrop(
        draggedIDs: [String],
        sourceEntryID: String,
        targetID: String?,
        intent: DropIntent
    ) {
        // 放回原处：不移动、不重排。
        guard intent != .none else { return }

        let appIDs = draggedIDs.compactMap { appIDForEntry($0) }

        if let targetID, let entry = folderEntry(with: targetID), entry.folder != nil, !appIDs.isEmpty {
            addToFolder(appIDs: appIDs, folderEntryID: entry.id)
            return
        }

        if intent == .folder, let targetID,
           let sourceApp = appIDForEntry(sourceEntryID),
           let targetApp = appIDForEntry(targetID) {
            createFolder(appIDs: [sourceApp, targetApp])
            return
        }

        move(entryIDs: draggedIDs, toPage: currentPage, before: targetID)
    }

    /// 屏幕坐标（原点左下）转窗口内坐标（原点左上）。
    private static func windowPoint(from screenPoint: CGPoint) -> CGPoint {
        let frame = NSScreen.main?.frame ?? .zero
        return CGPoint(x: screenPoint.x - frame.minX, y: frame.maxY - screenPoint.y)
    }
}
