import Foundation

public enum ULID {
    private static let crockford = Array("0123456789abcdefghjkmnpqrstvwxyz")
    private static let state = State()

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var lastTime: UInt64 = 0
        private var lastRandom: UInt128 = 0

        func nextRandom(after time: UInt64) -> UInt128 {
            lock.lock()
            defer { lock.unlock() }
            let random: UInt128
            if time == lastTime {
                random = lastRandom &+ 1
            } else {
                random = UInt128(UInt64.random(in: .min ... .max)) << 16 | UInt128(UInt16.random(in: .min ... .max))
            }
            lastTime = time
            lastRandom = random
            return random
        }
    }

    public static func generate(timeMillis: UInt64? = nil) -> String {
        let time = timeMillis ?? currentMillis()
        let random = state.nextRandom(after: time)

        var chars = [Character](repeating: "0", count: 26)
        chars[0] = crockford[Int((time >> 45) & 0x07)]
        for i in 0..<9 {
            chars[1 + i] = crockford[Int((time >> (40 - 5 * i)) & 0x1F)]
        }
        for i in 0..<16 {
            chars[10 + i] = crockford[Int((random >> (75 - 5 * i)) & 0x1F)]
        }
        return String(chars)
    }

    private static func currentMillis() -> UInt64 {
        UInt64((Date().timeIntervalSince1970 * 1000.0).rounded())
    }
}
