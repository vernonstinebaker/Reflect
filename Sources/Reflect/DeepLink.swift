import Foundation

public enum DeepLink: Equatable {
    case openToday
    case openNote(title: String)
    case appendToDaily(text: String)
    case createNote(title: String, body: String)
    case capture(url: String, title: String, selection: String)
}

/// Parses and sanitizes `reflect://` deep links coming from the browser
/// capture extension, scripts, and other apps. All external text is trimmed
/// and length-capped before it touches the graph.
public enum DeepLinkRouter {
    static let maxTextLength = 300
    static let maxBodyLength = 20_000

    /// URL for an in-app wiki link, consumed by the deep-link router so
    /// preview links navigate (or create) exactly like external links.
    public static func wikiLinkURL(target: String) -> URL? {
        var components = URLComponents()
        components.scheme = "reflect"
        components.host = "note"
        components.queryItems = [URLQueryItem(name: "title", value: target)]
        return components.url
    }

    /// URL for an in-app wiki link, consumed by the deep-link router so
    /// preview links navigate (or create) exactly like external links.
    public static func parse(_ url: URL) -> DeepLink? {
        guard url.scheme?.lowercased() == "reflect" else { return nil }
        let host = url.host?.lowercased() ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        func value(_ name: String) -> String? {
            query.first { $0.name == name }?.value
        }

        func clean(_ raw: String?, limit: Int = maxTextLength) -> String? {
            guard let raw else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return String(trimmed.prefix(limit))
        }

        switch host {
        case "today":
            return .openToday
        case "note":
            guard let title = clean(value("title")) else { return nil }
            return .openNote(title: title)
        case "daily":
            guard let text = clean(value("append"), limit: maxBodyLength) else { return nil }
            return .appendToDaily(text: text)
        case "new":
            guard let title = clean(value("title")) else { return nil }
            let body = clean(value("body"), limit: maxBodyLength) ?? ""
            return .createNote(title: title, body: body)
        case "capture":
            guard let link = clean(value("url"), limit: 2000),
                  link.hasPrefix("http://") || link.hasPrefix("https://") else {
                return nil
            }
            let title = clean(value("title")) ?? link
            let selection = clean(value("text"), limit: maxBodyLength) ?? ""
            return .capture(url: link, title: title, selection: selection)
        default:
            return nil
        }
    }
}
