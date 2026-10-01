import Foundation

/// Watches a graph folder for external edits and fires a debounced change
/// callback. Markdown files are the source of truth, so the store must track
/// edits made behind its back.
public final class GraphWatcher: @unchecked Sendable {
    private let folder: URL
    private let debounce: TimeInterval
    private let onChange: @Sendable () -> Void

    private var source: DispatchSourceFileSystemObject?
    private var descriptor: Int32 = -1
    private var pendingWork: DispatchWorkItem?
    private let queue = DispatchQueue(label: "Reflect.GraphWatcher", qos: .utility)
    private let stateLock = NSLock()

    public init(folder: URL, debounce: TimeInterval = 0.25, onChange: @escaping @Sendable () -> Void) throws {
        self.folder = folder
        self.debounce = debounce
        self.onChange = onChange
        try start()
    }

    deinit {
        stop()
    }

    private func start() throws {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            throw GraphStoreError.folderMissing(folder.path)
        }
        descriptor = fd
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: .write,
            queue: queue
        )
        source.setEventHandler { [weak self] in
            self?.schedule()
        }
        source.setCancelHandler { [fd] in
            close(fd)
        }
        source.resume()
        self.source = source
    }

    private func schedule() {
        stateLock.lock()
        pendingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.onChange()
        }
        pendingWork = work
        stateLock.unlock()
        queue.asyncAfter(deadline: .now() + debounce, execute: work)
    }

    public func stop() {
        stateLock.lock()
        let source = self.source
        self.source = nil
        stateLock.unlock()
        source?.cancel()
        descriptor = -1
    }
}
