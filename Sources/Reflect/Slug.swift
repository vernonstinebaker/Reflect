import Foundation

public enum Slug {
    private static let windowsReserved: Set<String> = [
        "con", "prn", "aux", "nul",
        "com1", "com2", "com3", "com4", "com5", "com6", "com7", "com8", "com9",
        "lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9",
    ]

    private static let maxCodePoints = 60

    public static func forTitle(_ title: String) -> String {
        let nfc = title.precomposedStringWithCanonicalMapping
        let lowered = nfc.lowercased()

        var slug = ""
        var pendingDash = false
        for scalar in lowered.unicodeScalars {
            if scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
                if pendingDash && !slug.isEmpty {
                    slug.unicodeScalars.append("-")
                }
                pendingDash = false
                slug.unicodeScalars.append(scalar)
            } else if scalar == "_" || scalar == "-" || scalar.properties.isWhitespace {
                pendingDash = true
            }
        }
        while slug.hasSuffix("-") { slug.removeLast() }

        var capped = String()
        capped.unicodeScalars.append(contentsOf: slug.unicodeScalars.prefix(maxCodePoints))
        slug = capped
        while slug.hasSuffix("-") { slug.removeLast() }

        if slug.isEmpty {
            return "untitled"
        }
        if windowsReserved.contains(slug) {
            return "\(slug)-note"
        }
        return slug
    }

    public static func withCollisionSuffix(_ slug: String, attempt: Int) -> String {
        attempt <= 1 ? slug : "\(slug)-\(attempt)"
    }
}
