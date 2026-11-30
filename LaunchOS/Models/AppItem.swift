import Foundation

enum AppSource: String, Codable, CaseIterable, Identifiable {
    case system
    case user
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L("enum.sysapps")
        case .user: L("enum.apps")
        case .custom: L("enum.custom")
        }
    }
}

struct AppItem: Identifiable, Codable, Hashable {
    /// 标准化后的 bundle 路径，作为跨重启稳定的去重与布局键。
    var id: String
    var path: String
    var bundleIdentifier: String?
    var defaultName: String
    var alias: String?
    var source: AppSource
    /// 所在子目录的本地化名称（如「实用工具」），仅用于首次生成虚拟文件夹。
    var groupName: String? = nil
    var fileSize: Int64
    var addedDate: Date
    var lastOpenedDate: Date?
    var launchCount: Int

    var bundleURL: URL { URL(fileURLWithPath: path) }
    var displayName: String { alias ?? defaultName }
    var sourceRaw: String { source.rawValue }
    var lastOpenedTime: TimeInterval { lastOpenedDate?.timeIntervalSince1970 ?? 0 }

    static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter
    }()

    var formattedSize: String {
        fileSize > 0 ? Self.byteFormatter.string(fromByteCount: fileSize) : "—"
    }
}
