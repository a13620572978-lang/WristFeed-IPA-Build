import SwiftUI

@main
struct PhoneApp: App {
    var body: some Scene {
        WindowGroup { Home().preferredColorScheme(.dark) }
    }
}

private struct Home: View {
    @ObservedObject private var saved = ReadingList.shared
    @Environment(\.scenePhase) private var scene
    @State private var connection: Relay?
    @State private var busy = true
    private let accent = Color(red: 0.32, green: 0.96, blue: 0.79)
    private let tips = [
        ("arrow.up", "上滑", "看下一条"),
        ("arrow.down", "下滑", "回到上一条"),
        ("arrow.up.arrow.down", "转动表冠", "换片或回看"),
        ("arrow.right", "右滑或长按", "切换横竖屏、评论和收藏"),
        ("hand.tap", "轻点视频", "暂停或继续播放"),
        ("arrow.up.left.and.arrow.down.right", "双击视频", "铺满屏幕或恢复原比例"),
        ("chevron.left", "返回", "点菜单底部或横滑")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                HStack {
                    Image(systemName: "play.square.stack.fill").foregroundStyle(accent)
                    Text("WristFeed").fontWeight(.heavy)
                    Spacer()
                    Text("WATCH  /  0.6.3").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "applewatch").font(.system(size: 40, weight: .light)).foregroundStyle(accent)
                    Text("抬腕，刷一会儿。").font(.largeTitle.bold())
                    Text("在手表上打开 WristFeed 就能看。手机可以锁屏。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 10)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Circle().fill(busy ? Color.gray : connection == nil ? .orange : accent).frame(width: 9, height: 9)
                        Text(busy ? "检测中…" : connection?.network ?? "中转未连接").bold()
                        Spacer()
                        Button { Task { await probe() } } label: {
                            Label("重测", systemImage: "arrow.clockwise").font(.subheadline)
                        }.disabled(busy)
                    }
                    Text(connection?.summary ?? (busy ? "正在检查手机到中转的连接" : "请检查网络和中转服务"))
                    if let connection {
                        Text(connection.health.rangeProxy == true ? "支持分段播放" : "旧版中转 · 本地下载播放")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(19).background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 22))
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("我的片单").font(.title3.bold())
                        Spacer()
                        Text(saved.cloud).font(.caption).foregroundStyle(accent)
                    }
                    Text(saved.source + " · 最近 \(saved.videos.count) 条").font(.footnote).foregroundStyle(.secondary)
                    if saved.videos.isEmpty {
                        Text("在手表上喜欢或收藏视频，就能在这里回看。").font(.subheadline)
                    } else {
                        ForEach(saved.videos) { item in
                            if let link = item.link {
                                Link(destination: link) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(accent)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(item.title.isEmpty ? "打开视频" : item.title).lineLimit(2)
                                                .foregroundStyle(.white).multilineTextAlignment(.leading)
                                            Text("@" + item.author).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if item.liked { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                                        if item.favorite { Image(systemName: "bookmark.fill").foregroundStyle(accent) }
                                    }.padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                                }
                            }
                        }
                    }
                }
                Text("手表手势").font(.title3.bold())
                VStack(spacing: 18) {
                    ForEach(tips, id: \.0) { item in
                        HStack(spacing: 14) {
                            Image(systemName: item.0).fontWeight(.medium).frame(width: 37, height: 37)
                                .background(.white.opacity(0.08), in: Circle()).foregroundStyle(accent)
                            Text(item.1).fontWeight(.medium)
                            Spacer()
                            Text(item.2).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        }.font(.subheadline)
                    }
                }
                Divider()
                Label("同步与隐私", systemImage: "lock.fill").font(.headline)
                Text("配对手机可接收最近 100 条片单，iCloud 版还会同步片单到同一 Apple 账号。只同步视频编号、标题、作者和标记。右滑进入「播放与同步」，输入中转配对码后，新操作将同步到中转登录的抖音账号。请先核对账号，再手动同步之前的记录。")
                    .font(.subheadline).foregroundStyle(.secondary).lineSpacing(5)
            }.padding(22)
        }
        .background(LinearGradient(colors: [Color(red: 0.02, green: 0.14, blue: 0.14), .black],
                                   startPoint: .topLeading, endPoint: .center).ignoresSafeArea())
        .tint(accent)
        .task { saved.start(); await probe() }
        .onChange(of: scene) { _, phase in if phase == .active { saved.refresh() } }
        .refreshable { saved.refresh(); await probe() }
    }

    @MainActor private func probe() async {
        busy = true
        connection = await Endpoint.discover()
        busy = false
    }
}
