import Foundation

struct RemoteFailure: LocalizedError {
    let message: String
    init(_ text: String) { message = text }
    var errorDescription: String? { message }
}

struct Relay: Equatable, Sendable {
    struct Health: Decodable, Equatable, Sendable {
        let ok: Bool
        let cookie: Int?
        let cookieValid: Bool?
        let rangeProxy: Bool?
        let feedState: String?
    }

    let base: URL
    let health: Health
    var network: String {
        if base == Endpoint.local { return "局域网" }
        return base == Endpoint.primary ? "主线路" : "备用线路"
    }
    var summary: String {
        if health.cookieValid == false { return "请更新中转登录态" }
        switch health.feedState {
        case "empty", "invalid": return "推荐流异常，请检查登录态"
        case "offline": return "上游暂时不可用"
        default: return health.cookieValid == true ? "推荐流可用" : "中转在线，登录态待验证"
        }
    }
    func url(_ path: String, _ params: [URLQueryItem] = []) throws -> URL {
        let endpoint = base.appendingPathComponent(path)
        guard !params.isEmpty else { return endpoint }
        var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        parts?.queryItems = params
        // Avoid interpreting '+' in a nested CDN signature as a space.
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        guard let result = parts?.url else { throw RemoteFailure("地址格式有误") }
        return result
    }
}

enum Endpoint {
    static let primary = URL(string: "https://feed.watchqq-nany.asia")!
    static let local = URL(string: "http://192.168.3.210:3011")!
    // Set this to an independent HTTPS relay origin before building, if available.
    static let backup: URL? = nil

    static func discover(excluding: URL? = nil) async -> Relay? {
        UserDefaults.standard.removeObject(forKey: "wfBase")
        var candidates = [primary, local]
        if let backup, backup.scheme == "https", backup.host != nil,
           backup.user == nil, backup.password == nil, !candidates.contains(backup) {
            candidates.append(backup)
        }
        return await withTaskGroup(of: Relay?.self) { group in
            for base in candidates where base != excluding {
                group.addTask {
                    if base == backup {
                        try? await Task.sleep(nanoseconds: 700_000_000)
                    }
                    guard !Task.isCancelled else { return nil }
                    var request = URLRequest(url: base.appendingPathComponent("health"),
                                             cachePolicy: .reloadIgnoringLocalCacheData)
                    request.timeoutInterval = base == local ? 0.5 : 4
                    do {
                        let (data, response) = try await URLSession.shared.data(for: request)
                        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                              http.url == request.url,
                              let status = try? JSONDecoder().decode(Relay.Health.self, from: data),
                              status.ok, status.rangeProxy == true || status.cookie != nil else { return nil }
                        return Relay(base: base, health: status)
                    } catch { return nil }
                }
            }
            var degraded: Relay?
            for await candidate in group {
                guard let candidate else { continue }
                if candidate.health.cookieValid == false || candidate.health.feedState == "offline" ||
                    candidate.health.feedState == "empty" || candidate.health.feedState == "invalid" {
                    degraded = candidate
                    continue
                }
                group.cancelAll()
                return candidate
            }
            return degraded
        }
    }
}
