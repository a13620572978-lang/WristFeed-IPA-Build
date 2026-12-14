import SwiftUI
import AVKit
import AVFoundation

@MainActor
final class Playback: ObservableObject {
    @Published private(set) var player = AVPlayer()
    @Published private(set) var ready = false
    @Published private(set) var videoSize: CGSize = .zero
    @Published private(set) var problem = ""
    @Published private(set) var phase = ""
    @Published private(set) var paused = false
    @Published private(set) var progress = 0.0
    private var blocked = false
    private var file: URL?
    private var generation = 0
    private var prepared: [String: (source: String, file: URL)] = [:]

    func discardPrepared(except keep: Set<String> = []) {
        for key in Array(prepared.keys) where !keep.contains(key) {
            if let old = prepared.removeValue(forKey: key) {
                try? FileManager.default.removeItem(at: old.file)
            }
        }
    }

    func prepare(_ clips: [Clip], via relay: Relay) async {
        guard ready, !blocked, !paused, !Task.isCancelled else { return }
        let turn = generation
        let next = clips.prefix(2)
        discardPrepared(except: Set(next.map(\.id)))
        for clip in next {
            guard generation == turn, !Task.isCancelled, !blocked, !paused else { return }
            if prepared[clip.id]?.source == clip.source { continue }
            guard player.timeControlStatus == .playing else { return }
            guard let downloaded = try? await relay.download(clip, warm: true) else { continue }
            guard generation == turn, !Task.isCancelled, !blocked, !paused else {
                try? FileManager.default.removeItem(at: downloaded)
                return
            }
            if let old = prepared.updateValue((clip.source, downloaded), forKey: clip.id) {
                try? FileManager.default.removeItem(at: old.file)
            }
        }
    }

    func toggle() {
        paused.toggle()
        update()
    }

    func suspend(_ value: Bool) {
        blocked = value
        update()
    }

    private func update() {
        if blocked || paused { player.pause() }
        else if player.currentItem != nil { player.play() }
    }

    func reset() {
        generation += 1
        player.pause()
        player.replaceCurrentItem(with: nil)
        ready = false
        progress = 0
        videoSize = .zero
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
    }

    func start(_ clip: Clip, via relay: Relay, local: Bool) async {
        reset()
        let turn = generation
        paused = false
        problem = ""
        phase = "正在缓冲"
        if let cached = prepared[clip.id], cached.source == clip.source,
           FileManager.default.fileExists(atPath: cached.file.path) {
            prepared.removeValue(forKey: clip.id)
            file = cached.file
            await run(cached.file, turn: turn)
            guard generation == turn, !Task.isCancelled else { return }
            player.pause()
            player.replaceCurrentItem(with: nil)
            try? FileManager.default.removeItem(at: cached.file)
            file = nil
            ready = false
        }
        if !local, let url = relay.stream(clip) {
            await run(url, turn: turn)
            guard generation == turn, !Task.isCancelled else { return }
            player.pause()
            player.replaceCurrentItem(with: nil)
            ready = false
        }
        phase = "正在载入视频"
        do {
            let downloaded = try await relay.download(clip)
            guard generation == turn, !Task.isCancelled else {
                try? FileManager.default.removeItem(at: downloaded)
                return
            }
            file = downloaded
            await run(downloaded, turn: turn)
            guard generation == turn, !Task.isCancelled else { return }
            throw RemoteFailure("无法播放，点按重试")
        } catch {
            guard generation == turn, !Task.isCancelled else { return }
            reset()
            problem = error.localizedDescription
        }
    }

    // Only the visible card owns a player. A stalled stream gets one file-based retry.
    private func run(_ url: URL, turn: Int) async {
        if player.status == .failed { player = AVPlayer() }
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        // Load dimensions on the playback asset without blocking the first frame.
        let measure = Task { @MainActor in
            do {
                guard let track = try await asset.loadTracks(withMediaType: .video).first else { return }
                let size = try await track.load(.naturalSize)
                let transform = (try? await track.load(.preferredTransform)) ?? .identity
                let display = CGRect(origin: .zero, size: size).applying(transform).standardized.size
                guard !Task.isCancelled, generation == turn, player.currentItem === item else { return }
                videoSize = display
            } catch {
                // Falling back to the player's original aspect fit keeps the clip playable.
            }
        }
        defer { measure.cancel() }
        item.preferredForwardBufferDuration = 2
        item.preferredPeakBitRate = 420_000
        player.automaticallyWaitsToMinimizeStalling = false
        player.replaceCurrentItem(with: item)
        update()
        var stalled = 0
        var last = -1.0
        while !Task.isCancelled, turn == generation {
            if item.status == .failed || player.status == .failed { return }
            if !blocked && !paused {
                let now = player.currentTime().seconds
                let total = item.duration.seconds
                if now.isFinite, now > 0, now != last {
                    if !ready { ready = true }
                    stalled = 0
                    if total.isFinite && total > 0 {
                        progress = min(1, now / total)
                        if total - now < 0.08 && player.timeControlStatus == .paused {
                            player.seek(to: .zero, completionHandler: { _ in })
                            player.play()
                        }
                    }
                    last = now
                } else {
                    stalled += 1
                    if ready && player.timeControlStatus == .paused && total.isFinite && total - now < 0.4 {
                        player.seek(to: .zero, completionHandler: { _ in })
                        player.play()
                        last = -1
                    }
                    if stalled % 4 == 0 && player.timeControlStatus == .paused && item.status == .readyToPlay {
                        player.play()
                    }
                    let limit = ready ? 18 : (url.isFileURL ? 30 : 28)
                    if stalled >= limit { return }
                }
            }
            try? await Task.sleep(nanoseconds: ready ? 250_000_000 : 100_000_000)
        }
    }
}
