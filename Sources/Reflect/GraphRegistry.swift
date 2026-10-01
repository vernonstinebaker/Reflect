import Foundation

public struct GraphRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var color: String?
    public var lastOpened: Date
}

/// Registry of the user's graphs (graph folders), persisted in UserDefaults.
public final class GraphRegistry: @unchecked Sendable {
    private static let key = "graphRegistry"
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var graphs: [GraphRecord] {
        load()
    }

    public var recents: [GraphRecord] {
        load().sorted { $0.lastOpened > $1.lastOpened }
    }

    public func register(url: URL, name: String?) {
        lock.lock()
        defer { lock.unlock() }
        var all = load()
        let path = url.standardizedFileURL.path
        if let index = all.firstIndex(where: { $0.id == path }) {
            if let name {
                all[index].name = name
            }
            all[index].lastOpened = Date()
        } else {
            all.append(GraphRecord(
                id: path,
                name: name ?? URL(fileURLWithPath: path).lastPathComponent,
                color: nil,
                lastOpened: Date()
            ))
        }
        persist(all)
    }

    public func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        var all = load()
        all.removeAll { $0.id == id }
        persist(all)
    }

    public func touch(id: String) {
        lock.lock()
        defer { lock.unlock() }
        var all = load()
        if let index = all.firstIndex(where: { $0.id == id }) {
            all[index].lastOpened = Date()
        }
        persist(all)
    }

    private func load() -> [GraphRecord] {
        guard let data = defaults.data(forKey: Self.key),
              let records = try? JSONDecoder().decode([GraphRecord].self, from: data) else {
            return []
        }
        return records
    }

    private func persist(_ records: [GraphRecord]) {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
