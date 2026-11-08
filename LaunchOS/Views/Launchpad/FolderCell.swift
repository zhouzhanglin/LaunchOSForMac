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

                miniGrid
                    .padding(side * 0.14)
            }
            .frame(width: side, height: side)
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
            }
        }
        .scaleEffect(hovered ? 1.06 : 1)
        .opacity(store.draggingEntryIDs.contains(entry.id) ? 0.35 : 1)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: hovered)
        .onHover { hovered = $0 }
        .deleteModeWobble(store.isDeleteMode)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !store.isDeleteMode else { return }
            if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                store.select(entry.id, additive: true)
            } else {
                store.open(entry: entry)
            }
        }
        .contextMenu { FolderContextMenu(entry: entry) }
    }

    private var miniGrid: some View {
        let apps = entry.folder.flatMap { store.apps(in: $0) } ?? []
        let mini: CGFloat = side * 0.22
        return LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(mini), spacing: side * 0.055), count: 3),
            spacing: side * 0.055
        ) {
            ForEach(apps.prefix(9)) { app in
                Image(nsImage: store.icons.image(for: app.path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: mini, height: mini)
                    .cornerRadius(mini * 0.22)
            }
        }
        .frame(width: side * 0.78, height: side * 0.78)
    }
}
