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
        case .all: L("mgr.all")
        case .visible: L("enum.visible")
        case .hidden: L("enum.hidden")
        }
    }
}

struct AppManagementView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var localization = LocalizationManager.shared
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
        .alert(L("mgr.rename"), isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        ), presenting: renameTarget) { app in
            TextField(L("mgr.dispname"), text: $renameText)
            Button(L("act.save")) {
                store.setAlias(renameText, for: app.id)
                renameTarget = nil
            }
            Button(L("mgr.restore")) {
                store.setAlias(nil, for: app.id)
                renameTarget = nil
            }
            Button(L("act.cancel"), role: .cancel) { renameTarget = nil }
        } message: { _ in
            Text(L("mgr.rename.desc"))
        }
        .alert(L("mgr.trash"), isPresented: Binding(
            get: { trashTarget != nil },
            set: { if !$0 { trashTarget = nil } }
        ), presenting: trashTarget) { app in
            Button(L("act.cancel"), role: .cancel) { trashTarget = nil }
            Button(L("mgr.trash"), role: .destructive) {
                performTrash(app)
                trashTarget = nil
            }
        } message: { app in
            Text(String(format: L("mgr.trash.desc"), app.displayName))
        }
        .alert(L("mgr.fail"), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(L("act.ok"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(L("mgr.search"), text: $query)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 280)

            Picker(L("mgr.filter"), selection: $filter) {
                ForEach(ManagementFilter.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 230)
            .id(localization.language)

            Spacer()
            Button {
                Task { await store.refresh(calculateSizes: true) }
            } label: {
                Label(L("act.rescan"), systemImage: "arrow.clockwise")
            }
        }
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn(L("mgr.col.app"), sortUsing: SortDescriptor(\AppItem.displayName)) { app in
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

            TableColumn(L("mgr.col.src"), sortUsing: SortDescriptor(\AppItem.sourceRaw)) { app in
                Text(app.source.title)
                    .font(.system(size: 11.5))
            }
            .width(min: 76, ideal: 90)

            TableColumn(L("mgr.col.size"), sortUsing: SortDescriptor(\AppItem.fileSize)) { app in
                Text(app.formattedSize)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .width(min: 76, ideal: 88)

            TableColumn(L("mgr.col.date"), sortUsing: SortDescriptor(\AppItem.addedDate)) { app in
                Text(app.addedDate, format: .dateTime.year().month().day())
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .width(min: 96, ideal: 112)

            TableColumn(L("mgr.col.open"), sortUsing: SortDescriptor(\AppItem.lastOpenedTime)) { app in
                if let date = app.lastOpenedDate {
                    Text(date, format: .dateTime.month().day().hour().minute())
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .width(min: 112, ideal: 128)

            TableColumn(L("key.status")) { app in
                let hidden = Set(store.layout.hiddenAppIDs).contains(app.id)
                Text(hidden ? L("enum.hidden") : L("enum.visible"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hidden ? .orange : .green)
            }
            .width(min: 62, ideal: 72)

            TableColumn("") { app in
                Menu {
                    Button(L("act.open")) { store.launch(app) }
                    Button(L("act.finder")) { store.revealInFinder(app) }
                    Divider()
                    Button(L("mgr.rename.ell")) {
                        renameTarget = app
                        renameText = app.displayName
                    }
                    if Set(store.layout.hiddenAppIDs).contains(app.id) {
                        Button(L("mgr.unhide")) { store.unhide([app.id]) }
                    } else {
                        Button(L("mgr.hide")) { store.hide([app.id]) }
                    }
                    if AppActions.canMoveToTrash(app, customDirectories: store.preferences.customDirectories) {
                        Divider()
                        Button(L("mgr.trash.ell"), role: .destructive) { trashTarget = app }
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
                    Text(L("mgr.empty"))
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Text(String(format: L("mgr.count"), rows.count, selection.count))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Button(L("act.finder")) {
                if let app = selectedApps.first { store.revealInFinder(app) }
            }
            .disabled(selection.count != 1)

            Button(L("mgr.rename.ell")) {
                if let app = selectedApps.first {
                    renameTarget = app
                    renameText = app.displayName
                }
            }
            .disabled(selection.count != 1)

            Button(allSelectedHidden ? L("mgr.unhide") : L("mgr.hide.sel")) {
                if allSelectedHidden {
                    store.unhide(Array(selection))
                } else {
                    store.hide(Array(selection))
                }
                selection.removeAll()
            }
            .disabled(selection.isEmpty)

            Button(L("mgr.trash.ell"), role: .destructive) {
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
            Text(L("mgr.hint"))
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
