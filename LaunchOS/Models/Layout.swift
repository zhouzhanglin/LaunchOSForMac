import Foundation

struct FolderItem: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var appIDs: [String]
}

struct GridEntry: Identifiable, Codable, Hashable {
    var id: String
    var appID: String?
    var folder: FolderItem?

    var isFolder: Bool { folder != nil }

    static func app(_ appID: String) -> GridEntry {
        GridEntry(id: "app:\(appID)", appID: appID, folder: nil)
    }

    static func folder(_ folder: FolderItem) -> GridEntry {
        GridEntry(id: "folder:\(folder.id.uuidString)", appID: nil, folder: folder)
    }
}

struct LaunchpadLayout: Codable, Equatable {
    var pages: [[GridEntry]]
    var hiddenAppIDs: [String]
    var aliases: [String: String]
    var schemaVersion: Int

    static let currentSchema = 1

    static var empty: LaunchpadLayout {
        LaunchpadLayout(pages: [[]], hiddenAppIDs: [], aliases: [:], schemaVersion: currentSchema)
    }

    /// 从磁盘读取后统一规范化，避免缺页、重复条目与损坏数据进入 UI。
    func normalized(knownAppIDs: Set<String>) -> LaunchpadLayout {
        var result = LaunchpadLayout.empty
        result.pages = []
        var seen = Set<String>()
        var seenFolders = Set<UUID>()

        for page in pages {
            var cleanPage: [GridEntry] = []
            for entry in page {
                if let appID = entry.appID {
                    guard knownAppIDs.contains(appID), seen.insert(appID).inserted else { continue }
                    cleanPage.append(.app(appID))
                } else if var folder = entry.folder {
                    guard seenFolders.insert(folder.id).inserted else { continue }
                    folder.appIDs = folder.appIDs.filter { knownAppIDs.contains($0) && seen.insert($0).inserted }
                    guard !folder.appIDs.isEmpty else { continue }
                    cleanPage.append(.folder(folder))
                }
            }
            if !cleanPage.isEmpty { result.pages.append(cleanPage) }
        }

        if result.pages.isEmpty { result.pages = [[]] }
        result.hiddenAppIDs = Array(Set(hiddenAppIDs)).filter { knownAppIDs.contains($0) }
        result.aliases = aliases.filter { knownAppIDs.contains($0.key) && !$0.value.isEmpty }
        result.schemaVersion = Self.currentSchema
        return result
    }
}
