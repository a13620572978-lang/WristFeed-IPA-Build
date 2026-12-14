import Foundation
import CoreGraphics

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

enum ViewerLayout {
    // VideoPlayer fits inside the supplied frame. Enlarge only the dimension that must
    // overflow the watch. The caller then rotates, centers, and clips that frame.
    static func playerFrame(viewport: CGSize, video: CGSize, rotated: Bool, fill: Bool) -> CGSize {
        let canvas = rotated ? CGSize(width: viewport.height, height: viewport.width) : viewport
        guard fill, canvas.width > 0, canvas.height > 0, video.width > 0, video.height > 0,
              video.width.isFinite, video.height.isFinite else { return canvas }
        let scale = max(canvas.width / video.width, canvas.height / video.height)
        let width = video.width * scale
        let height = video.height * scale
        guard width.isFinite, height.isFinite else { return canvas }
        return CGSize(width: width, height: height)
    }

    static func shouldReturn(_ drag: CGSize) -> Bool {
        abs(drag.width) >= 30 && abs(drag.width) > abs(drag.height) * 1.6
    }
}

enum FeedPacing {
    static func nextRequest(started: Double, finished: Double, legacy: Bool, added: Int) -> Double {
        // The legacy relay timestamps its five-second cache before the upstream request.
        if legacy { return max(started + 5.15, finished + (added == 0 ? 1.5 : 0.4)) }
        return finished + (added == 0 ? 2.0 : 0.7)
    }
}
