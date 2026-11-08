import AppKit
import Foundation
import OSLog

enum AppActionError: LocalizedError {
    case missingBundle
    case outsideAllowedDirectories
    case systemAppProtected
    case trashFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingBundle: "应用包已不存在，可能已被移动或删除。"
        case .outsideAllowedDirectories: "该应用不在允许卸载的目录内。"
        case .systemAppProtected: "系统内置应用受系统保护，不能卸载。"
        case .trashFailed(let reason): "移到废纸篓失败：\(reason)"
        }
    }
}

/// 封装所有会影响系统状态的操作；删除语义只使用废纸篓。
struct AppActions {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "actions")

    static func writableRoots(customDirectories: [String]) -> [URL] {
        var roots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications"),
        ]
        roots += customDirectories.map { URL(fileURLWithPath: $0) }
        return roots.map { $0.resolvingSymlinksInPath().standardizedFileURL }
    }

    static func canMoveToTrash(_ app: AppItem, customDirectories: [String]) -> Bool {
        guard app.source != .system else { return false }
        let resolved = app.bundleURL.resolvingSymlinksInPath().standardizedFileURL
        return writableRoots(customDirectories: customDirectories).contains { root in
            resolved.path.hasPrefix(root.path.hasSuffix("/") ? root.path : root.path + "/")
        }
    }

    func launch(_ app: AppItem, completion: @escaping (Error?) -> Void = { _ in }) {
        guard FileManager.default.fileExists(atPath: app.path) else {
            completion(AppActionError.missingBundle)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: app.bundleURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error {
                    Self.logger.error("启动应用失败: \(error.localizedDescription, privacy: .public)")
                }
                completion(error)
            }
        }
    }

    func revealInFinder(_ app: AppItem) {
        NSWorkspace.shared.activateFileViewerSelecting([app.bundleURL])
    }

    /// 调用方必须先完成二次确认；此处再做一次目录白名单校验，绝不直接 removeItem。
    func moveToTrash(_ app: AppItem, customDirectories: [String]) throws {
        guard FileManager.default.fileExists(atPath: app.path) else {
            throw AppActionError.missingBundle
        }
        guard Self.canMoveToTrash(app, customDirectories: customDirectories) else {
            throw app.source == .system
                ? AppActionError.systemAppProtected
                : AppActionError.outsideAllowedDirectories
        }
        do {
            try FileManager.default.trashItem(at: app.bundleURL, resultingItemURL: nil)
        } catch {
            throw AppActionError.trashFailed(error.localizedDescription)
        }
    }
}
