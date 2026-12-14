import SwiftUI
import AVKit
import WatchKit

let mint = Color(red: 0.32, green: 0.96, blue: 0.79)
private let ink = Color(red: 0.035, green: 0.066, blue: 0.09)

@main
struct WatchApp: App {
    var body: some Scene {
        WindowGroup { FeedView().tint(mint) }
    }
}

struct Poster: View {
    let clip: Clip
    var body: some View {
        GeometryReader { size in
            AsyncImage(url: clip.poster) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                LinearGradient(colors: [ink, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(width: size.size.width, height: size.size.height)
            .clipped()
        }
    }
}

struct FeedView: View {
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var feed = Timeline()
    @StateObject private var playback = Playback()
    @StateObject private var library = Library()
    @AppStorage("wf.localOnly") private var local = false
    @AppStorage("wf.landscape") private var landscape = false
    @AppStorage("wf.prefetch") private var prefetch = true
    @FocusState private var crownFocused: Bool
    @State private var dial = 0.0
    @State private var pager = CrownPager()
    @State private var menu = false
    @State private var fillScreen = false
    @State private var offsetY: CGFloat = 0
    @State private var moving = false
    @AppStorage("wf.learned") private var learned = false

    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.19) }

    private var canFocus: Bool { scene == .active && !menu }

    private var warmKey: String? {
        guard prefetch, canFocus, playback.ready, !playback.paused,
              let clip = feed.queue.first, let relay = feed.relay else { return nil }
        return relay.base.absoluteString + "|" + clip.source
    }

    var body: some View {
        ZStack {
            canvas
                .ignoresSafeArea()
                .allowsHitTesting(!menu)
                .accessibilityHidden(menu)
            if menu {
                Drawer(feed: feed, library: library, local: $local,
                       landscape: $landscape, prefetch: $prefetch, close: closeMenu)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .background(ink.ignoresSafeArea())
                    .transition(.move(edge: .leading))
                    .zIndex(3)
            }
        }
    }

    private var canvas: some View {
        GeometryReader { frame in
            let size = frame.size
            ZStack {
                Color.black
                if let clip = feed.current, let relay = feed.relay {
                    if offsetY != 0 {
                        let ahead = offsetY < 0
                        let neighbor = ahead ? feed.queue.first : feed.history.last
                        Group {
                            if let neighbor { oriented { Poster(clip: neighbor) } }
                            else { ProgressView().tint(mint) }
                        }
                        .frame(width: size.width, height: size.height)
                        .offset(y: offsetY + (ahead ? size.height : -size.height))
                    }
                    video(clip)
                        .frame(width: size.width, height: size.height)
                        .offset(y: offsetY)
                        .task(id: feed.revision) {
                            guard !Task.isCancelled else { return }
                            await playback.start(clip, via: relay, local: local)
                        }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "play.square.stack.fill").font(.title2).foregroundStyle(mint)
                        Text("WristFeed").font(.headline)
                        if feed.error.isEmpty { ProgressView().tint(mint) }
                        else {
                            Text(feed.error).lineLimit(3).font(.caption2).multilineTextAlignment(.center)
                            Label("点按重连", systemImage: "arrow.clockwise").font(.caption).foregroundStyle(mint)
                        }
                    }.padding(.horizontal, 12)
                }
                if feed.busy && feed.current != nil {
                    VStack {
                        Text("正在取推荐…").font(.caption2).padding(5)
                            .background(.black.opacity(0.65), in: Capsule())
                        Spacer()
                    }.padding(.top, 30)
                }
                if !feed.notice.isEmpty {
                    Text(feed.notice).font(.caption2).lineLimit(3).padding(7)
                        .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 10)
                }
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(swipe(height: size.height))
                    .gesture(videoTaps)
                    .onLongPressGesture(minimumDuration: 0.45) { openMenu() }
                    .allowsHitTesting(!menu)
                    .focusable(canFocus)
                    .focused($crownFocused)
                    .digitalCrownRotation($dial, from: -10000.0, through: 10000.0, by: 1.0,
                                          sensitivity: .medium, isContinuous: false,
                                          isHapticFeedbackEnabled: false)
                    .onChange(of: dial) { old, value in
                        guard canFocus, crownFocused, !moving, feed.canNavigate, offsetY == 0,
                              feed.current != nil else { return }
                        if let forward = pager.step(delta: value - old, at: ProcessInfo.processInfo.systemUptime) {
                            turn(forward, height: size.height)
                        }
                    }
                    .accessibilityHidden(menu)
                    .accessibilityLabel("视频，点按暂停或播放，旋转表冠换片")
                    .accessibilityAction(named: Text(fillScreen ? "显示完整画面" : "铺满屏幕")) { toggleFill() }
                    .accessibilityAction(named: Text("下一条")) { feed.next() }
                    .accessibilityAction(named: Text("上一条")) { feed.previous() }
                    .accessibilityAction(named: Text("打开菜单")) { openMenu() }
            }.frame(width: size.width, height: size.height).clipped()
        }
        .onAppear {
            playback.suspend(scene != .active || menu)
            if feed.current == nil { feed.next() }
        }
        .task(id: canFocus) {
            pager = CrownPager()
            if canFocus {
                // Wait for the drawer's scroll view to relinquish crown focus.
                try? await Task.sleep(nanoseconds: 220_000_000)
                if !Task.isCancelled { crownFocused = true }
            } else { crownFocused = false }
        }
        .task(id: canFocus) {
            if canFocus { await feed.maintainBuffer() }
        }
        .task(id: warmKey) {
            guard warmKey != nil, let relay = feed.relay else { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            let first = feed.queue.first?.id
            let needsSecond = feed.queue.count == 1
            await playback.prepare(Array(feed.queue.prefix(2)), via: relay)
            guard needsSecond else { return }
            // The second recommendation may arrive later than the first download.
            while !Task.isCancelled && feed.queue.count == 1 && feed.queue.first?.id == first {
                try? await Task.sleep(nanoseconds: 750_000_000)
            }
            if !Task.isCancelled && feed.queue.first?.id == first && feed.queue.count >= 2 {
                await playback.prepare(Array(feed.queue.prefix(2)), via: relay)
            }
        }
        .onChange(of: prefetch) { _, enabled in if !enabled { playback.discardPrepared() } }
        .onDisappear { playback.reset(); playback.discardPrepared() }
        .onChange(of: scene) { _, phase in playback.suspend(phase != .active || menu) }
        .onChange(of: menu) { _, open in playback.suspend(open || scene != .active) }
        .onChange(of: local) { _, _ in feed.revision += 1 }
    }

    private var videoTaps: some Gesture {
        TapGesture(count: 2).exclusively(before: TapGesture(count: 1))
            .onEnded { tap in
                guard !moving, !menu, scene == .active else { return }
                if feed.current == nil || !playback.problem.isEmpty {
                    feed.reload()
                    return
                }
                switch tap {
                case .first: toggleFill()
                case .second: if playback.ready { playback.toggle() }
                }
            }
    }

    private func toggleFill() {
        guard feed.current != nil, !menu, !moving else { return }
        withAnimation(motion) { fillScreen.toggle() }
        feed.hint(fillScreen ? "铺满屏幕" : "完整画面", duration: 850_000_000)
    }

    // Rotate only the picture. Controls and swipe directions stay aligned to the watch.
    private func oriented<Content: View>(fill: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        let picture = content()
        return GeometryReader { geometry in
            let size = geometry.size
            let box = ViewerLayout.playerFrame(viewport: size, video: playback.videoSize,
                                               rotated: landscape, fill: fill)
            picture
                .frame(width: box.width, height: box.height)
                .rotationEffect(.degrees(landscape ? 90 : 0))
                .position(x: size.width / 2, y: size.height / 2)
        }.clipped()
    }

    private func video(_ clip: Clip) -> some View {
        ZStack {
            oriented(fill: fillScreen) { VideoPlayer(player: playback.player) }
                .allowsHitTesting(false)
            if !playback.ready {
                oriented { Poster(clip: clip) }.overlay(Color.black.opacity(0.42))
                if playback.problem.isEmpty {
                    VStack(spacing: 4) {
                        ProgressView().tint(mint)
                        Text(playback.phase).font(.caption2)
                    }
                } else {
                    Label(playback.problem, systemImage: "arrow.clockwise").font(.caption2)
                        .padding(8).background(.black.opacity(0.8), in: Capsule()).padding(.horizontal, 8)
                }
            } else if playback.paused {
                Image(systemName: "play.fill").font(.title3).padding(12)
                    .background(.black.opacity(0.62), in: Circle())
            }
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right.2").foregroundStyle(mint)
                    Text(learned ? "推荐" : "右滑菜单").fontWeight(.semibold)
                    Spacer()
                }.font(.system(size: 11)).padding(.top, 14).padding(.leading, 19)
                    .shadow(radius: 3)
                    .opacity(landscape && !playback.paused ? 0 : 1)
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    if !landscape || playback.paused {
                        HStack(spacing: 4) {
                            Text(clip.name).font(.system(size: 12, weight: .bold)).lineLimit(1)
                            Spacer(minLength: 0)
                            if library.contains(clip, .like) { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                            if library.contains(clip, .favorite) { Image(systemName: "bookmark.fill").foregroundStyle(mint) }
                        }.font(.system(size: 11))
                        if !clip.desc.isEmpty {
                            Text(clip.desc).font(.system(size: 11)).lineLimit(2)
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                    GeometryReader { bar in
                        Capsule().fill(.white.opacity(0.24))
                        Capsule().fill(mint).frame(width: bar.size.width * CGFloat(playback.progress))
                    }.frame(height: 2).padding(.top, 4)
                }
                .padding(.horizontal, 16).padding(.bottom, landscape ? 8 : 14).padding(.top, landscape ? 4 : 18)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .top, endPoint: .bottom))
            }
            .opacity(fillScreen && !playback.paused ? 0 : 1)
            .allowsHitTesting(false)
        }
    }

    private func swipe(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                let x = value.translation.width, y = value.translation.height
                guard !moving, !menu, feed.canNavigate, feed.current != nil, !reduceMotion else { return }
                offsetY = abs(y) > abs(x) ? max(-height, min(height, y)) : 0
            }
            .onEnded { value in
                guard !moving, !menu else { return }
                let x = value.translation.width, y = value.translation.height
                if x > 30 && x > abs(y) * 1.2 { offsetY = 0; openMenu(); return }
                let distance = max(abs(y), abs(value.predictedEndTranslation.height) * 0.5)
                guard !menu, feed.canNavigate, feed.current != nil, abs(y) > abs(x) * 1.2,
                      abs(y) > 14, distance > height * 0.17 else {
                    withAnimation(motion) { offsetY = 0 }
                    return
                }
                turn(y < 0, height: height)
            }
    }

    private func turn(_ forward: Bool, height: CGFloat) {
        if forward && feed.busy { withAnimation(motion) { offsetY = 0 }; return }
        if (forward && feed.queue.isEmpty) || (!forward && feed.history.isEmpty) {
            withAnimation(motion) { offsetY = 0 }
            if forward { feed.next() } else { feed.previous() }
            return
        }
        moving = true
        withAnimation(motion, completionCriteria: .logicallyComplete) {
            offsetY = forward ? -height : height
        } completion: {
            playback.reset()
            offsetY = 0
            if forward { feed.next() } else { feed.previous() }
            moving = false
        }
    }

    private func openMenu() {
        guard !moving else { return }
        crownFocused = false
        offsetY = 0
        learned = true
        withAnimation(motion) { menu = true }
    }
    private func closeMenu() {
        withAnimation(motion) { menu = false }
    }
}
