import Foundation

struct SavedVideo: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let author: String
    let liked: Bool
    let favorite: Bool

    var link: URL? {
        guard !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return URL(string: "https://www.douyin.com/video/" + id)
    }
}

struct Snapshot: Codable {
    let stamp: Int64
    let videos: [SavedVideo]
}

extension Snapshot {
    static func latest(_ data: Data?, after stamp: Int64, at now: Date = Date()) -> Snapshot? {
        guard let data, data.count <= 50_000,
              let candidate = try? PropertyListDecoder().decode(Snapshot.self, from: data),
              candidate.stamp > stamp,
              candidate.stamp < Int64((now.timeIntervalSince1970 + 86400) * 1000),
              candidate.videos.count <= 100,
              candidate.videos.allSatisfy({ $0.link != nil }) else { return nil }
        return candidate
    }

    func encoded() -> Data? {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var list = Array(videos.prefix(100))
        while let data = try? encoder.encode(Snapshot(stamp: stamp, videos: list)) {
            if data.count <= 50_000 { return data }
            if list.isEmpty { break }
            list.removeLast()
        }
        return nil
    }
}
