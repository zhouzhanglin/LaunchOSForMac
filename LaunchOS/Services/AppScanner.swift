import Foundation
import CoreServices
import OSLog

struct AppScanner {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "scanner")

    private struct Candidate {
        let url: URL
        let source: AppSource
        let groupName: String?
    }

    /// 返回 (目录, 来源) 列表，按标准化路径去重。
    static func directories(custom: [String]) -> [(URL, AppSource)] {
        var result: [(URL, AppSource)] = [
            (URL(fileURLWithPath: "/Applications"), .user),
            (URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications"), .user),
            (URL(fileURLWithPath: "/System/Applications"), .system),
        ]
        result += custom.map { (URL(fileURLWithPath: $0), AppSource.custom) }

        var seen = Set<String>()
        return result.filter { seen.insert($0.0.standardizedFileURL.path).inserted }
    }

    func scan(customDirectories: [String]) async -> [AppItem] {
        let candidates = Self.collectCandidates(customDirectories: customDirectories)
        guard !candidates.isEmpty else { return [] }

        // Bundle 解析与 Spotlight 查询是扫描阶段的主要耗时，用任务组并发处理。
        let items = await withTaskGroup(of: AppItem?.self, returning: [AppItem].self) { group in
            for candidate in candidates {
                group.addTask {
                    let id = candidate.url.resolvingSymlinksInPath().standardizedFileURL.path
                    return Self.makeItem(
                        url: candidate.url,
                        id: id,
                        source: candidate.source,
                        groupName: candidate.groupName
                    )
                }
            }
            var result: [AppItem] = []
            result.reserveCapacity(candidates.count)
            for await item in group {
                if let item { result.append(item) }
            }
            return result
        }

        return items.sorted {
            $0.defaultName.localizedStandardCompare($1.defaultName) == .orderedAscending
        }
    }

    func sizes(for apps: [AppItem]) async -> [String: Int64] {
        await Task.detached(priority: .utility) {
            var result: [String: Int64] = [:]
            result.reserveCapacity(apps.count)
            for app in apps {
                result[app.id] = Self.size(of: app.bundleURL)
            }
            return result
        }.value
    }

    nonisolated static func size(of url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    private nonisolated static func collectCandidates(customDirectories: [String]) -> [Candidate] {
        var candidates: [Candidate] = []
        var seen = Set<String>()
        for (directory, source) in directories(custom: customDirectories) {
            collect(
                directory: directory,
                depth: 0,
                source: source,
                groupName: nil,
                into: &candidates,
                seen: &seen
            )
        }
        return candidates
    }

    /// 只枚举顶层与一层子目录；忽略 .app 包内嵌套的 .app，避免系统套件产生噪音条目。
    private nonisolated static func collect(
        directory: URL,
        depth: Int,
        source: AppSource,
        groupName: String?,
        into candidates: inout [Candidate],
        seen: inout Set<String>
    ) {
        guard depth <= 1 else { return }
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .creationDateKey, .addedToDirectoryDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            logger.warning("应用目录不可读")
            return
        }

        for url in urls {
            if url.pathExtension == "app" {
                guard !url.path.dropLast(url.lastPathComponent.count).contains(".app/") else { continue }
                let id = url.resolvingSymlinksInPath().standardizedFileURL.path
                guard seen.insert(id).inserted else { continue }
                candidates.append(Candidate(url: url, source: source, groupName: groupName))
            } else if depth == 0, isDirectory(url) {
                // 系统应用目录的一层子目录（如 Utilities）作为默认虚拟文件夹来源。
                let childGroup = source == .system ? localizedFolderName(url) : nil
                collect(
                    directory: url,
                    depth: 1,
                    source: source,
                    groupName: childGroup,
                    into: &candidates,
                    seen: &seen
                )
            }
        }
    }

    private nonisolated static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// 子目录的本地化显示名；中文系统下 Utilities 会显示为「实用工具」。
    private nonisolated static func localizedFolderName(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        if name != url.lastPathComponent { return name }
        let fallback = [
            "Utilities": "实用工具",
            "Applications": "应用程序",
            "Developer": "开发者",
        ]
        return fallback[url.lastPathComponent] ?? name
    }

    private nonisolated static func makeItem(
        url: URL,
        id: String,
        source: AppSource,
        groupName: String?
    ) -> AppItem {
        let bundle = Bundle(url: url)
        let info = bundle?.infoDictionary
        let name = (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent

        let values = try? url.resourceValues(forKeys: [.creationDateKey, .addedToDirectoryDateKey])
        let added = values?.addedToDirectoryDate ?? values?.creationDate ?? .distantPast

        return AppItem(
            id: id,
            path: url.path,
            bundleIdentifier: bundle?.bundleIdentifier,
            defaultName: name,
            alias: nil,
            source: source,
            groupName: groupName,
            fileSize: 0,
            addedDate: added,
            lastOpenedDate: lastUsedDate(for: url),
            launchCount: 0
        )
    }

    private nonisolated static func lastUsedDate(for url: URL) -> Date? {
        guard let item = MDItemCreate(kCFAllocatorDefault, url.path as CFString) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
