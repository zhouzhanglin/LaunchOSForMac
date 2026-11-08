import SwiftUI

struct FolderExpandedView: View {
    @EnvironmentObject private var store: AppStore
    let entry: GridEntry
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var titleFocused: Bool

    private let columnCount = 4
    private let cellWidth: CGFloat = 118
    private let cellHeight: CGFloat = 118
    private let gridSpacing: CGFloat = 18

    private var folder: FolderItem? { entry.folder }
    private var apps: [AppItem] { folder.flatMap { store.apps(in: $0) } ?? [] }

    private var gridContentWidth: CGFloat {
        CGFloat(columnCount) * cellWidth + CGFloat(columnCount - 1) * gridSpacing
    }

    private var gridRows: [[AppItem]] {
        guard !apps.isEmpty else { return [] }
        return stride(from: 0, to: apps.count, by: columnCount).map { start in
            Array(apps[start..<min(start + columnCount, apps.count)])
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 经典启动台会把背后的网格收起来，只留一层暗化壁纸。
                Color.black.opacity(0.52)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if editing { store.renameFolder(entryID: entry.id, name: draft) }
                        store.expandedFolderID = nil
                    }
                    .transition(.opacity)

                panel(maxHeight: geo.size.height * 0.78)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if store.pendingFolderRenameID == entry.id { beginEditing() }
        }
        .onChange(of: store.pendingFolderRenameID) { _, newValue in
            if newValue == entry.id { beginEditing() }
        }
        .onDisappear {
            // 面板被关闭时兜底保存，保证「改完返回」也生效；
            // 异步执行，避免在视图更新事务中发布状态变更。
            guard editing else { return }
            let name = draft
            let id = entry.id
            DispatchQueue.main.async {
                store.renameFolder(entryID: id, name: name)
            }
        }
    }

    private func panel(maxHeight: CGFloat) -> some View {
        let rows = max(1, Int(ceil(Double(max(apps.count, 1)) / Double(columnCount))))
        let gridHeight = CGFloat(rows) * cellHeight + CGFloat(max(0, rows - 1)) * gridSpacing
        // 标题 34 + 一段间距 14 + 上下内边距 56
        let chromeHeight: CGFloat = 104
        let panelHeight = min(maxHeight, chromeHeight + gridHeight)
        let viewportHeight = max(1, panelHeight - chromeHeight)
        let panelWidth = CGFloat(columnCount) * cellWidth + CGFloat(columnCount - 1) * gridSpacing + 64

        return VStack(spacing: 14) {
            title
                .frame(height: 34)

            if apps.isEmpty {
                Text("文件夹为空")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, minHeight: viewportHeight)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: gridSpacing) {
                        ForEach(Array(gridRows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: gridSpacing) {
                                ForEach(row) { app in
                                    folderApp(app)
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(width: gridContentWidth, alignment: .leading)
                        }
                    }
                    .frame(width: gridContentWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
                .frame(height: viewportHeight)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .frame(width: panelWidth, height: panelHeight)
        .background(
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(Color(red: 0.10, green: 0.09, blue: 0.17).opacity(0.97))
                .overlay(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.08), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
                // 只让面板背景消费空白点击，标题按钮与图标仍可正常点击。
                .contentShape(Rectangle())
                .onTapGesture {}
        )
        .overlay(
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.5), .white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        // 静态背景替代实时材质模糊，动画时只做合成，避免逐帧重算。
        .compositingGroup()
        .shadow(color: .black.opacity(0.55), radius: 60, x: 0, y: 30)
    }

    private func folderApp(_ app: AppItem) -> some View {
        VStack(spacing: 8) {
            Image(nsImage: store.icons.image(for: app.path))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 72, height: 72)
                .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 3)
                .overlay(alignment: .topTrailing) {
                    if store.isDeleteMode && AppActions.isDeletable(app, preferences: store.preferences) {
                        DeleteBadge(app: app, size: DeleteBadgeMetrics.size(for: 72))
                            .offset(
                                x: DeleteBadgeMetrics.outset(for: 72),
                                y: -DeleteBadgeMetrics.outset(for: 72)
                            )
                    }
                }
            Text(app.displayName)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: cellWidth - 10, height: 30, alignment: .top)
        }
        .frame(width: cellWidth, height: cellHeight)
        .deleteModeWobble(store.isDeleteMode)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !store.isDeleteMode else { return }
            store.launch(app)
        }
        .contextMenu {
            Button("打开") { store.launch(app) }
            Button("移出文件夹") {
                store.removeFromFolder(appID: app.id, folderEntryID: entry.id)
            }
            Button("在 Finder 中显示") { store.revealInFinder(app) }
        }
    }

    @ViewBuilder
    private var title: some View {
        if editing {
            TextField("文件夹名称", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(width: 300)
                .focused($titleFocused)
                .onSubmit { commit() }
                .onExitCommand { commit() }
                .onChange(of: titleFocused) { _, focused in
                    if !focused, editing { commit() }
                }
        } else {
            Button {
                beginEditing()
            } label: {
                Text(folder?.name ?? "文件夹")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
    }

    private func beginEditing() {
        draft = folder?.name ?? ""
        editing = true
        store.pendingFolderRenameID = nil
        DispatchQueue.main.async { titleFocused = true }
    }

    private func commit() {
        store.renameFolder(entryID: entry.id, name: draft)
        editing = false
        titleFocused = false
    }
}
