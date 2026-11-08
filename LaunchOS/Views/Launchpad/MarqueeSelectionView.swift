import SwiftUI

/// 按住 Shift 拖拽的框选层；未按下 Shift 时完全不参与命中测试，不影响点击与拖放。
struct MarqueeSelectionView: View {
    @EnvironmentObject private var store: AppStore
    let entries: [GridEntry]
    let size: CGSize

    @State private var start: CGPoint?
    @State private var current: CGPoint?

    private var metrics: GridMetrics {
        GridMetrics(
            size: size,
            columns: store.preferences.columns,
            rows: store.preferences.rows,
            showNames: store.preferences.showAppNames,
            horizontalSpacing: store.preferences.iconHorizontalSpacing,
            verticalSpacing: store.preferences.iconVerticalSpacing,
            iconScale: CGFloat(store.preferences.iconSizeScale)
        )
    }

    var body: some View {
        ZStack {
            if let start, let current {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.accentColor.opacity(0.9), lineWidth: 1.5)
                    )
                    .frame(width: abs(current.x - start.x), height: abs(current.y - start.y))
                    .position(x: (start.x + current.x) / 2, y: (start.y + current.y) / 2)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .local)
                .onChanged { value in
                    if start == nil { start = value.startLocation }
                    current = value.location
                    updateSelection()
                }
                .onEnded { _ in
                    start = nil
                    current = nil
                }
        )
        .allowsHitTesting(store.isMarqueeMode)
    }

    private func updateSelection() {
        guard let start, let current else { return }
        let rect = CGRect(
            x: min(start.x, current.x),
            y: min(start.y, current.y),
            width: abs(current.x - start.x),
            height: abs(current.y - start.y)
        )
        let ids = entries.enumerated().compactMap { index, entry -> String? in
            rect.intersects(cellRect(index)) ? entry.id : nil
        }
        store.selectMultiple(ids)
    }

    private func cellRect(_ index: Int) -> CGRect {
        let column = index % metrics.columns
        let row = index / metrics.columns
        let originX = (size.width - metrics.gridWidth) / 2
        let originY: CGFloat = 0
        return CGRect(
            x: originX + CGFloat(column) * (metrics.cellWidth + metrics.spacing),
            y: originY + CGFloat(row) * (metrics.cellHeight + metrics.rowSpacing),
            width: metrics.cellWidth,
            height: metrics.cellHeight
        )
    }
}
