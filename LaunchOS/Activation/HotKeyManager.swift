import AppKit
import Carbon
import Foundation
import OSLog

/// Carbon 全局热键：无需辅助功能权限即可注册；冲突时返回可读状态并保留菜单栏入口。
@MainActor
final class HotKeyManager {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "hotkey")
    private static let signature: OSType = 0x4C41554E // 'LAUN'
    private static let customID: UInt32 = 1
    private static let f4ID: UInt32 = 2
    private static let f4KeyCode: UInt32 = 0x76

    private var handlerRef: EventHandlerRef?
    private var keyRefs: [EventHotKeyRef] = []
    private var observer: NSObjectProtocol?
    private let onTrigger: () -> Void

    init(onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    @discardableResult
    func register(preferences: Preferences) -> String {
        unregister()
        guard preferences.hotKeyEnabled || preferences.f4Enabled else { return L("sta.off") }
        guard installHandler() else { return L("sta.nokeyhandler") }

        observer = NotificationCenter.default.addObserver(
            forName: .launchOSHotKey,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onTrigger() }
        }

        var labels: [String] = []
        var conflicts: [String] = []

        if preferences.hotKeyEnabled {
            let label = Self.describe(keyCode: preferences.hotKeyKeyCode, modifiers: preferences.hotKeyModifiers)
            if registerOne(
                keyCode: preferences.hotKeyKeyCode,
                modifiers: preferences.hotKeyModifiers,
                id: Self.customID
            ) {
                labels.append(label)
            } else {
                conflicts.append(label)
            }
        }

        let duplicateF4 = preferences.hotKeyEnabled
            && preferences.hotKeyKeyCode == Self.f4KeyCode
            && preferences.hotKeyModifiers == 0
        if preferences.f4Enabled && !duplicateF4 {
            if registerOne(keyCode: Self.f4KeyCode, modifiers: 0, id: Self.f4ID) {
                labels.append("F4")
            } else {
                conflicts.append("F4")
            }
        }

        if labels.isEmpty && conflicts.isEmpty { return L("sta.off") }
        if conflicts.isEmpty { return L("sta.reg") + " " + labels.joined(separator: " / ") }
        return L("sta.conflict") + "：" + conflicts.joined(separator: " / ") + (labels.isEmpty ? "" : "（" + L("sta.reg") + " " + labels.joined(separator: " / ") + "）")
    }

    func unregister() {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        for ref in keyRefs { UnregisterEventHotKey(ref) }
        keyRefs.removeAll()
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    static func describe(keyCode: UInt32, modifiers: UInt32) -> String {
        var prefix = ""
        if modifiers & UInt32(controlKey) != 0 { prefix += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { prefix += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { prefix += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { prefix += "⌘" }
        if (0x7A...0x81).contains(keyCode) { return prefix + "F\(keyCode - 0x7A + 1)" }
        if keyCode == 0x76 { return prefix + "F4" }
        if keyCode == 0x31 { return prefix + "Space" }
        if (0x00...0x2F).contains(keyCode) {
            let map: [UInt32: String] = [
                0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H",
                34: "I", 38: "J", 40: "K", 37: "L", 46: "M", 45: "N", 31: "O",
                35: "P", 12: "Q", 15: "R", 1: "S", 17: "T", 32: "U", 9: "V",
                13: "W", 7: "X", 16: "Y", 6: "Z",
            ]
            return prefix + (map[keyCode] ?? "键\(keyCode)")
        }
        return prefix + "键\(keyCode)"
    }

    private func installHandler() -> Bool {
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let upp: EventHandlerUPP = { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event!,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr else { return status }
            let id = Int(hotKeyID.id)
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .launchOSHotKey, object: nil, userInfo: ["id": id])
            }
            return noErr
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), upp, 1, &spec, nil, &handlerRef)
        if status != noErr {
            Self.logger.error("安装热键处理器失败")
            return false
        }
        return true
    }

    private func registerOne(keyCode: UInt32, modifiers: UInt32, id: UInt32) -> Bool {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            Self.logger.warning("全局快捷键注册失败或已被系统占用")
            return false
        }
        keyRefs.append(ref)
        return true
    }
}
