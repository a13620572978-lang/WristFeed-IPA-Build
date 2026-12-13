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
    @State private var menu = false
    @State private var offsetY: CGFloat = 0
    @State private var moving = false
    @AppStorage("wf.learned") private var learned = false

    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.19) }

    var body: some View {
        GeometryReader { frame in
            let size = frame.size
            ZStack {
                Color.black
                if let clip = feed.current, let relay = feed.relay {
                    if offsetY != 0 {
                        let ahead = offsetY < 0
                        let neighbor = ahead ? feed.queue.first : feed.history.last
                        Group {
                            if let neighbor { Poster(clip: neighbor) }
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
                if feed.busy && feed.current != nil { ProgressView().tint(mint) }
                if !feed.notice.isEmpty {
                    Text(feed.notice).font(.caption2).lineLimit(3).padding(7)
                        .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 10)
                }
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(swipe(height: size.height))
                    .onTapGesture {
                        if feed.current == nil || !playback.problem.isEmpty { feed.reload() }
                        else if playback.ready { playback.toggle() }
                    }
                    .onLongPressGesture(minimumDuration: 0.45) { openMenu() }
                    .accessibilityLabel("视频，点按暂停或播放")
                    .accessibilityAction(named: Text("下一条")) { feed.next() }
                    .accessibilityAction(named: Text("上一条")) { feed.previous() }
                    .accessibilityAction(named: Text("打开菜单")) { openMenu() }
                if menu {
                    Drawer(feed: feed, library: library, local: $local, close: closeMenu)
                        .frame(width: size.width, height: size.height)
                        .background(ink)
                        .transition(.move(edge: .leading))
                        .zIndex(3)
                }
            }.frame(width: size.width, height: size.height).clipped()
        }
        .ignoresSafeArea()
        .onAppear {
            playback.suspend(scene != .active || menu)
            if feed.current == nil { feed.next() }
        }
        .onDisappear { playback.reset() }
        .onChange(of: scene) { _, phase in playback.suspend(phase != .active || menu) }
        .onChange(of: menu) { _, open in playback.suspend(open || scene != .active) }
        .onChange(of: local) { _, _ in feed.revision += 1 }
    }

    private func video(_ clip: Clip) -> some View {
        ZStack {
            VideoPlayer(player: playback.player).allowsHitTesting(false)
            if !playback.ready {
                Poster(clip: clip).overlay(Color.black.opacity(0.42))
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
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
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
                    GeometryReader { bar in
                        Capsule().fill(.white.opacity(0.24))
                        Capsule().fill(mint).frame(width: bar.size.width * CGFloat(playback.progress))
                    }.frame(height: 2).padding(.top, 4)
                }
                .padding(.horizontal, 16).padding(.bottom, 14).padding(.top, 18)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .top, endPoint: .bottom))
            }
        }
    }

    private func swipe(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                let x = value.translation.width, y = value.translation.height
                guard !moving, !menu, !feed.busy, feed.current != nil, !reduceMotion else { return }
                offsetY = abs(y) > abs(x) ? max(-height, min(height, y)) : 0
            }
            .onEnded { value in
                guard !moving, !menu else { return }
                let x = value.translation.width, y = value.translation.height
                if x > 30 && x > abs(y) * 1.2 { offsetY = 0; openMenu(); return }
                let distance = max(abs(y), abs(value.predictedEndTranslation.height) * 0.5)
                guard !menu, !feed.busy, feed.current != nil, abs(y) > abs(x) * 1.2,
                      abs(y) > 14, distance > height * 0.17 else {
                    withAnimation(motion) { offsetY = 0 }
                    return
                }
                let forward = y < 0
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
    }

    private func openMenu() {
        offsetY = 0
        learned = true
        withAnimation(motion) { menu = true }
    }
    private func closeMenu() {
        withAnimation(motion) { menu = false }
    }
}
