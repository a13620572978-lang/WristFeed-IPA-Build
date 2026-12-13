import SwiftUI
import AVKit
import AVFoundation

@MainActor
final class Playback: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var ready = false
    @Published private(set) var problem = ""
    @Published private(set) var phase = ""
    @Published private(set) var paused = false
    @Published private(set) var progress = 0.0
    private var blocked = false
    private var file: URL?
    private var generation = 0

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
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
    }

    func start(_ clip: Clip, via relay: Relay, local: Bool) async {
        reset()
        let turn = generation
        paused = false
        problem = ""
        phase = "正在缓冲"
        if !local, let url = relay.proxy(clip) {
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
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 2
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
                    ready = true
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
                    if stalled >= (url.isFileURL ? 60 : 32) { return }
                }
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }
}
