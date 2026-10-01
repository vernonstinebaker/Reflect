import Foundation

public enum LegacyJSONImporter {
    public struct Report: Sendable, Equatable {
        public var imported: Int
        public var skipped: Int
    }

    private struct LegacyNote: Decodable {
        let id: String
        let title: String
        let content: String
    }

    private static let isoDate = try! NSRegularExpression(pattern: #"^\d{4}-\d{2}-\d{2}$"#)

    @discardableResult
    public static func importStore(at legacyDir: URL, into graphDir: URL) throws -> Report {
        var report = Report(imported: 0, skipped: 0)
        let files = try FileManager.default.contentsOfDirectory(
            at: legacyDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension == "json" }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        for file in files {
            guard let data = try? Data(contentsOf: file),
                  let legacy = try? decoder.decode(LegacyNote.self, from: data) else {
                report.skipped += 1
                continue
            }
            let title = legacy.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let isDaily = isoDate.firstMatch(
                in: title,
                range: NSRange(location: 0, length: (title as NSString).length)
            ) != nil && GraphPaths.isCalendarDate(title)

            let path: String
            if isDaily {
                path = try GraphPaths.dailyPath(title)
            } else {
                path = GraphPaths.notePath(Slug.forTitle(title))
            }

            let target = graphDir.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: target.path) {
                report.skipped += 1
                continue
            }

            var source = legacy.content
            if !isDaily {
                let hasTitleHeading = source
                    .split(separator: "\n", omittingEmptySubsequences: false)
                    .contains { $0.trimmingCharacters(in: .whitespaces) == "# \(title)" }
                if !hasTitleHeading {
                    source = "# \(title)\n\n" + source
                }
            }
            source = Frontmatter.upsert(source, id: ULID.generate())

            let directory = target.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try source.write(to: target, atomically: true, encoding: .utf8)
            report.imported += 1
        }
        return report
    }
}
