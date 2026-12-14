import Foundation
import CoreGraphics

@main
struct SnapshotTests {
    static func main() throws {
        let data = (1...140).map { index in
            SavedVideo(id: String(100000 + index), title: "测试 \(index)", author: "作者",
                       liked: true, favorite: index.isMultiple(of: 2))
        }
        let first = Snapshot(stamp: 1, videos: data).encoded()!
        let received = Snapshot.latest(first, after: 0)!
        precondition(received.videos == Array(data.prefix(100)))
        precondition(first.count <= 50_000)
        precondition(Snapshot.latest(first, after: 1) == nil)
        let clear = Snapshot(stamp: 2, videos: []).encoded()!
        precondition(Snapshot.latest(clear, after: 1)?.videos.isEmpty == true)
        precondition(Snapshot.latest(first, after: 2) == nil)
        let malformed = SavedVideo(id: "../../bad", title: "", author: "", liked: true, favorite: false)
        precondition(Snapshot.latest(Snapshot(stamp: 3, videos: [malformed]).encoded(), after: 2) == nil)
        precondition(Snapshot.latest(Data(repeating: 0, count: 50001), after: 0) == nil)
        precondition(received.videos[0].link?.absoluteString == "https://www.douyin.com/video/100001")
        let plist = try PropertyListSerialization.propertyList(from: first, options: [], format: nil) as! [String: Any]
        let items = plist["videos"] as! [[String: Any]]
        precondition(Set(items[0].keys) == Set(["id", "title", "author", "liked", "favorite"]))
        print("Snapshot tests passed")
        precondition(FeedPacing.nextRequest(started: 0, finished: 2, legacy: true, added: 2) == 5.15)
        precondition(FeedPacing.nextRequest(started: 0, finished: 7, legacy: true, added: 0) == 8.5)
        precondition(FeedPacing.nextRequest(started: 0, finished: 2, legacy: false, added: 2) == 2.7)
        precondition(FeedPacing.nextRequest(started: 0, finished: 2, legacy: false, added: 0) == 4)
        print("Feed pacing tests passed")
        var pager = CrownPager()
        precondition(pager.step(delta: 0.4, at: 0) == nil)
        precondition(pager.step(delta: 0.6, at: 0.1) == true)
        precondition(pager.step(delta: 3, at: 0.25) == nil)
        precondition(pager.step(delta: -1, at: 0.9) == false)
        precondition(pager.step(delta: 0.6, at: 1.6) == nil)
        precondition(pager.step(delta: 0.5, at: 2.4) == nil)
        precondition(pager.step(delta: -0.6, at: 2.5) == nil)
        precondition(pager.step(delta: -0.5, at: 2.6) == false)
        precondition(MediaPolicy.mayWarm(status: 206, range: "bytes 0-1/757507", length: 2))
        precondition(MediaPolicy.mayWarm(status: 200, range: nil, length: 512000))
        precondition(!MediaPolicy.mayWarm(status: 206, range: "bytes 0-1/15900000", length: 2))
        precondition(!MediaPolicy.mayWarm(status: 200, range: nil, length: -1))
        precondition(!MediaPolicy.mayWarm(status: 403, range: nil, length: 351))
        precondition(!MediaPolicy.mayWarm(status: 206, range: "bytes 0-1/*", length: 2))
        print("Crown and prefetch policy tests passed")

        let sizes = [CGSize(width: 162, height: 197), CGSize(width: 205, height: 251)]
        for screen in sizes {
            for rotated in [false, true] {
                let canvas = rotated ? CGSize(width: screen.height, height: screen.width) : screen
                for video in [CGSize(width: 1080, height: 1920), CGSize(width: 1920, height: 1080),
                              CGSize(width: 720, height: 720), canvas] {
                    let zoom = ViewerLayout.playerFrame(viewport: screen, video: video, rotated: rotated, fill: true)
                    precondition(zoom.width >= canvas.width - 0.001 && zoom.height >= canvas.height - 0.001)
                    precondition(abs(zoom.width - canvas.width) < 0.001 || abs(zoom.height - canvas.height) < 0.001)
                    precondition(abs(zoom.width / zoom.height - video.width / video.height) < 0.001)
                    let fit = ViewerLayout.playerFrame(viewport: screen, video: video, rotated: rotated, fill: false)
                    precondition(fit == canvas)
                }
                precondition(ViewerLayout.playerFrame(viewport: screen, video: .zero, rotated: rotated, fill: true) == canvas)
            }
        }
        precondition(ViewerLayout.shouldReturn(CGSize(width: 45, height: -8)))
        precondition(ViewerLayout.shouldReturn(CGSize(width: -37, height: 5)))
        precondition(!ViewerLayout.shouldReturn(CGSize(width: 18, height: 1)))
        precondition(!ViewerLayout.shouldReturn(CGSize(width: -43, height: 82)))
        precondition(!ViewerLayout.shouldReturn(CGSize(width: 45, height: 40)))
        print("Video fit, fill and menu gesture tests passed")
    }
}
