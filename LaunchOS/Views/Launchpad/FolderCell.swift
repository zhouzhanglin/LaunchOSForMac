import SwiftUI

struct FolderCell: View {
    @EnvironmentObject private var store: AppStore
    let entry: GridEntry
    let side: CGFloat
    let showName: Bool
    @State private var hovered = false

    /// 应用图标图片自带一圈透明留白，实心的文件夹方块按可见图形大小绘制，
    /// 才会和应用图标看起来一样大。
    private var folderSide: CGFloat { side * 0.84 }
    private var corner: CGFloat { folderSide * 0.24 }

    var body: some View {
        // 结构与应用图标单元格完全一致：同样 side×side 的占位、同样的间距与名称偏移，
        // 这样名称的垂直位置与 AppIconCell 严格对齐。
        VStack(spacing: 0) {
            folderIcon
                // 与 AppIconCell 完全相同的占位尺寸，保证内容高度一致、基线对齐。
                .frame(width: side + 12, height: side + 12)

            if showName {
                Text(entry.folder?.name ?? L("lp.folder"))
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.7), radius: 3, x: 0, y: 1)
                    .frame(width: side + 8, height: 34, alignment: .top)
                    .offset(y: -side * 0.05)
                    .opacity(store.expandedFolder?.id == entry.id ? 0 : 1)
            }
        }
        // 与 AppIconCell 一致的外边距：少了它内容会更矮，居中后名称整体上移。
        .padding(.vertical, 4)
        .scaleEffect(hovered ? 1.06 : 1)
        .opacity(folderOpacity)
        .animation(.easeOut(duration: 0.2), value: store.expandedFolderID)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: hovered)
        .deleteModeWobble(store.isDeleteMode)
        .contextMenu { FolderContextMenu(entry: entry) }
    }

    /// 文件夹方块：命中区域、展开动画的起始矩形都以它为准。
    private var folderIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .stroke(.white.opacity(0.26), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.34), radius: 12, x: 0, y: 6)
                // 展开时连同方块一起淡出，原位置不残留空框。
                .opacity(store.expandedFolder?.id == entry.id ? 0 : 1)

            miniGrid
                .padding(side * 0.08)
                .opacity(store.expandedFolder?.id == entry.id ? 0 : 1)
        }
        .frame(width: folderSide, height: folderSide)
        // 上报精确矩形：拖拽命中与展开动画都用它。
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: IconFramePreferenceKey.self,
                    value: [entry.id: proxy.frame(in: .global)]
                )
            }
        )
        // 点击区域只覆盖方块本身。
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture {
            guard !store.isDeleteMode else { return }
            if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                store.select(entry.id, additive: true)
            } else {
                store.open(entry: entry)
            }
        }
        .overlay {
            if store.isDraggingItem, store.dropTargetID == entry.id, store.dropIntent == .merge {
                RoundedRectangle(cornerRadius: corner + 4, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .frame(width: folderSide + 8, height: folderSide + 8)
            }
        }
    }

    /// 展开文件夹时其它文件夹淡出，被打开的那个保留，用作放大过渡的来源。
    private var folderOpacity: Double {
        if store.draggingEntryIDs.contains(entry.id) { return 0.35 }
        if let expanded = store.expandedFolder, expanded.id != entry.id { return 0 }
        return 1
    }

    private var miniGrid: some View {
        let apps = entry.folder.flatMap { store.apps(in: $0) } ?? []
        let mini: CGFloat = side * 0.20
        let gap: CGFloat = side * 0.04
        return LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(mini), spacing: gap), count: 3),
            spacing: gap
        ) {
            ForEach(apps.prefix(9)) { app in
                Image(nsImage: store.icons.image(for: app.path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: mini, height: mini)
                    .cornerRadius(mini * 0.22)
            }
        }
        // 3×0.20 + 2×0.04 = 0.68，加 0.16 内边距正好填满 0.84 的方块。
        .frame(width: side * 0.68, height: side * 0.68)
    }
}
