import Foundation
import CoreFoundation

/// 扫描期一次性构建匹配索引；输入时只做内存比较，避免热路径重复做拼音转换。
final class SearchIndex {
    private struct Entry {
        let app: AppItem
        let name: String
        let defaultName: String
        let compactName: String
        let compactDefaultName: String
        let alias: String
        let pinyinFull: String
        let pinyinInitials: String
        let abbreviation: String
        let bundleID: String
    }

    private var entries: [Entry] = []

    func rebuild(from apps: [AppItem]) {
        entries = apps.map(makeEntry)
    }

    func rankedMatches(query: String) -> [AppItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }
        let compact = needle.filter { !$0.isWhitespace }

        var scored: [(AppItem, Int)] = []
        scored.reserveCapacity(entries.count)
        for entry in entries {
            let score = Self.score(entry: entry, needle: needle, compact: compact)
            if score > 0 { scored.append((entry.app, score)) }
        }
        return scored.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.0.displayName.localizedStandardCompare($1.0.displayName) == .orderedAscending
        }.map(\.0)
    }

    private func makeEntry(_ app: AppItem) -> Entry {
        let name = app.displayName.lowercased()
        let defaultName = app.defaultName.lowercased()
        let alias = (app.alias ?? "").lowercased()
        let pinyin = Self.pinyin(of: app.displayName)
        return Entry(
            app: app,
            name: name,
            defaultName: defaultName,
            compactName: name.filter { !$0.isWhitespace },
            compactDefaultName: defaultName.filter { !$0.isWhitespace },
            alias: alias,
            pinyinFull: pinyin.full,
            pinyinInitials: pinyin.initials,
            abbreviation: Self.abbreviation(of: app.displayName),
            bundleID: (app.bundleIdentifier ?? "").lowercased()
        )
    }

    private static func score(entry: Entry, needle: String, compact: String) -> Int {
        if entry.name == needle || entry.alias == needle { return 100 }
        if entry.name.hasPrefix(needle) || entry.alias.hasPrefix(needle) { return 90 }
        if !compact.isEmpty, entry.name.hasPrefix(compact) || entry.compactName.hasPrefix(compact) { return 84 }
        if entry.name.contains(needle) || entry.defaultName.contains(needle) || entry.alias.contains(needle) { return 74 }
        if !compact.isEmpty, entry.compactName.contains(compact) || entry.compactDefaultName.contains(compact) { return 70 }
        if entry.pinyinFull.hasPrefix(compact) { return 66 }
        if entry.pinyinInitials.hasPrefix(compact) { return 62 }
        if entry.pinyinFull.contains(compact) { return 52 }
        if entry.abbreviation.hasPrefix(compact) { return 48 }
        if entry.bundleID.contains(needle) { return 28 }
        return 0
    }

    /// 汉字转全拼与拼音首字母；英文/数字按原有分词保留。
    static func pinyin(of text: String) -> (full: String, initials: String) {
        guard let cf = CFStringCreateMutableCopy(kCFAllocatorDefault, 0, text as CFString) else {
            return ("", "")
        }
        CFStringTransform(cf, nil, kCFStringTransformMandarinLatin, false)
        CFStringTransform(cf, nil, kCFStringTransformStripDiacritics, false)

        let latin = (cf as String).lowercased()
        let syllables = latin.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return (syllables.joined(), syllables.compactMap(\.first).map(String.init).joined())
    }

    /// 驼峰与分隔符缩写的首字母串，例如 "Visual Studio Code" -> "vsc"。
    static func abbreviation(of text: String) -> String {
        let words = text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var result = ""
        for word in words {
            guard let first = word.first else { continue }
            result.append(Character(String(first).lowercased()))
            if word.allSatisfy({ $0.isUppercase }) { continue }
            let camel = word.dropFirst().filter { $0.isUppercase }
            result += String(camel).lowercased()
        }
        return result
    }
}
