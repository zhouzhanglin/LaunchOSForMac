import SwiftUI
import UniformTypeIdentifiers

struct GridFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0 { value = next }
    }
}

enum DragPayload {
    /// 使用系统已知的文本类型，保证 onDrag 能稳定启动；
    /// 数据表示限制为仅本进程可见，Finder / Xcode 取不到内容，
    /// 因此不会在桌面生成文本片段，系统也不会给出复制用的 + 角标。
    static let typeIdentifier = UTType.utf8PlainText.identifier

    static func provider(for entryID: String) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: typeIdentifier,
            visibility: .ownProcess
        ) { completion in
            completion(entryID.data(using: .utf8), nil)
            return nil
        }
        return provider
    }
}

struct GridMetrics {
    let columns: Int
    let rows: Int
    let side: CGFloat
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let spacing: CGFloat
    let rowSpacing: CGFloat
    let gridWidth: CGFloat
    let gridHeight: CGFloat

    init(
        size: CGSize,
        columns: Int,
        rows: Int,
        showNames: Bool,
        horizontalSpacing: CGFloat = 14,
        verticalSpacing: CGFloat = 0,
        iconScale: CGFloat = 1
    ) {
        let cols = max(1, columns)
        let lineCount = max(1, rows)
        self.columns = cols
        self.rows = lineCount
        let inset: CGFloat = 84
        let availableWidth = max(240, size.width - inset * 2)
        let availableHeight = max(160, size.height)
        let hSpacing = max(0, horizontalSpacing)
        let vSpacing = max(0, verticalSpacing)

        // 使用正方形单元格并让网格整体居中：
        // 弹性列会把间距吸收到列宽里，导致调整间距时图标位置几乎不变。
        let cellByWidth = (availableWidth - hSpacing * CGFloat(cols - 1)) / CGFloat(cols)
        let cellByHeight = (availableHeight - vSpacing * CGFloat(lineCount - 1)) / CGFloat(lineCount)
        let cell = max(110, min(cellByWidth, cellByHeight))

        let nameSpace: CGFloat = showNames ? 50 : 14
        let baseSide = min(max(28, cell - nameSpace - 10), 200)
        let scale = min(max(iconScale, 0.4), 1.0)
        self.side = max(24, baseSide * scale)
        self.cellWidth = cell
        self.cellHeight = cell
        self.spacing = hSpacing
        self.rowSpacing = vSpacing
        self.gridWidth = cell * CGFloat(cols) + hSpacing * CGFloat(cols - 1)
        self.gridHeight = cell * CGFloat(lineCount) + vSpacing * CGFloat(lineCount - 1)
    }
}

struct AppGridPageView: View {
    @EnvironmentObject private var store: AppStore
    let entries: [GridEntry]
    let pageIndex: Int
    let size: CGSize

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
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.fixed(metrics.cellWidth), spacing: metrics.spacing),
                count: metrics.columns
            ),
            spacing: metrics.rowSpacing
        ) {
            ForEach(entries) { entry in
                cell(for: entry)
                    .frame(width: metrics.cellWidth, height: metrics.cellHeight)
                    .onDrop(
                        of: [UTType.utf8PlainText, .data],
                        delegate: GridDropDelegate(
                            store: store,
                            targetID: entry.id,
                            pageIndex: pageIndex,
                            cellSize: CGSize(width: metrics.cellWidth, height: metrics.cellHeight)
                        )
                    )
            }

            // 拖拽时把当前页剩余的空位以虚线框显示出来。
            if store.isDraggingItem {
                let remaining = max(0, store.preferences.pageSize - entries.count)
                let placeholders = min(remaining, metrics.columns * 2)
                ForEach(0..<placeholders, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: metrics.side * 0.24, style: .continuous)
                        .stroke(style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                        .foregroundStyle(.white.opacity(0.32))
                        .frame(width: metrics.side * 0.82, height: metrics.side * 0.82)
                        .frame(width: metrics.cellWidth, height: metrics.cellHeight)
                }
            }
        }
        .frame(width: metrics.gridWidth, height: metrics.gridHeight, alignment: .topLeading)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: GridFramePreferenceKey.self,
                    value: proxy.frame(in: .global)
                )
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            // 空白区域右键菜单只挂在背景层；翻页由旁路事件监听处理，
            // 避免与图标上的 SwiftUI 拖拽手势竞争。
            Color.clear
                .contentShape(Rectangle())
                .contextMenu { BlankAreaContextMenu() }
        }
        .onPreferenceChange(GridFramePreferenceKey.self) { frame in
            if pageIndex == store.currentPage, frame.width > 0 {
                store.gridFrame = frame
            }
        }
        .contentShape(Rectangle())
        .onDrop(
            of: [UTType.utf8PlainText, .data],
            delegate: GridDropDelegate(store: store, targetID: nil, pageIndex: pageIndex, cellSize: .zero)
        )
    }

    @ViewBuilder
    private func cell(for entry: GridEntry) -> some View {
        if let app = store.app(for: entry) {
            AppIconCell(
                app: app,
                entryID: entry.id,
                side: metrics.side,
                showName: store.preferences.showAppNames,
                isSelected: store.selectedEntryIDs.contains(entry.id),
                isHighlighted: store.highlightedEntryID == entry.id
            )
            // 展开文件夹时其它图标淡出，把舞台让给放大过渡的文件夹。
            .opacity(store.expandedFolder == nil ? 1 : 0)
        } else if entry.folder != nil {
            FolderCell(
                entry: entry,
                side: metrics.side,
                showName: store.preferences.showFolderNames
            )
        }
    }
}

struct GridDropDelegate: DropDelegate {
    let store: AppStore
    let targetID: String?
    let pageIndex: Int
    let cellSize: CGSize

    func validateDrop(info: DropInfo) -> Bool {
        // onDrop 已按私有类型注册；私有 UTI 未在系统数据库中声明，
        // 这里不再做 conforms 检查，避免系统层级判断把合法拖拽拒掉。
        true
    }

    func dropEntered(info: DropInfo) {
        updateTarget(location: info.location)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        updateTarget(location: info.location)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        MainActor.assumeIsolated {
            store.updateDropTarget(nil, intent: .none)
        }
    }

    private func updateTarget(location: CGPoint) {
        MainActor.assumeIsolated {
            let (id, intent) = classify(location: location)
            store.updateDropTarget(id, intent: intent)
        }
    }

    @MainActor
    private func classify(location: CGPoint) -> (String?, DropIntent) {
        guard let targetID else { return (nil, .insert) }
        if store.folderEntry(with: targetID) != nil { return (targetID, .merge) }

        let inCenter: Bool = {
            guard cellSize.width > 0, cellSize.height > 0 else { return false }
            let x = location.x / cellSize.width
            let y = location.y / cellSize.height
            return (0.22...0.78).contains(x) && (0.10...0.90).contains(y)
        }()
        if inCenter, store.appIDForEntry(targetID) != nil { return (targetID, .folder) }
        return (targetID, .insert)
    }

    func performDrop(info: DropInfo) -> Bool {
        let location = info.location
        let candidates = info.itemProviders(for: [UTType.utf8PlainText])
        let providers = candidates.isEmpty ? info.itemProviders(for: [.data]) : candidates
        guard let provider = providers.first else { return false }

        // 私有类型只在本应用内传递，读取对应的条目 ID。
        let typeID = provider.registeredTypeIdentifiers.first {
            $0 == DragPayload.typeIdentifier
        } ?? DragPayload.typeIdentifier

        provider.loadDataRepresentation(forTypeIdentifier: typeID) { data, _ in
            guard let data, let dragged = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in
                store.endDrag()
                self.apply(dragged: dragged, location: location)
            }
        }
        return true
    }

    @MainActor
    private func apply(dragged: String, location: CGPoint) {
        guard dragged != targetID else { return }

        if let targetID, store.folderEntry(with: targetID) != nil {
            let ids = draggedIDs(dragged)
            store.addToFolder(appIDs: ids, folderEntryID: targetID)
            return
        }

        let inCenter: Bool = {
            guard cellSize.width > 0, cellSize.height > 0 else { return false }
            let x = location.x / cellSize.width
            let y = location.y / cellSize.height
            // 扩大到图标与名称覆盖的范围，拖到图标上即触发文件夹创建。
            return (0.22...0.78).contains(x) && (0.10...0.90).contains(y)
        }()

        if inCenter, let targetID, let first = store.appIDForEntry(dragged),
           let second = store.appIDForEntry(targetID) {
            store.createFolder(appIDs: [first, second])
            return
        }

        let ids = store.selectedEntryIDs.contains(dragged) && store.selectedEntryIDs.count > 1
            ? Array(store.selectedEntryIDs)
            : [dragged]
        store.move(entryIDs: ids, toPage: pageIndex, before: targetID)
    }

    @MainActor
    private func draggedIDs(_ dragged: String) -> [String] {
        let candidates = store.selectedEntryIDs.contains(dragged) && store.selectedEntryIDs.count > 1
            ? Array(store.selectedEntryIDs)
            : [dragged]
        return candidates.compactMap { store.appIDForEntry($0) }
    }
}
