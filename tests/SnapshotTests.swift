import Foundation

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
    }
}
