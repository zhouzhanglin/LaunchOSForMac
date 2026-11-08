import AppKit
import Foundation
import SwiftUI

enum ManagementFilter: String, CaseIterable, Identifiable {
    case all
    case visible
    case hidden

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "全部应用"
        case .visible: "显示中"
        case .hidden: "已隐藏"
        }
    }
}

struct AppManagementView: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var filter: ManagementFilter = .all
    @State private var selection: Set<String> = []
    @State private var sortOrder: [SortDescriptor<AppItem>] = [SortDescriptor(\AppItem.displayName)]
    @State private var renameTarget: AppItem?
    @State private var renameText = ""
    @State private var trashTarget: AppItem?
    @State private var errorMessage: String?

    private var rows: [AppItem] {
        let hidden = Set(store.layout.hiddenAppIDs)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = store.apps.filter { app in
            let isHidden = hidden.contains(app.id)
            let matchesFilter: Bool
            switch filter {
            case .all: matchesFilter = true
            case .visible: matchesFilter = !isHidden
            case .hidden: matchesFilter = isHidden
            }
            let matchesQuery = needle.isEmpty
                || app.displayName.lowercased().contains(needle)
                || app.defaultName.lowercased().contains(needle)
                || (app.bundleIdentifier ?? "").lowercased().contains(needle)
            return matchesFilter && matchesQuery
        }
        return base.sorted(using: sortOrder)
    }

    private var selectedApps: [AppItem] {
        store.apps.filter { selection.contains($0.id) }
    }

    private var allSelectedHidden: Bool {
        guard !selectedApps.isEmpty else { return false }
        let hidden = Set(store.layout.hiddenAppIDs)
        return selectedApps.allSatisfy { hidden.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            table
            actionBar
            hint
        }
        .padding(20)
        .alert("重命名应用", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        ), presenting: renameTarget) { app in
            TextField("显示名称", text: $renameText)
            Button("保存") {
                store.setAlias(renameText, for: app.id)
                renameTarget = nil
            }
            Button("恢复默认") {
                store.setAlias(nil, for: app.id)
                renameTarget = nil
            }
            Button("取消", role: .cancel) { renameTarget = nil }
        } message: { _ in
            Text("仅修改启动台中的显示名称与搜索别名，不会改动应用本体。")
        }
        .alert("移到废纸篓", isPresented: Binding(
            get: { trashTarget != nil },
            set: { if !$0 { trashTarget = nil } }
        ), presenting: trashTarget) { app in
            Button("取消", role: .cancel) { trashTarget = nil }
            Button("移到废纸篓", role: .destructive) {
                performTrash(app)
                trashTarget = nil
            }
        } message: { app in
            Text("「\(app.displayName)」将被移到废纸篓，可随时恢复；不会清理偏好设置或缓存。")
        }
        .alert("操作未完成", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索名称或 Bundle ID", text: $query)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 280)

            Picker("筛选", selection: $filter) {
                ForEach(ManagementFilter.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 230)

            Spacer()
            Button {
                Task { await store.refresh(calculateSizes: true) }
            } label: {
                Label("重新扫描", systemImage: "arrow.clockwise")
            }
        }
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("应用", sortUsing: SortDescriptor(\AppItem.displayName)) { app in
                HStack(spacing: 9) {
                    Image(nsImage: store.icons.image(for: app.path))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.displayName)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                        Text(app.bundleIdentifier ?? app.path)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .width(min: 190, ideal: 250)

            TableColumn("来源", sortUsing: SortDescriptor(\AppItem.sourceRaw)) { app in
                Text(app.source.title)
                    .font(.system(size: 11.5))
            }
            .width(min: 76, ideal: 90)

            TableColumn("大小", sortUsing: SortDescriptor(\AppItem.fileSize)) { app in
                Text(app.formattedSize)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .width(min: 76, ideal: 88)

            TableColumn("添加日期", sortUsing: SortDescriptor(\AppItem.addedDate)) { app in
                Text(app.addedDate, format: .dateTime.year().month().day())
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .width(min: 96, ideal: 112)

            TableColumn("最后打开", sortUsing: SortDescriptor(\AppItem.lastOpenedTime)) { app in
                if let date = app.lastOpenedDate {
                    Text(date, format: .dateTime.month().day().hour().minute())
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .width(min: 112, ideal: 128)

            TableColumn("状态") { app in
                let hidden = Set(store.layout.hiddenAppIDs).contains(app.id)
                Text(hidden ? "已隐藏" : "显示中")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hidden ? .orange : .green)
            }
            .width(min: 62, ideal: 72)

            TableColumn("") { app in
                Menu {
                    Button("打开") { store.launch(app) }
                    Button("在 Finder 中显示") { store.revealInFinder(app) }
                    Divider()
                    Button("重命名…") {
                        renameTarget = app
                        renameText = app.displayName
                    }
                    if Set(store.layout.hiddenAppIDs).contains(app.id) {
                        Button("恢复显示") { store.unhide([app.id]) }
                    } else {
                        Button("隐藏应用") { store.hide([app.id]) }
                    }
                    if AppActions.canMoveToTrash(app, customDirectories: store.preferences.customDirectories) {
                        Divider()
                        Button("移到废纸篓…", role: .destructive) { trashTarget = app }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                }
                .frame(width: 26)
            }
            .width(38)
        }
        .frame(minHeight: 300)
        .overlay {
            if rows.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 30))
                        .foregroundStyle(.tertiary)
                    Text("没有符合条件的应用")
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Text("共 \(rows.count) 个应用 · 已选 \(selection.count) 个")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Button("在 Finder 显示") {
                if let app = selectedApps.first { store.revealInFinder(app) }
            }
            .disabled(selection.count != 1)

            Button("重命名…") {
                if let app = selectedApps.first {
                    renameTarget = app
                    renameText = app.displayName
                }
            }
            .disabled(selection.count != 1)

            Button(allSelectedHidden ? "恢复显示" : "隐藏所选") {
                if allSelectedHidden {
                    store.unhide(Array(selection))
                } else {
                    store.hide(Array(selection))
                }
                selection.removeAll()
            }
            .disabled(selection.isEmpty)

            Button("移到废纸篓…", role: .destructive) {
                trashTarget = selectedApps.first
            }
            .disabled(selection.count != 1 || !canTrashSelection)
        }
        .buttonStyle(.bordered)
    }

    private var canTrashSelection: Bool {
        guard selection.count == 1, let app = selectedApps.first else { return false }
        return AppActions.canMoveToTrash(app, customDirectories: store.preferences.customDirectories)
    }

    private var hint: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
            Text("隐藏的应用可在「已隐藏」筛选中恢复；系统内置应用受保护，不能卸载。点击列标题可排序。")
            Spacer()
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.tertiary)
    }

    private func performTrash(_ app: AppItem) {
        do {
            try store.moveToTrash(app)
            selection.remove(app.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
