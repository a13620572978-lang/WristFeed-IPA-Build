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
    }
}
