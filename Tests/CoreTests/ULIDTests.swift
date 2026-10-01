import Testing
import Foundation
@testable import Reflect

@Suite("ULID", .serialized)
struct ULIDTests {
    @Test("generates 26 lowercase Crockford base32 characters")
    func shape() {
        let id = ULID.generate()
        #expect(id.count == 26)
        let allowed = Set("0123456789abcdefghjkmnpqrstvwxyz")
        #expect(id.allSatisfy { allowed.contains($0) })
        #expect(id == id.lowercased())
    }

    @Test("lexicographic order follows time order")
    func timeOrdering() {
        let earlier = ULID.generate(timeMillis: 1_000_000)
        let later = ULID.generate(timeMillis: 2_000_000)
        #expect(earlier < later)
    }

    @Test("unique across many generations")
    func uniqueness() {
        var seen = Set<String>()
        for _ in 0..<1_000 {
            seen.insert(ULID.generate())
        }
        #expect(seen.count == 1_000)
    }

    @Test("monotonic within the same millisecond")
    func monotonicSameMillis() {
        let first = ULID.generate(timeMillis: 42)
        let second = ULID.generate(timeMillis: 42)
        #expect(first < second)
    }
}
