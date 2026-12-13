import Foundation

struct Clip: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let desc: String
    let author: String
    let cover: String
    let duration: Int
    let play: String
    let low: String
    var name: String { author.isEmpty ? "腕上推荐" : "@" + author }
    var source: String { low.isEmpty ? play : low }
    var poster: URL? {
        guard let url = URL(string: cover), url.scheme == "https" else { return nil }
        return url
    }
}

struct CommentPage: Decodable {
    struct Row: Decodable {
        let nickname: String
        let text: String
    }
    let rows: [Row]
    let next: Int
    let hasMore: Bool
}

private struct Feed: Decodable { let items: [Clip] }
private struct Detail: Decodable { let item: Clip }

extension Relay {
    private func read<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        var request = URLRequest(url: try url(path, query), cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw RemoteFailure(obj?["error"] as? String ?? "中转请求失败")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func feed(after: String?) async throws -> [Clip] {
        let result: Feed = try await read("feed", after.map { [URLQueryItem(name: "after", value: $0)] } ?? [])
        return result.items.filter { $0.id.allSatisfy(\.isNumber) && !$0.id.isEmpty && !$0.source.isEmpty }
    }

    func detail(_ id: String) async throws -> Clip {
        let result: Detail = try await read("detail", [.init(name: "id", value: id)])
        guard result.item.id == id else { throw RemoteFailure("未找到这条视频") }
        return result.item
    }

    func comments(_ id: String, cursor: Int) async throws -> CommentPage {
        try await read("comments", [.init(name: "id", value: id),
                                    .init(name: "cursor", value: String(cursor))])
    }

    func media(_ address: String) -> URL? {
        guard let target = URL(string: address), target.scheme == "https",
              let host = target.host?.lowercased(),
              ["douyin.com", "iesdouyin.com", "snssdk.com", "douyinvod.com", "byteicdn.com",
               "zjcdn.com", "pstatp.com", "byteimg.com", "douyinpic.com", "amemv.com"]
                .contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        return target
    }

    func proxy(_ clip: Clip) -> URL? {
        guard health.rangeProxy == true, media(clip.source) != nil else { return nil }
        return try? url("video", [.init(name: "u", value: clip.source)])
    }

    func download(_ clip: Clip) async throws -> URL {
        var options: [URL] = []
        if let proxy = proxy(clip) { options.append(proxy) }
        for address in [clip.source, clip.play] {
            if let target = media(address), !options.contains(target) { options.append(target) }
        }
        for target in options {
            try Task.checkCancellation()
            var request = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData)
            request.timeoutInterval = 18
            request.setValue("https://www.douyin.com/", forHTTPHeaderField: "Referer")
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            do {
                let (temp, response) = try await URLSession.shared.download(for: request)
                defer { try? FileManager.default.removeItem(at: temp) }
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
                let file = try FileHandle(forReadingFrom: temp)
                defer { try? file.close() }
                let prefix = try file.read(upToCount: 16) ?? Data()
                let box = String(decoding: prefix.dropFirst(4).prefix(4), as: UTF8.self)
                guard ["ftyp", "moov", "free", "mdat", "wide"].contains(box) else { continue }
                let result = FileManager.default.temporaryDirectory
                    .appendingPathComponent("wf-" + UUID().uuidString + ".mp4")
                try FileManager.default.moveItem(at: temp, to: result)
                return result
            } catch { try Task.checkCancellation() }
        }
        throw RemoteFailure("视频加载失败，点按重试")
    }
}
