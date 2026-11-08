import Foundation
import Darwin
import OSLog

/// 监听应用目录写事件，300ms 防抖后触发一次增量刷新。
final class FileSystemWatcher {
    private static let logger = Logger(subsystem: "com.launchos.local", category: "watcher")

    private var sources: [any DispatchSourceFileSystemObject] = []
    private var descriptors: [Int32] = []
    private var workItem: DispatchWorkItem?
    private var handler: (() -> Void)?
    private var lastFire: Date = .distantPast

    func start(directories: [URL], onChange: @escaping () -> Void) {
        stop()
        handler = onChange

        for directory in directories {
            let fd = open(directory.path, O_EVTONLY)
            guard fd >= 0 else {
                Self.logger.warning("目录监听打开失败")
                continue
            }
            descriptors.append(fd)
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .link],
                queue: .main
            )
            source.setEventHandler { [weak self] in self?.scheduleRefresh() }
            source.setCancelHandler { close(fd) }
            source.resume()
            sources.append(source)
        }
    }

    func stop() {
        workItem?.cancel()
        workItem = nil
        sources.forEach { $0.cancel() }
        sources.removeAll()
        descriptors.removeAll()
        handler = nil
    }

    private func scheduleRefresh() {
        workItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let now = Date()
            guard now.timeIntervalSince(self.lastFire) > 0.25 else { return }
            self.lastFire = now
            self.handler?()
        }
        workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    }
}
