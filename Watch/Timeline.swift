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
    private var nextFetch = 0.0
    private var waitingForNext = false
    private var requestID = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // A single foreground worker survives page changes. Never queue overlapping requests.
    func maintainBuffer() async {
        while !Task.isCancelled {
            if current != nil, !busy, filling == nil, queue.count < 6, now >= nextFetch {
                try? await fill()
            }
            try? await Task.sleep(nanoseconds: 750_000_000)
        }
    }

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
            let started = now
            nextFetch = started + 6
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
            nextFetch = FeedPacing.nextRequest(started: started, finished: now,
                                               legacy: connection.health.rangeProxy != true,
                                               added: newItems.count)
            if !newItems.isEmpty { queue.append(contentsOf: newItems) }
        }
        filling = task
        defer { filling = nil }
        try await task.value
    }

    func next() {
        guard !busy else { return }
        if !queue.isEmpty { show(queue.removeFirst()); return }
        busy = true
        waitingForNext = true
        requestID += 1
        let ticket = requestID
        error = ""
        Task {
            defer {
                if ticket == requestID { busy = false; waitingForNext = false }
            }
            do {
                for _ in 0..<2 {
                    if filling == nil && current != nil {
                        let delay = min(5.2, max(0, nextFetch - now))
                        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    }
                    guard ticket == requestID else { return }
                    if queue.isEmpty { try await fill() }
                    guard ticket == requestID else { return }
                    if !queue.isEmpty { show(queue.removeFirst()); return }
                }
                throw RemoteFailure("暂无新视频，稍后再试")
            } catch {
                guard ticket == requestID else { return }
                self.error = error.localizedDescription
                if current != nil { hint(self.error) }
            }
        }
    }

    var canNavigate: Bool { !busy || waitingForNext }

    func previous() {
        guard canNavigate else { return }
        if waitingForNext && current != nil {
            requestID += 1
            busy = false
            waitingForNext = false
        }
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
