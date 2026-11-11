import SwiftUI

struct FolderCell: View {
    @EnvironmentObject private var store: AppStore
    let entry: GridEntry
    let side: CGFloat
    let showName: Bool
    @State private var hovered = false

    var body: some View {
        VStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
                            .stroke(.white.opacity(0.26), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.34), radius: 12, x: 0, y: 6)
                    // 展开时连同方块一起淡出，原位置不残留空框。
                    .opacity(store.expandedFolder?.id == entry.id ? 0 : 1)
                // 上报图标位置：拖拽命中与展开动画都用这个精确矩形。
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: IconFramePreferenceKey.self,
                            value: [entry.id: proxy.frame(in: .global)]
                        )
                    }
                )

                miniGrid
                    .padding(side * 0.07)
                    // 展开时小图标与名称淡出，只留背景形状参与放大过渡。
                    .opacity(store.expandedFolder?.id == entry.id ? 0 : 1)
            }
            .frame(width: side, height: side)
            // 点击区域只覆盖文件夹图标本身，名称文字不再响应点击。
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
                    RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
                        .stroke(Color.accentColor, lineWidth: 3)
                        .frame(width: side + 8, height: side + 8)
                }
            }

            if showName {
                Text(entry.folder?.name ?? "文件夹")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.7), radius: 3, x: 0, y: 1)
                    .frame(width: side + 8, height: 32, alignment: .top)
                    .opacity(store.expandedFolder?.id == entry.id ? 0 : 1)
            }
        }
        .scaleEffect(hovered ? 1.06 : 1)
        .opacity(folderOpacity)
        .animation(.easeOut(duration: 0.2), value: store.expandedFolderID)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: hovered)
        .deleteModeWobble(store.isDeleteMode)
        .contextMenu { FolderContextMenu(entry: entry) }
    }

    /// 展开文件夹时其它文件夹淡出，被打开的那个保留，用作放大过渡的来源。
    private var folderOpacity: Double {
        if store.draggingEntryIDs.contains(entry.id) { return 0.35 }
        if let expanded = store.expandedFolder, expanded.id != entry.id { return 0 }
        return 1
    }

    private var miniGrid: some View {
        let apps = entry.folder.flatMap { store.apps(in: $0) } ?? []
        let mini: CGFloat = side * 0.27
        let gap: CGFloat = side * 0.05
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
        .frame(width: side * 0.86, height: side * 0.86)
    }
}
