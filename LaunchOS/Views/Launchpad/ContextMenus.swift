import AppKit
import SwiftUI

struct AppContextMenu: View {
    @EnvironmentObject private var store: AppStore
    let app: AppItem
    let entryID: String

    var body: some View {
        Button(L("act.open")) { store.launch(app) }
        Button(L("act.finder")) { store.revealInFinder(app) }
        Divider()
        Button(L("mgr.rename.ell")) { store.requestRename(app.id) }
        Menu(L("lp.movefolder")) {
            if store.folderEntries.isEmpty {
                Text(L("lp.nofolder.desc"))
            } else {
                ForEach(store.folderEntries, id: \.id) { folder in
                    Button(folder.name) {
                        store.addToFolder(appIDs: [app.id], folderEntryID: folder.id)
                    }
                }
            }
        }
        Button(L("mgr.hide")) { store.hide([app.id]) }

        if store.selectedEntryIDs.count > 1 {
            Divider()
            Button(String(format: L("lp.hide.seln"), store.selectedEntryIDs.count)) { store.hideSelected() }
            Button(L("lp.merge")) { store.createFolderFromSelection() }
            Menu(L("lp.movesel")) {
                if store.folderEntries.isEmpty {
                    Text(L("lp.nofolder"))
                } else {
                    ForEach(store.folderEntries) { folder in
                        Button(folder.name) { store.moveSelectionToFolder(folder.id) }
                    }
                }
            }
        }

        if AppActions.canMoveToTrash(app, customDirectories: store.preferences.customDirectories) {
            Divider()
            Button(L("mgr.trash.ell"), role: .destructive) { store.requestTrash(app.id) }
        }
    }
}

struct FolderContextMenu: View {
    @EnvironmentObject private var store: AppStore
    let entry: GridEntry

    var body: some View {
        Button(L("lp.openfolder")) { store.open(entry: entry) }
        Button(L("mgr.rename.ell")) { store.requestFolderRename(entry.id) }
        Divider()
        Button(L("lp.dissolve")) { store.dissolveFolder(entryID: entry.id) }
        Button(L("lp.hideinside"), role: .destructive) { store.deleteFolder(entryID: entry.id) }
    }
}

struct BlankAreaContextMenu: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Menu(L("lay.sortby")) {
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
        Menu(L("lay.browsemode")) {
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
        Button(L("lp.selectall")) { store.selectAllVisible() }
        Button(L("lp.rescan")) { Task { await store.refresh() } }
        Divider()
        Button(L("act.settings")) { store.openSettings() }
        Button(L("act.quit")) { NSApp.terminate(nil) }
    }
}
