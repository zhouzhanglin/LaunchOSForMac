import AppKit
import SwiftUI

@MainActor
func prefBinding<T>(_ store: AppStore, _ keyPath: WritableKeyPath<Preferences, T>) -> Binding<T> {
    Binding(
        get: { store.preferences[keyPath: keyPath] },
        set: { value in store.updatePreferences { $0[keyPath: keyPath] = value } }
    )
}

private enum SettingsTab: String, CaseIterable, Identifiable, Hashable {
    case general
    case appearance
    case layout
    case shortcuts
    case management

    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: L("tab.gen")
        case .appearance: L("tab.appear")
        case .layout: L("tab.layout")
        case .shortcuts: L("tab.keys")
        case .management: L("tab.mgr")
        }
    }
    var icon: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintbrush"
        case .layout: "square.grid.3x3"
        case .shortcuts: "command"
        case .management: "list.bullet.rectangle"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var localization = LocalizationManager.shared
    @State private var tab: SettingsTab = {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--settings-tab"),
           index + 1 < arguments.count,
           let parsed = SettingsTab(rawValue: arguments[index + 1]) {
            return parsed
        }
        if arguments.contains("--tab-management") { return .management }
        return .general
    }()

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 10)

            Divider()

            TabView(selection: $tab) {
                GeneralSettingsView()
                    .tabItem { Label(SettingsTab.general.title, systemImage: SettingsTab.general.icon) }
                    .tag(SettingsTab.general)
                AppearanceSettingsView()
                    .tabItem { Label(SettingsTab.appearance.title, systemImage: SettingsTab.appearance.icon) }
                    .tag(SettingsTab.appearance)
                LayoutSettingsView()
                    .tabItem { Label(SettingsTab.layout.title, systemImage: SettingsTab.layout.icon) }
                    .tag(SettingsTab.layout)
                ShortcutSettingsView()
                    .tabItem { Label(SettingsTab.shortcuts.title, systemImage: SettingsTab.shortcuts.icon) }
                    .tag(SettingsTab.shortcuts)
                AppManagementView()
                    .tabItem { Label(SettingsTab.management.title, systemImage: SettingsTab.management.icon) }
                    .tag(SettingsTab.management)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()
            statusBar
                .padding(.horizontal, 24)
                .padding(.vertical, 9)
        }
        .frame(minWidth: 780, minHeight: 540)
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor, Color.accentColor.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(L("set.title"))
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                Text(L("set.subtitle"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                store.onShowOverlay?()
            } label: {
                Label(L("act.openlp"), systemImage: "arrow.up.right.square")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            Circle().fill(Color.green).frame(width: 7, height: 7)
            Text(String(format: L("bar.apps"), store.apps.count))
            if let date = store.lastRefresh {
                Text("\(L("bar.refreshed")) \(date, format: .dateTime.hour().minute().second())")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let hint = store.permissionHint {
                Text(hint)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Text(store.hotKeyStatus)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .font(.system(size: 10.5))
    }
}

private struct GeneralSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var localization = LocalizationManager.shared

    var body: some View {
        ScrollView {
            Form {
                Section(L("gen.lang")) {
                    Picker(L("gen.lang"), selection: Binding(
                        get: { LocalizationManager.shared.language },
                        set: { LocalizationManager.shared.setLanguage($0) }
                    )) {
                        ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                    }
                    .id(localization.language)
                    Text(L("gen.lang.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Section(L("gen.startup")) {
                    LabeledContent(L("gen.menubar")) {
                        Text(L("gen.menubar.desc")).foregroundStyle(.secondary)
                    }
                    Toggle(L("gen.remember"), isOn: prefBinding(store, \.rememberPage))
                    Picker(L("gen.display"), selection: prefBinding(store, \.screenStrategy)) {
                        ForEach(ScreenStrategy.allCases) { Text($0.title).tag($0) }
                    }
                    .id(localization.language)
                }

                Section(L("gen.sources")) {
                    Text(L("gen.sources.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    ForEach(store.preferences.customDirectories, id: \.self) { path in
                        HStack {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                            Text(path)
                                .font(.system(size: 11.5, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button(role: .destructive) {
                                store.updatePreferences { $0.customDirectories.removeAll { $0 == path } }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    HStack {
                        Button(L("gen.addfolder")) { addDirectory() }
                        Button(L("act.rescan")) { Task { await store.refresh(calculateSizes: true) } }
                    }
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 12)
        }
    }

    private func addDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("act.add")
        panel.message = L("gen.pickdir")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                store.updatePreferences { $0.customDirectories.append(url.path) }
            }
        }
    }
}

private struct AppearanceSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var localization = LocalizationManager.shared

    var body: some View {
        ScrollView {
            Form {
                Section(L("app.theme")) {
                    Picker(L("tab.appear"), selection: prefBinding(store, \.appearance)) {
                        ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .id(localization.language)
                    Text(L("app.theme.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section(L("app.bg")) {
                    Slider(value: prefBinding(store, \.blurStrength), in: 0...1) {
                        Text(L("app.blur"))
                    } minimumValueLabel: {
                        Text(L("app.blur.clear")).font(.system(size: 10)).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text(L("app.blur.soft")).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Text(L("app.bg.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section(L("app.names")) {
                    Toggle(L("app.names.app"), isOn: prefBinding(store, \.showAppNames))
                    Toggle(L("app.names.folder"), isOn: prefBinding(store, \.showFolderNames))
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 12)
        }
    }
}

private struct LayoutSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var localization = LocalizationManager.shared

    var body: some View {
        ScrollView {
            Form {
                Section(L("lay.grid")) {
                    Stepper(value: prefBinding(store, \.columns), in: 4...14) {
                        Text(String(format: L("lay.cols"), store.preferences.columns))
                    }
                    Stepper(value: prefBinding(store, \.rows), in: 2...10) {
                        Text(String(format: L("lay.rows"), store.preferences.rows))
                    }
                    LabeledContent(L("lay.cap")) {
                        Text(String(format: L("lay.cap.n"), store.preferences.pageSize)).foregroundStyle(.secondary)
                    }
                    Slider(value: prefBinding(store, \.iconSizeScale), in: 0.5...1.0, step: 0.05) {
                        Text(String(format: L("lay.iconsize"), Int(store.preferences.iconSizeScale * 100)))
                    }
                    Text(L("lay.grid.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section(L("lay.spacing")) {
                    Slider(value: prefBinding(store, \.iconHorizontalSpacing), in: 4...40, step: 1) {
                        Text(String(format: L("lay.spacing.h"), Int(store.preferences.iconHorizontalSpacing)))
                    }
                    Slider(value: prefBinding(store, \.iconVerticalSpacing), in: 0...32, step: 1) {
                        Text(String(format: L("lay.spacing.v"), Int(store.preferences.iconVerticalSpacing)))
                    }
                    Text(L("lay.spacing.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section(L("lay.browse")) {
                    Picker(L("lay.browsemode"), selection: prefBinding(store, \.browseMode)) {
                        ForEach(BrowseMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .id(localization.language)
                    Picker(L("lay.sortby"), selection: prefBinding(store, \.sortMode)) {
                        ForEach(SortMode.allCases) { Text($0.title).tag($0) }
                    }
                    .id(localization.language)
                    Toggle(L("lay.reverse"), isOn: prefBinding(store, \.pageScrollReversed))
                    Text(L("lay.reverse.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text(L("lay.sort.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 12)
        }
    }
}

private struct ShortcutSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var localization = LocalizationManager.shared
    /// 从系统设置返回时重新检测 F4 绑定。
    @State private var hotKeyRevision = 0

    private var systemF4Conflict: Bool {
        _ = hotKeyRevision
        return HotKeyManager.systemF4Occupied()
    }

    var body: some View {
        ScrollView {
            Form {
                Section(L("key.global")) {
                    Toggle(L("key.f4"), isOn: prefBinding(store, \.hotKeyEnabled))
                    if store.preferences.hotKeyEnabled && systemF4Conflict {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(L("key.f4.warn"), systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Button(L("key.f4.openSettings")) {
                                NSWorkspace.shared.open(
                                    URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!
                                )
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .font(.system(size: 11.5))
                    }
                    Text(L("key.global.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section(L("key.corner")) {
                    Toggle(L("key.corner.on"), isOn: prefBinding(store, \.hotCornerEnabled))
                    Picker(L("key.corner.pos"), selection: prefBinding(store, \.hotCorner)) {
                        ForEach(HotCorner.allCases) { Text($0.title).tag($0) }
                    }
                    .disabled(!store.preferences.hotCornerEnabled)
                    .id(localization.language)
                    Text(L("key.corner.desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section(L("key.status")) {
                    LabeledContent(L("key.status.reg")) {
                        Text(store.hotKeyStatus)
                            .foregroundStyle(store.hotKeyStatus.hasPrefix(L("sta.conflict")) ? .orange : .secondary)
                    }
                    if let hint = store.permissionHint {
                        LabeledContent(L("key.status.hint")) {
                            Text(hint).foregroundStyle(.orange)
                        }
                    }
                    LabeledContent(L("key.status.entry")) {
                        Text(L("key.status.entry.desc"))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 12)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hotKeyRevision += 1
        }
    }
}
