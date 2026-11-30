import SwiftUI

/// 文件夹展开面板：标题在面板上方，图标按 7 列自适应排列，最后一行左对齐。
struct FolderExpandedView: View {
    @EnvironmentObject private var store: AppStore
    let entry: GridEntry
    @State private var editing = false
    @State private var draft = ""
    @State private var contentVisible = false
    @State private var shown = false
    @FocusState private var titleFocused: Bool

    private let columnCount = 7
    private let gridSpacing: CGFloat = 18

    /// 面板内的应用图标与主网格图标保持同样大小。
    private var iconSide: CGFloat { store.iconSide }
    private var cellWidth: CGFloat { iconSide + 14 }
    private var cellHeight: CGFloat { iconSide + 34 }
    private let panelPadding: CGFloat = 28
    private let titleHeight: CGFloat = 34
    private let titleGap: CGFloat = 14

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

    private var rowCount: Int {
        max(1, Int(ceil(Double(max(apps.count, 1)) / Double(columnCount))))
    }

    private var gridHeight: CGFloat {
        CGFloat(rowCount) * cellHeight + CGFloat(max(0, rowCount - 1)) * gridSpacing
    }

    private var panelWidth: CGFloat {
        gridContentWidth + panelPadding * 2
    }

    private func panelHeight(maxHeight: CGFloat) -> CGFloat {
        let maxPanelHeight = max(120, maxHeight - titleHeight - titleGap)
        return min(maxPanelHeight, gridHeight + panelPadding * 2)
    }

    /// 面板从文件夹图标位置飞向屏幕中央所需的位移。
    private func panelOffset(maxHeight: CGFloat, viewport: CGSize) -> CGSize {
        let height = panelHeight(maxHeight: maxHeight)
        guard let frame = store.iconFrames[entry.id], panelWidth > 0, height > 0 else {
            return .zero
        }
        // 面板背景中心（标题在上方，因此比整体中心略高）。
        let panelCenter = CGPoint(
            x: viewport.width / 2,
            y: viewport.height / 2 - (titleHeight + titleGap) / 2
        )
        let originCenter = CGPoint(x: frame.midX, y: frame.midY)
        return CGSize(
            width: originCenter.x - panelCenter.x,
            height: originCenter.y - panelCenter.y
        )
    }

    var body: some View {
        GeometryReader { geo in
            let maxHeight = geo.size.height * 0.8
            let offset = panelOffset(maxHeight: maxHeight, viewport: geo.size)

            ZStack {
                // 经典启动台会把背后的网格收起来，只留一层暗化壁纸。
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if editing { store.renameFolder(entryID: entry.id, name: draft) }
                        store.requestCloseFolder()
                    }
                    .opacity(shown ? 1 : 0)
                    .transition(.opacity)

                folderPanel(maxHeight: maxHeight)
                    .offset(shown ? .zero : offset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if store.pendingFolderRenameID == entry.id { beginEditing() }
            // 面板放大到位后再淡入图标内容，避免动画期间出现拉伸变形。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                contentVisible = true
            }
            withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
                shown = true
            }
        }
        .onChange(of: store.pendingFolderRenameID) { _, newValue in
            if newValue == entry.id { beginEditing() }
        }
        .onChange(of: store.isFolderCollapsing) { _, collapsing in
            // 收起时内容先淡出，面板再缩回文件夹原来的位置。
            if collapsing {
                contentVisible = false
                withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
                    shown = false
                }
            }
        }
        .onChange(of: store.expandedFolderID) { _, newValue in
            // 展开被关闭时立即开始缩回动画。
            if newValue == nil, shown {
                contentVisible = false
                withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
                    shown = false
                }
            }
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

    private func folderPanel(maxHeight: CGFloat) -> some View {
        let viewportHeight = max(1, panelHeight(maxHeight: maxHeight) - panelPadding * 2)

        return VStack(spacing: titleGap) {
            title
                .frame(height: titleHeight)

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
                .opacity(contentVisible ? 1 : 0)
            }
            .frame(height: viewportHeight)
            .padding(.horizontal, panelPadding)
            .padding(.vertical, panelPadding)
            // 半透明玻璃面板，能透出背后的壁纸色，接近经典启动台观感。
            .background(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .fill(Color.white.opacity(0.14))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .stroke(Color.white.opacity(0.24), lineWidth: 1)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            // 静态背景替代实时材质模糊，动画时只做合成，避免逐帧重算。
            .compositingGroup()
            .shadow(color: .black.opacity(0.45), radius: 40, x: 0, y: 18)
        }
        .frame(width: panelWidth)
        // 标题与面板一起缩放，收起时整体缩回文件夹位置，不会各走各的。
        .scaleEffect(shown ? 1 : panelScale(maxHeight: maxHeight), anchor: .center)
        .opacity(shown ? 1 : 0)
    }

    private func panelScale(maxHeight: CGFloat) -> CGFloat {
        // 保持面板自身宽高比缩小；不强行缩成文件夹的方形，否则会变成一条扁片。
        0.3
    }

    private func folderApp(_ app: AppItem) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Image(nsImage: store.icons.image(for: app.path))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: iconSide, height: iconSide)
                    .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 3)

                // 删除角标：与主网格同一套定位规则。
                if store.isDeleteMode && AppActions.isDeletable(app, preferences: store.preferences) {
                    DeleteBadge(app: app, size: DeleteBadgeMetrics.size(for: iconSide))
                        .offset(
                            x: -DeleteBadgeMetrics.outset(for: iconSide),
                            y: -DeleteBadgeMetrics.outset(for: iconSide)
                        )
                }
            }
            .frame(width: iconSide, height: iconSide)
            // 点击区域只覆盖图标本身，名称文字不再响应点击。
            .contentShape(Rectangle())
            .onTapGesture {
                guard !store.isDeleteMode else { return }
                store.launch(app)
            }
            Text(app.displayName)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: cellWidth - 10, height: 34, alignment: .top)
                // 与主网格一致：按图标边长比例抵消图标自带的透明留白。
                .offset(y: -iconSide * 0.05)
        }
        .frame(width: cellWidth, height: cellHeight)
        .deleteModeWobble(store.isDeleteMode)
        .contextMenu {
            Button(L("act.open")) { store.launch(app) }
            Button(L("lp.removefolder")) {
                store.removeFromFolder(appID: app.id, folderEntryID: entry.id)
            }
            Button(L("act.finder")) { store.revealInFinder(app) }
        }
    }

    @ViewBuilder
    private var title: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            if editing {
                TextField(L("lp.foldername"), text: $draft)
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
                    Text(folder?.name ?? L("lp.folder"))
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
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
