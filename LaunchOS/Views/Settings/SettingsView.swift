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
        case .general: "通用"
        case .appearance: "外观"
        case .layout: "布局"
        case .shortcuts: "快捷键"
        case .management: "应用管理"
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
                Text("LaunchOS 设置")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                Text("把熟悉的启动台带回 Mac")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                store.onShowOverlay?()
            } label: {
                Label("打开启动台", systemImage: "arrow.up.right.square")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            Circle().fill(Color.green).frame(width: 7, height: 7)
            Text("已发现 \(store.apps.count) 个应用")
            if let date = store.lastRefresh {
                Text("最后刷新 \(date, format: .dateTime.hour().minute().second())")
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

    var body: some View {
        ScrollView {
            Form {
                Section("启动与关闭") {
                    LabeledContent("菜单栏图标") {
                        Text("常驻菜单栏，随时唤起启动台").foregroundStyle(.secondary)
                    }
                    Toggle("记住上次浏览的页面", isOn: prefBinding(store, \.rememberPage))
                    Picker("显示位置", selection: prefBinding(store, \.screenStrategy)) {
                        ForEach(ScreenStrategy.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section("应用来源") {
                    Text("默认扫描 /Applications、~/Applications 与 /System/Applications；安装或删除应用后自动刷新。")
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
                        Button("添加目录…") { addDirectory() }
                        Button("重新扫描") { Task { await store.refresh(calculateSizes: true) } }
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
        panel.prompt = "添加"
        panel.message = "选择包含 .app 的目录"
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

    var body: some View {
        ScrollView {
            Form {
                Section("主题") {
                    Picker("外观", selection: prefBinding(store, \.appearance)) {
                        ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("启动台背景会跟随主题调整明暗，图标始终使用系统原始图标。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section("背景") {
                    Slider(value: prefBinding(store, \.blurStrength), in: 0...1) {
                        Text("壁纸模糊强度")
                    } minimumValueLabel: {
                        Text("清晰").font(.system(size: 10)).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("柔和").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Text("使用系统壁纸作为背景，叠加半透明玻璃材质与渐变遮罩。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section("名称") {
                    Toggle("显示应用名称", isOn: prefBinding(store, \.showAppNames))
                    Toggle("显示文件夹名称", isOn: prefBinding(store, \.showFolderNames))
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 12)
        }
    }
}

private struct LayoutSettingsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView {
            Form {
                Section("网格") {
                    Stepper(value: prefBinding(store, \.columns), in: 4...14) {
                        Text("每页列数：\(store.preferences.columns)")
                    }
                    Stepper(value: prefBinding(store, \.rows), in: 2...10) {
                        Text("每页行数：\(store.preferences.rows)")
                    }
                    LabeledContent("每页容量") {
                        Text("\(store.preferences.pageSize) 项").foregroundStyle(.secondary)
                    }
                    Slider(value: prefBinding(store, \.iconSizeScale), in: 0.5...1.0, step: 0.05) {
                        Text("图标大小：\(Int(store.preferences.iconSizeScale * 100))%")
                    }
                    Text("改变行列后布局会重新分页，拖放排序的结果仍会保留。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section("图标间隔") {
                    Slider(value: prefBinding(store, \.iconHorizontalSpacing), in: 4...40, step: 1) {
                        Text("横向间距：\(Int(store.preferences.iconHorizontalSpacing)) pt")
                    }
                    Slider(value: prefBinding(store, \.iconVerticalSpacing), in: 0...32, step: 1) {
                        Text("纵向间距：\(Int(store.preferences.iconVerticalSpacing)) pt")
                    }
                    Text("调整每页图标之间的横竖留白，图标尺寸会按可用空间自动适配。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section("浏览与排序") {
                    Picker("浏览模式", selection: prefBinding(store, \.browseMode)) {
                        ForEach(BrowseMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("排序方式", selection: prefBinding(store, \.sortMode)) {
                        ForEach(SortMode.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("反转滚动翻页方向", isOn: prefBinding(store, \.pageScrollReversed))
                    Text("默认向下滚 / 向左滑为下一页，与经典启动台一致；若与你的设备习惯相反可打开上面的开关。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("手动排序下可拖拽整理、叠放创建文件夹；其他排序方式会按规则实时重排。")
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

    var body: some View {
        ScrollView {
            Form {
                Section("全局快捷键") {
                    Toggle("启用自定义快捷键", isOn: prefBinding(store, \.hotKeyEnabled))
                    HotKeyRecorderView()
                    Toggle("同时接管 F4 键", isOn: prefBinding(store, \.f4Enabled))
                    Text("通过系统 Carbon 热键注册，无需辅助功能权限。若与系统或其他应用冲突，请更换组合键。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section("触发角") {
                    Toggle("启用触发角", isOn: prefBinding(store, \.hotCornerEnabled))
                    Picker("触发位置", selection: prefBinding(store, \.hotCorner)) {
                        ForEach(HotCorner.allCases) { Text($0.title).tag($0) }
                    }
                    .disabled(!store.preferences.hotCornerEnabled)
                    Text("鼠标移到所选屏幕角落即可切换启动台；基于鼠标位置检测，不需要额外权限。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Section("状态") {
                    LabeledContent("热键注册") {
                        Text(store.hotKeyStatus)
                            .foregroundStyle(store.hotKeyStatus.hasPrefix("冲突") ? .orange : .secondary)
                    }
                    if let hint = store.permissionHint {
                        LabeledContent("提示") {
                            Text(hint).foregroundStyle(.orange)
                        }
                    }
                    LabeledContent("其他入口") {
                        Text("菜单栏图标、Dock 右键菜单、点击 Dock 图标")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 12)
        }
    }
}
