import Foundation

/// 界面语言。跟随系统时按系统首选语言在中文/英文之间选择。
enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system
    case chinese
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        // 语言名称固定用各自语言的写法，不随当前界面语言变化。
        case .system: L("enum.system")
        case .chinese: "简体中文"
        case .english: "English"
        }
    }
}

/// 应用内界面语言。语言选择立即生效，无需重启。
///
/// 翻译表的 key 统一使用英文，中文与英文两份 `Localizable.strings` 放在对应 `.lproj` 中；
/// 英文表里 key 与 value 相同，取不到翻译时也直接回退成英文 key。
final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()

    private let defaultsKey = "LaunchOS.interfaceLanguage"

    @Published private(set) var language: AppLanguage = .system

    /// 实际使用的资源语言。
    private var resolved: String {
        switch language {
        case .chinese: return "zh-Hans"
        case .english: return "en"
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("zh") ? "zh-Hans" : "en"
        }
    }

    private var bundle: Bundle? {
        guard let path = Bundle.main.path(forResource: resolved, ofType: "lproj"),
              let bundle = Bundle(path: path)
        else { return nil }
        return bundle
    }

    init() {
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let saved = AppLanguage(rawValue: raw) {
            language = saved
        }
    }

    func setLanguage(_ value: AppLanguage) {
        guard value != language else { return }
        language = value
        UserDefaults.standard.set(value.rawValue, forKey: defaultsKey)
        objectWillChange.send()
        // 菜单栏是 AppKit 构建的，需重建才会换文案。
        NotificationCenter.default.post(name: .launchOSPreferencesChanged, object: nil)
    }

    /// 用英文 key 取当前语言的文案；缺翻译时返回 key 本身（英文）。
    func text(_ key: String) -> String {
        bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}

/// 便捷本地化函数，key 使用英文。
func L(_ key: String) -> String {
    LocalizationManager.shared.text(key)
}
