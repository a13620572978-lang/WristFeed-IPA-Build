import Foundation

/// One deliberate crown movement per page, even if watchOS delivers a burst of deltas.
struct CrownPager {
    private var partial = 0.0
    private var lastTick = -Double.infinity
    private var unlock = -Double.infinity

    mutating func step(delta: Double, at now: TimeInterval) -> Bool? {
        guard delta.isFinite, delta != 0, now >= unlock else { return nil }
        if now - lastTick > 0.5 || partial * delta < 0 { partial = 0 }
        lastTick = now
        partial += delta
        guard abs(partial) >= 0.95 else { return nil }
        let next = partial > 0
        partial = 0
        unlock = now + 0.55
        return next
    }
}

enum MediaPolicy {
    static let warmLimit = 6 * 1024 * 1024

    static func mayWarm(status: Int, range: String?, length: Int64) -> Bool {
        if status == 200 { return length > 0 && length <= Int64(warmLimit) }
        guard status == 206, let range, range.hasPrefix("bytes 0-1/"),
              let size = Int(range.dropFirst("bytes 0-1/".count)) else { return false }
        return size > 0 && size <= warmLimit
    }
}
