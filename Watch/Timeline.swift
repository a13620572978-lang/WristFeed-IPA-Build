import SwiftUI

@MainActor
final class Timeline: ObservableObject {
    @Published private(set) var relay: Relay?
    @Published private(set) var current: Clip?
    @Published private(set) var queue: [Clip] = []
    @Published private(set) var history: [Clip] = []
    @Published private(set) var busy = false
    @Published var notice = ""
    @Published var revision = 0
    @Published private(set) var error = ""
    private var message: Task<Void, Never>?
    private var filling: Task<Void, Error>?
    private var topUp: Task<Void, Never>?

    func hint(_ text: String, duration: UInt64 = 2_000_000_000) {
        message?.cancel()
        notice = text
        message = Task {
            try? await Task.sleep(nanoseconds: duration)
            if !Task.isCancelled { notice = "" }
        }
    }

    private func fill() async throws {
        if let filling {
            try await filling.value
            return
        }
        let after = queue.last?.id ?? current?.id
        let task = Task<Void, Error> {
            if relay == nil { relay = await Endpoint.discover() }
            guard let connection = relay else { throw RemoteFailure("中转未连接") }
            let batch: [Clip]
            do {
                batch = try await connection.feed(after: after)
            } catch {
                guard let other = await Endpoint.discover(excluding: connection.base) else { throw error }
                batch = try await other.feed(after: after)
                relay = other
            }
            var seen = Set(history.suffix(10).map(\.id) + queue.map(\.id))
            if let current { seen.insert(current.id) }
            let newItems = batch.filter { seen.insert($0.id).inserted }
            queue.append(contentsOf: newItems)
        }
        filling = task
        defer { filling = nil }
        try await task.value
    }

    func next() {
        guard !busy else { return }
        if !queue.isEmpty { show(queue.removeFirst()); return }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                try await fill()
                if queue.isEmpty {
                    try await Task.sleep(nanoseconds: 450_000_000)
                    try await fill()
                }
                guard !queue.isEmpty else { throw RemoteFailure("暂无新视频，稍后再试") }
                show(queue.removeFirst())
            } catch {
                self.error = error.localizedDescription
                if current != nil { hint(self.error) }
            }
        }
    }

    func previous() {
        guard !busy else { return }
        guard let prior = history.popLast() else { hint("已经是第一条"); return }
        if let current { queue.insert(current, at: 0) }
        select(prior)
    }

    private func show(_ clip: Clip) {
        if let current {
            history.append(current)
            if history.count > 24 { history.removeFirst() }
        }
        select(clip)
    }

    private func select(_ clip: Clip) {
        current = clip
        notice = ""
        error = ""
        revision += 1
        topUp?.cancel()
        if queue.count < 3 {
            topUp = Task {
                // Some legacy feeds repeat the same two clips for five seconds.
                for delay: UInt64 in [450_000_000, 4_850_000_000] {
                    try? await Task.sleep(nanoseconds: delay)
                    guard !Task.isCancelled, queue.count < 3 else { return }
                    let before = queue.count
                    try? await fill()
                    if queue.count > before { return }
                }
            }
        }
    }

    func open(_ clip: Clip) {
        guard !busy else { return }
        if current?.id == clip.id { reload(); return }
        busy = true
        Task {
            defer { busy = false }
            if relay == nil { relay = await Endpoint.discover() }
            let fresh = try? await relay?.detail(clip.id)
            queue.removeAll { $0.id == clip.id }
            show(fresh ?? clip)
        }
    }

    func reload() {
        guard !busy else { return }
        guard let current else { next(); return }
        busy = true
        Task {
            defer { busy = false }
            relay = await Endpoint.discover() ?? relay
            let fresh = try? await relay?.detail(current.id)
            select(fresh ?? current)
        }
    }
}
