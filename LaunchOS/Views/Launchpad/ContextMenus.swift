import AppKit
import SwiftUI

struct AppContextMenu: View {
    @EnvironmentObject private var store: AppStore
    let app: AppItem
    let entryID: String

    var body: some View {
        Button("打开") { store.launch(app) }
        Button("在 Finder 中显示") { store.revealInFinder(app) }
        Divider()
        Button("重命名…") { store.requestRename(app.id) }
        Menu("移到文件夹") {
            if store.folderEntries.isEmpty {
                Text("暂无文件夹（把应用拖到另一个应用上可创建）")
            } else {
                ForEach(store.folderEntries, id: \.id) { folder in
                    Button(folder.name) {
                        store.addToFolder(appIDs: [app.id], folderEntryID: folder.id)
                    }
                }
            }
        }
        Button("隐藏应用") { store.hide([app.id]) }

        if store.selectedEntryIDs.count > 1 {
            Divider()
            Button("隐藏所选 (\(store.selectedEntryIDs.count))") { store.hideSelected() }
            Button("合并为文件夹") { store.createFolderFromSelection() }
            Menu("将所选移入文件夹") {
                if store.folderEntries.isEmpty {
                    Text("暂无文件夹")
                } else {
                    ForEach(store.folderEntries) { folder in
                        Button(folder.name) { store.moveSelectionToFolder(folder.id) }
                    }
                }
            }
        }

        if AppActions.canMoveToTrash(app, customDirectories: store.preferences.customDirectories) {
            Divider()
            Button("移到废纸篓…", role: .destructive) { store.requestTrash(app.id) }
        }
    }
}

struct FolderContextMenu: View {
    @EnvironmentObject private var store: AppStore
    let entry: GridEntry

    var body: some View {
        Button("打开文件夹") { store.open(entry: entry) }
        Button("重命名…") { store.requestFolderRename(entry.id) }
        Divider()
        Button("解散文件夹") { store.dissolveFolder(entryID: entry.id) }
        Button("隐藏其中应用", role: .destructive) { store.deleteFolder(entryID: entry.id) }
    }
}

struct BlankAreaContextMenu: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Menu("排序方式") {
            ForEach(SortMode.allCases) { mode in
                Button {
                    store.updatePreferences { $0.sortMode = mode }
                } label: {
                    if store.preferences.sortMode == mode {
                        Label(mode.title, systemImage: "checkmark")
                    } else {
                        Text(mode.title)
                    }
                }
            }
        }
        Menu("浏览模式") {
            ForEach(BrowseMode.allCases) { mode in
                Button {
                    store.updatePreferences { $0.browseMode = mode }
                } label: {
                    if store.preferences.browseMode == mode {
                        Label(mode.title, systemImage: "checkmark")
                    } else {
                        Text(mode.title)
                    }
                }
            }
        }
        Divider()
        Button("全选") { store.selectAllVisible() }
        Button("重新扫描应用") { Task { await store.refresh() } }
        Divider()
        Button("设置…") { store.openSettings() }
        Button("退出 LaunchOS") { NSApp.terminate(nil) }
    }
}
