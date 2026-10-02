import Foundation
import Reflect

/// `reflect` command-line interface over the same markdown graph.
/// Commands: today | search <query> | show <title> | open <path> | help
public enum ReflectCLI {
    public enum CLIError: Error, Equatable, CustomStringConvertible {
        case unknownCommand(String)
        case missingArgument(String)
        case noteNotFound(String)
        case graphUnavailable(String)

        public var description: String {
            switch self {
            case .unknownCommand(let command): return "unknown command: \(command) (try 'reflect help')"
            case .missingArgument(let hint): return hint
            case .noteNotFound(let title): return "no note matching '\(title)'"
            case .graphUnavailable(let path): return "cannot open graph at \(path)"
            }
        }
    }

    @MainActor
    public static func run(_ arguments: [String], graphOverride: URL? = nil) async throws -> String {
        guard let command = arguments.first else {
            return help()
        }
        let rest = Array(arguments.dropFirst())

        let folder: URL
        if let graphOverride {
            folder = graphOverride
        } else if let env = ProcessInfo.processInfo.environment["REFLECT_GRAPH"] {
            folder = URL(fileURLWithPath: env)
        } else {
            folder = GraphLocation.current()
        }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let store = try? GraphStore(folder: folder) else {
            throw CLIError.graphUnavailable(folder.path)
        }
        let index = SearchIndex(directory: folder)

        switch command {
        case "today":
            let daily = try store.ensureDaily(date: Date())
            return daily.path
        case "search":
            let query = rest.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else {
                throw CLIError.missingArgument("search requires a query")
            }
            try index.reindexAll(notes: store.notes.filter { !$0.isTemplate })
            let results = try index.search(query, notes: store.notes)
            guard !results.isEmpty else {
                return "No results for \"\(query)\""
            }
            return results.map { result in
                "\(result.note.path)\t\(result.note.title)"
            }.joined(separator: "\n")
        case "show":
            guard let title = rest.first else {
                throw CLIError.missingArgument("show requires a note title")
            }
            guard let note = store.resolve(title: title) else {
                throw CLIError.noteNotFound(title)
            }
            return note.source
        case "open":
            guard let path = rest.first, let note = store.note(path: path) else {
                throw CLIError.noteNotFound(rest.joined(separator: " "))
            }
            return note.source
        case "notes":
            return store.notes
                .filter { !$0.isTemplate }
                .sorted { $0.title < $1.title }
                .map { "\($0.path)\t\($0.title)" }
                .joined(separator: "\n")
        case "models":
            // Debug helper: verify a provider's model list from the terminal.
            // usage: reflect models <url> <key>
            guard rest.count >= 2 else {
                throw CLIError.missingArgument("models requires <url> <apiKey>")
            }
            var raw = rest[0]
            while raw.hasSuffix("/") { raw.removeLast() }
            if raw.lowercased().hasSuffix("/v1") { raw = String(raw.dropLast(3)) }
            let base = URL(string: raw.isEmpty ? "https://api.openai.com" : raw)!
            let ids = try await AIModelList.fetchModelIDs(baseURL: base, apiKey: rest[1])
            return ids.isEmpty ? "(provider listed no models)" : ids.joined(separator: "\n")
        case "help", "--help", "-h":
            return help()
        default:
            throw CLIError.unknownCommand(command)
        }
    }

    static func help() -> String {
        """
        reflect — notes from the command line

        USAGE: reflect <command> [arguments]

        COMMANDS:
          today            Print (creating if needed) today's daily note path
          search <query>   Full-text search; prints path<TAB>title per result
          show <title>     Print a note's markdown by title (case-insensitive)
          open <path>      Print a note's markdown by graph-relative path
          notes            List all notes as path<TAB>title
          help             Show this help

        ENVIRONMENT:
          REFLECT_GRAPH    Path to the graph folder (overrides the app default)
        """
    }
}
