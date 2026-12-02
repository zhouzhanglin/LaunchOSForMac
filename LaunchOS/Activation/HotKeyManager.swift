import AppKit
import Carbon
import Foundation
import OSLog

/// Carbon 全局热键：无需辅助功能权限即可注册；冲突时返回可读状态并保留菜单栏入口。
@MainActor
final class HotKeyManager {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "hotkey")
    private static let signature: OSType = 0x4C41554E // 'LAUN'
    private static let f4ID: UInt32 = 2
    private static let f4KeyCode: UInt32 = 0x76

    private var handlerRef: EventHandlerRef?
    private var keyRefs: [EventHotKeyRef] = []
    private var observer: NSObjectProtocol?
    private let onTrigger: () -> Void

    init(onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
    }

    /// macOS 把顶部 F4 作为启动台 / 显示App 的功能键时，Carbon 热键虽然注册成功，
    /// 但按键会被系统优先消费，LaunchOS 收不到普通 F4。
    /// 只有开启“将 F1、F2 等键用作标准功能键”后，F4 才会作为普通按键发出。
    nonisolated static func systemF4Occupied() -> Bool {
        let standardFunctionKeys = UserDefaults.standard.object(forKey: "com.apple.keyboard.fnState") as? Bool ?? false
        return !standardFunctionKeys
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    @discardableResult
    func register(preferences: Preferences) -> String {
        unregister()
        guard preferences.hotKeyEnabled else { return L("sta.off") }
        guard installHandler() else { return L("sta.nokeyhandler") }

        observer = NotificationCenter.default.addObserver(
            forName: .launchOSHotKey,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onTrigger() }
        }

        guard registerOne(keyCode: Self.f4KeyCode, modifiers: 0, id: Self.f4ID) else {
            return L("sta.conflict") + "：F4"
        }
        // 注册成功不代表能收到按键：系统功能键会先消费 F4。
        if Self.systemF4Occupied() { return L("sta.conflict") + "：F4" }
        return L("sta.reg") + " F4"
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
