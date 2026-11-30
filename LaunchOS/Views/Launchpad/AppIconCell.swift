import AppKit
import SwiftUI

/// 各图标在窗口中的精确矩形，供拖拽命中判定使用（只认图标本身，不含名称文字）。
struct IconFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct AppIconCell: View {
    @EnvironmentObject private var store: AppStore
    let app: AppItem
    let entryID: String
    let side: CGFloat
    let showName: Bool
    let isSelected: Bool
    let isHighlighted: Bool
    @State private var hovered = false

    private var canDelete: Bool {
        AppActions.isDeletable(app, preferences: store.preferences)
    }

    private var activeDropIntent: DropIntent {
        guard store.isDraggingItem, store.dropTargetID == entryID else { return .none }
        return store.dropIntent
    }

    private var folderPreview: some View {
        let corner = side * 0.26
        return ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color.accentColor.opacity(0.30))
                .background(
                    .ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: corner, style: .continuous)
                )
            VStack(spacing: 5) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: side * 0.28, weight: .medium))
                Text(L("lp.newfolder"))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(.white)
        }
        .frame(width: side * 0.92, height: side * 0.92)
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Color.accentColor, lineWidth: 3)
        )
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Image(nsImage: store.icons.image(for: app.path))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: side, height: side)
                    .shadow(color: .black.opacity(0.36), radius: 8, x: 0, y: 5)

                if isSelected || isHighlighted {
                    RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
                        .stroke(
                            isSelected ? Color.accentColor : Color.white.opacity(0.92),
                            lineWidth: isSelected ? 3 : 2
                        )
                        .frame(width: side + 10, height: side + 10)
                        .shadow(color: Color.accentColor.opacity(0.5), radius: 8)
                }

                // 删除角标直接放在图标层内，用 topLeading 对齐后向外推一点，
                // 圆心就压在图标左上角上，不会飘到远处。
                if store.isDeleteMode && canDelete {
                    DeleteBadge(app: app, size: DeleteBadgeMetrics.size(for: side))
                        .offset(
                            x: -DeleteBadgeMetrics.outset(for: side),
                            y: -DeleteBadgeMetrics.outset(for: side)
                        )
                }
            }
            // 以图标本身的 frame 作为定位基准，而不是包含高亮描边的更大容器。
            .frame(width: side, height: side)
            // 上报图标矩形：拖拽起点必须落在图标上才算拖动这个应用。
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: IconFramePreferenceKey.self,
                        value: [entryID: proxy.frame(in: .global)]
                    )
                }
            )
            // 点击区域只覆盖图标本身，名称文字不再响应点击。
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .onTapGesture {
                guard !store.isDeleteMode else { return }
                if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                    store.select(entryID, additive: true)
                } else {
                    store.open(entry: .app(app.id))
                }
            }
            .overlay {
                // 拖到图标上时，直接展示松手后会生成的文件夹预览。
                if activeDropIntent == .folder { folderPreview }
            }
            .overlay(alignment: .leading) {
                if activeDropIntent == .insert {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor)
                        .frame(width: 4, height: side * 0.85)
                        .offset(x: -7)
                }
            }
            .frame(width: side + 12, height: side + 12)

            if showName {
                Text(app.displayName)
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.7), radius: 3, x: 0, y: 1)
                    .frame(width: side + 8, height: 34, alignment: .top)
                    // 图标图片自带一圈透明留白，按边长比例上提名称，抵消视觉间距。
                    .offset(y: -side * 0.05)
            }
        }
        .padding(.vertical, 4)
        .scaleEffect(hovered ? 1.065 : 1)
        .opacity(store.draggingEntryIDs.contains(entryID) ? 0.35 : 1)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: hovered)
        .deleteModeWobble(store.isDeleteMode)
        .contextMenu { AppContextMenu(app: app, entryID: entryID) }
    }
}
