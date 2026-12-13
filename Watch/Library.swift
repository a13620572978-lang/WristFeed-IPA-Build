import Foundation
import Security
import SwiftUI

enum Mark: String, Codable, CaseIterable {
    case like, favorite
    var title: String { self == .like ? "喜欢" : "收藏" }
}

enum Pairing {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "WristFeed.Account", kSecAttrAccount as String: Endpoint.primary.absoluteString]
    }
    static func token() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ input: String) -> Bool {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            let result = SecItemDelete(query as CFDictionary)
            return result == errSecSuccess || result == errSecItemNotFound
        }
        guard text.count == 32, text.allSatisfy(\.isHexDigit) else { return false }
        let change = [kSecValueData as String: Data(text.lowercased().utf8)]
        let status = SecItemUpdate(query as CFDictionary, change as CFDictionary)
        if status != errSecItemNotFound { return status == errSecSuccess }
        var item = query
        item[kSecValueData as String] = change[kSecValueData as String]
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct Entry: Codable, Identifiable {
    var clip: Clip
    var id: String { clip.id }
    var active: Set<Mark> = []
    var pending: Set<Mark> = []
}

@MainActor
final class Library: ObservableObject {
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var syncing = false
    @Published var note = ""
    @Published private(set) var paired = Pairing.token() != nil
    private let key = "wf.marks.v1"
    private let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

    init() {
        ReadingList.shared.start()
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    var outstanding: Int { entries.reduce(0) { $0 + $1.pending.count } }

    func contains(_ clip: Clip, _ mark: Mark) -> Bool {
        entries.first { $0.id == clip.id }?.active.contains(mark) == true
    }

    func pair(_ value: String) -> Bool {
        guard !syncing, Pairing.save(value) else { note = "请检查 32 位配对码"; return false }
        paired = Pairing.token() != nil
        note = paired ? "已保存，点同步验证" : "仅保存在手表"
        return true
    }

    private func save() {
        entries.removeAll { $0.active.isEmpty && $0.pending.isEmpty }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func toggle(_ clip: Clip, _ mark: Mark) {
        guard !syncing else { return }
        var entry = entries.first { $0.id == clip.id } ?? Entry(clip: clip)
        entries.removeAll { $0.id == clip.id }
        entry.clip = clip
        if !entry.active.insert(mark).inserted { entry.active.remove(mark) }
        entry.pending.insert(mark)
        entries.insert(entry, at: 0)
        save()
        publish()
        sync(only: (clip.id, mark))
    }

    func publish() {
        let saved = entries.filter { !$0.active.isEmpty }.prefix(100).map { entry in
            SavedVideo(id: entry.id, title: String(entry.clip.desc.prefix(54)),
                       author: String(entry.clip.author.prefix(16)), liked: entry.active.contains(.like),
                       favorite: entry.active.contains(.favorite))
        }
        ReadingList.shared.publish(Array(saved))
    }

    func sync(only: (String, Mark)? = nil) {
        guard !syncing else { return }
        guard let token = Pairing.token() else { note = "已存本机，配对后可同步"; return }
        syncing = true
        note = "同步中…"
        Task {
            defer { syncing = false }
            do {
                for entry in entries {
                    for mark in entry.pending {
                        if let only, only.0 != entry.id || only.1 != mark { continue }
                        let enabled = entry.active.contains(mark)
                        var request = URLRequest(url: Endpoint.primary.appendingPathComponent(mark.rawValue))
                        request.httpMethod = "POST"
                        request.timeoutInterval = 15
                        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
                        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        request.httpBody = try JSONSerialization.data(withJSONObject: ["id": entry.id, "enabled": enabled] as [String: Any])
                        let (data, response) = try await session.data(for: request)
                        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                              json["ok"] as? Bool == true, json["id"] as? String == entry.id,
                              json["enabled"] as? Bool == enabled, json["action"] as? String == mark.rawValue
                        else { throw RemoteFailure("未确认，请检查配对和登录") }
                        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                            entries[index].pending.remove(mark)
                            save()
                        }
                    }
                }
                note = outstanding == 0 ? "已同步到抖音" : "还有 \(outstanding) 项待同步"
            } catch {
                note = "已存本机，抖音未确认"
            }
        }
    }
}
