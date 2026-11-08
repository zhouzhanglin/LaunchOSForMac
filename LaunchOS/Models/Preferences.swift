import Foundation

enum BrowseMode: String, Codable, CaseIterable, Identifiable {
    case paged
    case scroll

    var id: String { rawValue }
    var title: String { self == .paged ? "横向分页" : "纵向滚动" }
}

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
}

enum SortMode: String, Codable, CaseIterable, Identifiable {
    case manual
    case name
    case dateAdded
    case lastOpened
    case frequency

    var id: String { rawValue }
    var title: String {
        switch self {
        case .manual: "手动排序"
        case .name: "按名称"
        case .dateAdded: "按添加日期"
        case .lastOpened: "按最近打开"
        case .frequency: "按使用频率"
        }
    }
}

enum HotCorner: String, Codable, CaseIterable, Identifiable {
    case none
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "关闭"
        case .topLeft: "左上角"
        case .topRight: "右上角"
        case .bottomLeft: "左下角"
        case .bottomRight: "右下角"
        }
    }
}

enum ScreenStrategy: String, Codable, CaseIterable, Identifiable {
    case main
    case active
    case pointer

    var id: String { rawValue }
    var title: String {
        switch self {
        case .main: "主显示器"
        case .active: "当前活动显示器"
        case .pointer: "鼠标所在显示器"
        }
    }
}

enum DockMenuMode: String, Codable, CaseIterable, Identifiable {
    case all
    case recent

    var id: String { rawValue }
    var title: String { self == .all ? "全部应用（按名称）" : "最近使用" }
}

struct Preferences: Codable, Equatable {
    var columns: Int = 8
    var rows: Int = 5
    var browseMode: BrowseMode = .paged
    /// 反转滚轮翻页方向，适配不同设备与个人习惯。
    var pageScrollReversed: Bool = false
    var blurStrength: Double = 0.62
    var showAppNames: Bool = true
    var showFolderNames: Bool = true
    var appearance: AppearanceMode = .system
    var sortMode: SortMode = .manual
    var screenStrategy: ScreenStrategy = .main
    var rememberPage: Bool = true
    var dockMenuMode: DockMenuMode = .all
    var customDirectories: [String] = []

    /// 图标之间的横向间距（pt）。
    var iconHorizontalSpacing: Double = 14
    /// 图标行之间的纵向间距（pt）。
    var iconVerticalSpacing: Double = 0

    /// 图标相对自适应上限的缩放比例，1.0 为最大，默认略小一些。
    var iconSizeScale: Double = 0.85

    var hotKeyEnabled: Bool = true
    /// Carbon 虚拟键码，默认 F4。
    var hotKeyKeyCode: UInt32 = 0x76
    /// Carbon 修饰键掩码，0 表示不按修饰键。
    var hotKeyModifiers: UInt32 = 0
    var f4Enabled: Bool = false
    var hotCornerEnabled: Bool = false
    var hotCorner: HotCorner = .topLeft

    init() {}

    /// 用 decodeIfPresent 逐项读取，保证旧版本偏好文件新增字段后仍能加载，
    /// 不会因为缺少某个键而整体回退成默认值。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func decode<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }

        columns = decode(.columns, 8)
        rows = decode(.rows, 5)
        browseMode = decode(.browseMode, .paged)
        pageScrollReversed = decode(.pageScrollReversed, false)
        blurStrength = decode(.blurStrength, 0.62)
        showAppNames = decode(.showAppNames, true)
        showFolderNames = decode(.showFolderNames, true)
        appearance = decode(.appearance, .system)
        sortMode = decode(.sortMode, .manual)
        screenStrategy = decode(.screenStrategy, .main)
        rememberPage = decode(.rememberPage, true)
        dockMenuMode = decode(.dockMenuMode, .all)
        customDirectories = decode(.customDirectories, [])
        iconHorizontalSpacing = decode(.iconHorizontalSpacing, 14)
        iconVerticalSpacing = decode(.iconVerticalSpacing, 0)
        iconSizeScale = decode(.iconSizeScale, 0.85)
        hotKeyEnabled = decode(.hotKeyEnabled, true)
        hotKeyKeyCode = decode(.hotKeyKeyCode, 0x76)
        hotKeyModifiers = decode(.hotKeyModifiers, 0)
        f4Enabled = decode(.f4Enabled, false)
        hotCornerEnabled = decode(.hotCornerEnabled, false)
        hotCorner = decode(.hotCorner, .topLeft)
    }

    var pageSize: Int { max(1, columns) * max(1, rows) }

    var clamped: Preferences {
        var value = self
        value.columns = min(max(value.columns, 4), 14)
        value.rows = min(max(value.rows, 2), 10)
        value.blurStrength = min(max(value.blurStrength, 0), 1)
        value.iconHorizontalSpacing = min(max(value.iconHorizontalSpacing, 4), 40)
        value.iconVerticalSpacing = min(max(value.iconVerticalSpacing, 0), 32)
        value.iconSizeScale = min(max(value.iconSizeScale, 0.5), 1.0)
        value.customDirectories = Array(Set(value.customDirectories.filter { !$0.isEmpty })).sorted()
        return value
    }
}
