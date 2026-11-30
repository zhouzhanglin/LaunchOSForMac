import AppKit
import SwiftUI

final class RecorderState: ObservableObject {
    @Published var recording = false
}

struct HotKeyRecorderView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var state = RecorderState()

    var body: some View {
        HStack(spacing: 10) {
            Button {
                state.recording = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: state.recording ? "waveform" : "keyboard")
                    Text(state.recording ? L("key.record") : self.currentLabel)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .frame(width: 232)
            }
            .buttonStyle(.borderedProminent)
            .tint(state.recording ? .orange : .accentColor)

            Button(L("key.f4.restore")) {
                store.updatePreferences {
                    $0.hotKeyKeyCode = 0x76
                    $0.hotKeyModifiers = 0
                }
            }
            .buttonStyle(.bordered)
        }
        .background(
            KeyEventCatcher(state: state) { keyCode, modifiers in
                store.updatePreferences {
                    $0.hotKeyKeyCode = keyCode
                    $0.hotKeyModifiers = modifiers
                }
                state.recording = false
            } onCancel: {
                state.recording = false
            }
        )
    }

    private var currentLabel: String {
        HotKeyManager.describe(
            keyCode: store.preferences.hotKeyKeyCode,
            modifiers: store.preferences.hotKeyModifiers
        )
    }
}

private final class KeyEventCoordinator {
    var monitor: Any?
    weak var state: RecorderState?
    var onKey: ((UInt32, UInt32) -> Void)?
    var onCancel: (() -> Void)?
}

private struct KeyEventCatcher: NSViewRepresentable {
    @ObservedObject var state: RecorderState
    let onKey: (UInt32, UInt32) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> KeyEventCoordinator { KeyEventCoordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        let coordinator = context.coordinator
        coordinator.state = state
        coordinator.onKey = onKey
        coordinator.onCancel = onCancel
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            let info = KeyEventInfo(event)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard coordinator.state?.recording == true else { return false }
                if info.keyCode == 53 {
                    coordinator.onCancel?()
                    return true
                }
                let flags = info.flags.intersection([.command, .option, .control, .shift])
                let isFunctionKey = (0x7A...0x81).contains(info.keyCode) || info.keyCode == 0x76
                guard !flags.isEmpty || isFunctionKey else { return false }
                coordinator.onKey?(UInt32(info.keyCode), HotKeyManager.carbonModifiers(info.flags))
                return true
            }
            return consumed ? nil : event
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.state = state
        context.coordinator.onKey = onKey
        context.coordinator.onCancel = onCancel
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: KeyEventCoordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }
}
