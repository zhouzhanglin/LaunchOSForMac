import SwiftUI

struct LaunchpadRootView: View {
    @EnvironmentObject private var store: AppStore
    @FocusState private var searchFocused: Bool
    @State private var renameText = ""

    private var renameBinding: Binding<Bool> {
        Binding(
            get: { store.pendingRenameAppID != nil },
            set: { if !$0 { store.pendingRenameAppID = nil } }
        )
    }

    private var trashBinding: Binding<Bool> {
        Binding(
            get: { store.pendingTrashAppID != nil },
            set: { if !$0 { store.pendingTrashAppID = nil } }
        )
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                WallpaperBackdrop(blurStrength: store.preferences.blurStrength)

                VStack(spacing: 0) {
                    SearchBarView(focused: $searchFocused)
                        .padding(.top, 40)

                    Spacer(minLength: 4)

                    mainContent(
                        size: CGSize(width: geo.size.width, height: max(220, geo.size.height - 210))
                    )
                    .frame(width: geo.size.width, height: max(220, geo.size.height - 210))
                    .overlay(
                        MarqueeSelectionView(
                            entries: marqueeEntries,
                            size: CGSize(width: geo.size.width, height: max(220, geo.size.height - 210))
                        )
                    )
                    .animation(.easeInOut(duration: 0.22), value: store.expandedFolderID)
                    // 透明度为 0 的网格仍会参与命中测试，展开/收起动画期间必须彻底禁用交互，
                    // 否则点击会穿透到后面的应用图标。
                    .allowsHitTesting(store.expandedFolder == nil && !store.isFolderCollapsing)

                    Spacer(minLength: 4)

                    footer
                        .padding(.bottom, 24)
                }
                .frame(width: geo.size.width, height: geo.size.height)

                // 收起动画期间仍要渲染面板，让它能缩回文件夹位置。
                if let entry = expandedEntry {
                    FolderExpandedView(entry: entry)
                        .animation(.easeOut(duration: 0.22), value: store.expandedFolderID)
                }

                if store.isDraggingItem {
                    DragPreviewView(drag: store.dragPreview)
                        .zIndex(20)
                }

                toast
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if store.expandedFolderID != nil {
                    store.requestCloseFolder()
                } else if store.isDeleteMode {
                    store.isDeleteMode = false
                } else {
                    store.onHideOverlay?()
                }
            }
        }
        .ignoresSafeArea()
        .opacity(store.overlayPresented ? 1 : 0)
        // 打开：从大尺寸缩小到屏幕大小并渐显；关闭：从屏幕大小放大并渐隐消失。
        .scaleEffect(store.overlayPresented ? 1 : 1.08)
        .animation(.spring(response: 0.30, dampingFraction: 0.88), value: store.overlayPresented)
        .onAppear { searchFocused = true }
        .onPreferenceChange(IconFramePreferenceKey.self) { frames in
            // 翻页/图标拖拽期间，图标矩形每帧都在变，写回 @Published 会二次唤醒整棵视图树。
            // 拖拽命中用的是按下瞬间缓存的矩形，因此这段时间冻结采集；松手后下一帧恢复。
            guard !store.isPageDragging, !store.isDraggingItem else { return }
            store.iconFrames = frames
        }
        .onReceive(NotificationCenter.default.publisher(for: .launchOSOverlayShown)) { _ in
            DispatchQueue.main.async { searchFocused = true }
            if !store.preferences.rememberPage { store.setCurrentPage(0) }
        }
        .onChange(of: store.pendingRenameAppID) { _, newValue in
            guard let id = newValue, let app = store.appByID[id] else { return }
            renameText = app.displayName
        }
        .alert(L("mgr.rename"), isPresented: renameBinding, presenting: store.pendingRenameAppID) { appID in
            TextField(L("mgr.dispname"), text: $renameText)
            Button(L("act.save")) {
                store.setAlias(renameText, for: appID)
                store.pendingRenameAppID = nil
            }
            Button(L("mgr.restore")) {
                store.setAlias(nil, for: appID)
                store.pendingRenameAppID = nil
            }
            Button(L("act.cancel"), role: .cancel) { store.pendingRenameAppID = nil }
        } message: { _ in
            Text(L("mgr.rename.desc"))
        }
        .alert(L("mgr.trash"), isPresented: trashBinding, presenting: store.pendingTrashAppID) { appID in
            Button(L("act.cancel"), role: .cancel) { store.pendingTrashAppID = nil }
            Button(L("mgr.trash"), role: .destructive) {
                guard let app = store.appByID[appID] else { return }
                do {
                    try store.moveToTrash(app)
                } catch {
                    store.showStatus(error.localizedDescription)
                }
                store.pendingTrashAppID = nil
            }
        } message: { _ in
            Text(L("lp.trash.msg"))
        }
    }

    @ViewBuilder
    private func mainContent(size: CGSize) -> some View {
        if store.isSearching {
            if store.searchResults.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(.white.opacity(0.55))
                    Text(String(format: L("lp.noresult"), store.query))
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                    Text(L("lp.search.desc"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AppGridPageView(
                    entries: store.searchResults.map { .app($0.id) },
                    pageIndex: 0,
                    size: size
                )
            }
        } else if store.preferences.browseMode == .paged {
            PagedGridView(
                pageScroll: store.pageScroll,
                pages: store.visiblePages,
                size: size
            )
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                AppGridPageView(
                    entries: store.visiblePages.flatMap { $0 },
                    pageIndex: 0,
                    size: CGSize(width: size.width, height: size.height)
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var marqueeEntries: [GridEntry] {
        guard !store.isSearching else { return [] }
        if store.preferences.browseMode == .scroll {
            return store.visiblePages.flatMap { $0 }
        }
        return store.currentEntries
    }

    private var expandedEntry: GridEntry? {
        store.expandedFolder ?? store.collapsingFolder
    }

    private var footer: some View {
        ZStack {
            if !store.isSearching, store.preferences.browseMode == .paged, store.pageCount > 1 {
                PageIndicator()
            }
        }
        .frame(height: 28)
    }

    @ViewBuilder
    private var toast: some View {
        if let message = store.statusMessage {
            VStack {
                Spacer()
                Text(message)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                    .padding(.bottom, 92)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) {
                    if store.statusMessage == message { store.statusMessage = nil }
                }
            }
        }
    }
}

struct PagedGridView: View {
    @EnvironmentObject private var store: AppStore
    /// 翻页位移独立观察：高频 offset 变化只重绘本容器，不唤醒每个图标 cell。
    @ObservedObject var pageScroll: PageScrollState
    let pages: [[GridEntry]]
    let size: CGSize

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(pages.enumerated()), id: \.offset) { index, entries in
                Group {
                    // 只渲染当前页与左右相邻页，减少翻页时的视图与合成压力。
                    if abs(index - store.currentPage) <= 1 {
                        AppGridPageView(
                            entries: entries,
                            pageIndex: index,
                            size: size
                        )
                            .compositingGroup()
                    } else {
                        Color.clear
                    }
                }
                .frame(width: size.width, height: size.height)
            }
        }
        .offset(x: -CGFloat(store.currentPage) * size.width + pageScroll.offset)
        // 弹簧曲线让翻页有惯性感；阻尼接近临界，缓慢收住，不会显得突兀。
        .animation(.spring(response: 0.62, dampingFraction: 0.95), value: store.currentPage)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .clipped()
    }
}

struct PageIndicator: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<max(1, store.pageCount), id: \.self) { index in
                Circle()
                    .fill(index == store.currentPage ? Color.white : Color.white.opacity(0.34))
                    .frame(width: index == store.currentPage ? 8 : 6, height: index == store.currentPage ? 8 : 6)
                    .animation(.easeInOut(duration: 0.45), value: store.currentPage)
                    .onTapGesture { store.setCurrentPage(index) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
    }
}

/// 跟随鼠标的「虚拟图标」，类似经典 Launchpad 拖动时的浮起效果。
private struct DragPreviewView: View {
    @ObservedObject var drag: DragPreviewState

    var body: some View {
        VStack(spacing: 6) {
            if let image = drag.image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: drag.size, height: drag.size)
                    .shadow(color: .black.opacity(0.45), radius: 16, x: 0, y: 10)
            }
            if !drag.title.isEmpty {
                Text(drag.title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 3, x: 0, y: 1)
            }
        }
        .position(drag.location)
        .allowsHitTesting(false)
    }
}
