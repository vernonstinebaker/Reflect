import Foundation

public enum GraphPathKind: String, Sendable, Equatable {
    case note
    case attachment
}

public enum GraphPathsError: Error, Equatable {
    case invalidDailyDate(String)
}

public enum GraphPaths {
    public static let dailyDir = "daily"
    public static let notesDir = "notes"
    public static let templatesDir = "templates"
    public static let assetsDir = "assets"
    public static let audioMemosDir = "audio-memos"

    private static let reservedNoteTrees: Set<String> = [assetsDir, audioMemosDir]

    static let attachmentExtensions: Set<String> = [
        "3gp", "7z", "avif", "bmp", "csv", "doc", "docx", "epub", "flac", "gif", "gz", "heic",
        "ics", "jpeg", "jpg", "json", "key", "log", "m4a", "mkv", "mov", "mp3", "mp4", "numbers",
        "odp", "ods", "odt", "ogg", "ogv", "pages", "pdf", "png", "ppt", "pptx", "rtf", "svg",
        "tar", "tif", "tiff", "tsv", "txt", "wav", "webm", "webp", "xls", "xlsx", "xml", "yaml",
        "yml", "zip",
    ]

    private static let dailyPathRegex = try! NSRegularExpression(pattern: #"^daily/(\d{4}-\d{2}-\d{2})\.md$"#)
    private static let isoDateRegex = try! NSRegularExpression(pattern: #"^\d{4}-\d{2}-\d{2}$"#)

    public static func isCalendarDate(_ date: String) -> Bool {
        guard isoDateRegex.firstMatch(in: date, range: NSRange(location: 0, length: (date as NSString).length)) != nil else {
            return false
        }
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return false }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let parsed = calendar.date(from: components) else { return false }
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: parsed)
        return roundTrip.year == parts[0] && roundTrip.month == parts[1] && roundTrip.day == parts[2]
    }

    public static func dailyPath(_ date: String) throws -> String {
        guard isCalendarDate(date) else {
            throw GraphPathsError.invalidDailyDate(date)
        }
        return "\(dailyDir)/\(date).md"
    }

    public static func isDaily(_ path: String) -> Bool {
        dateFromDailyPath(path) != nil
    }

    public static func dateFromDailyPath(_ path: String) -> String? {
        guard let match = dailyPathRegex.firstMatch(
            in: path,
            range: NSRange(location: 0, length: (path as NSString).length)
        ), match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: path) else {
            return nil
        }
        let date = String(path[range])
        return isCalendarDate(date) ? date : nil
    }

    public static func notePath(_ slug: String) -> String {
        "\(notesDir)/\(slug).md"
    }

    public static func templatePath(_ slug: String) -> String {
        "\(templatesDir)/\(slug).md"
    }

    public static func assetPath(_ name: String) -> String {
        "\(assetsDir)/\(name)"
    }

    public static func audioMemoPath(_ name: String) -> String {
        "\(audioMemosDir)/\(name)"
    }

    public static func foldGraphPath(_ path: String) -> String {
        let nfc = path.precomposedStringWithCanonicalMapping
        let ascii = String(nfc.map { char -> Character in
            guard let asciiValue = char.asciiValue, char.isASCII else { return char }
            if asciiValue >= 65 && asciiValue <= 90 {
                return Character(UnicodeScalar(asciiValue + 32))
            }
            return char
        })
        return ascii
    }

    public static func isSafeVisibleGraphPath(_ path: String) -> Bool {
        if path.isEmpty || path.hasPrefix("/") || path.contains("\\") {
            return false
        }
        if path.range(of: #"^[A-Za-z]:"#, options: .regularExpression) != nil {
            return false
        }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { component in
            !component.isEmpty && !component.hasPrefix(".")
        }
    }

    public static func classifyGraphPath(_ path: String) -> GraphPathKind? {
        guard isSafeVisibleGraphPath(path) else { return nil }
        let components = path.split(separator: "/")
        guard let first = components.first, let filename = components.last else { return nil }
        guard let separator = filename.lastIndex(of: ".") else { return nil }
        let extensionStart = filename.index(after: separator)
        guard extensionStart < filename.endIndex else { return nil }
        let `extension` = String(filename[extensionStart...])
        if `extension` == "md" && !reservedNoteTrees.contains(foldGraphPath(String(first))) {
            return .note
        }
        return attachmentExtensions.contains(foldGraphPath(`extension`)) ? .attachment : nil
    }

    public static func isNotePath(_ path: String) -> Bool {
        classifyGraphPath(path) == .note
    }

    public static func isAttachmentPath(_ path: String) -> Bool {
        classifyGraphPath(path) == .attachment
    }

    public static func isTemplatePath(_ path: String) -> Bool {
        path.hasPrefix("\(templatesDir)/") && isNotePath(path)
    }

    public static func mayContainNotes(_ path: String) -> Bool {
        guard isSafeVisibleGraphPath(path) else { return false }
        guard let first = path.split(separator: "/").first else { return false }
        return !reservedNoteTrees.contains(foldGraphPath(String(first)))
    }
}
