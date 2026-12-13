import SwiftUI

private enum Panel: String {
    case main = "视频菜单", comments = "评论", saved = "我的片单", settings = "播放与同步"
}

struct Drawer: View {
    @ObservedObject var feed: Timeline
    @ObservedObject var library: Library
    @Binding var local: Bool
    @Binding var landscape: Bool
    @Binding var prefetch: Bool
    let close: () -> Void
    @State private var panel = Panel.main
    @ObservedObject var list = ReadingList.shared
    @State private var code = ""
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 4) {
            ScrollView {
                VStack(spacing: 6) {
                    if panel != .main {
                        Text(panel.rawValue)
                            .font(.system(size: 15, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                    }
                    switch panel {
                    case .main: actions
                    case .comments:
                        if let item = feed.current, let relay = feed.relay {
                            Comments(relay: relay, id: item.id)
                        }
                    case .saved: saved
                    case .settings: settings
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .frame(maxWidth: .infinity)
            }
            .id(panel)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .clipped()
            .simultaneousGesture(DragGesture(minimumDistance: 18).onEnded { gesture in
                if ViewerLayout.shouldReturn(gesture.translation) { back() }
            })

            // Keep the entire button outside the scroll view and its drag recognizer.
            Button(action: back) {
                HStack(spacing: 7) {
                    Image(systemName: panel == .main ? "play.rectangle.fill" : "chevron.left")
                    Text(panel == .main ? "返回视频" : "返回菜单")
                        .lineLimit(1).minimumScaleFactor(0.82)
                }
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(mint)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(mint.opacity(0.17), in: Capsule())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 9)
            .padding(.bottom, 5)
            .layoutPriority(1)
        }
        .accessibilityAction(.escape) { back() }
    }

    private func back() {
        if panel == .main { close() } else { code = ""; panel = .main }
    }

    @ViewBuilder private var actions: some View {
        row("播放与同步", "slider.horizontal.3", prominent: true) { panel = .settings }
        row(landscape ? "切回竖屏" : "切换横屏",
            landscape ? "rectangle.portrait" : "rectangle", toggle: true) {
            landscape.toggle()
            close()
        }
        if let clip = feed.current {
            HStack(spacing: 6) {
                ForEach(Mark.allCases, id: \.self) { mark in
                    let on = library.contains(clip, mark)
                    let symbol = mark == .like ? "heart" : "bookmark"
                    Button { library.toggle(clip, mark) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: symbol + (on ? ".fill" : ""))
                                .foregroundStyle(mark == .like ? Color.pink : mint)
                            Text((on ? "已" : "") + mark.title).font(.system(size: 11, weight: .medium))
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
                    }.buttonStyle(.plain).disabled(library.syncing)
                }
            }
            if !library.note.isEmpty { Text(library.note).font(.caption2).foregroundStyle(mint) }
            row("评论", "text.bubble.fill") { panel = .comments }
        }
        row("我的片单", "rectangle.stack.fill") { panel = .saved }
        row("刷新地址", "arrow.clockwise") { feed.reload(); close() }.disabled(feed.busy)
        if let clip = feed.current {
            Text(clip.desc).font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var saved: some View {
        let items = library.entries.filter { !$0.active.isEmpty }
        if items.isEmpty { Text("喜欢或收藏的视频会出现在这里").font(.caption) }
        ForEach(items) { entry in
            Button {
                feed.open(entry.clip)
                close()
            } label: {
                HStack {
                    Poster(clip: entry.clip).frame(width: 31, height: 40).clipShape(RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.clip.desc.isEmpty ? entry.clip.name : entry.clip.desc).lineLimit(2)
                        Text(Mark.allCases.filter { entry.active.contains($0) }.map(\.title).joined(separator: " · "))
                            .foregroundStyle(mint)
                    }.font(.caption2)
                    Spacer(minLength: 0)
                }.padding(5).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).disabled(feed.busy)
        }
    }

    @ViewBuilder private var settings: some View {
        if let relay = feed.relay {
            Text(relay.network + " · " + relay.summary).font(.caption2).foregroundStyle(mint)
        }
        Toggle("预载下一条", isOn: $prefetch).font(.system(size: 14)).frame(minHeight: 48)
        Text("低数据模式和按流量计费的网络会跳过预载").font(.caption2).foregroundStyle(.secondary)
        Toggle("先下载再播", isOn: $local).font(.system(size: 14)).frame(minHeight: 48)
        Text("播放黑屏时可开启").font(.caption2).foregroundStyle(.secondary)
        Divider()
        Text(list.cloud + " · " + list.source).font(.caption2)
        Button("重发片单到手机") { library.publish() }.font(.caption2)
        Divider()
        Text(library.paired ? "同步到中转登录的抖音账号" : "尚未配对，仅存本机").font(.caption2)
        if !library.note.isEmpty { Text(library.note).font(.caption2).foregroundStyle(mint) }
        if library.outstanding > 0 {
            Button("同步 \(library.outstanding) 项") { confirm = true }
                .disabled(!library.paired || library.syncing)
                .confirmationDialog("将待处理的喜欢、收藏及取消操作同步到中转账号？", isPresented: $confirm) {
                    Button("确认同步") { library.sync() }
                }
        }
        SecureField("32 位配对码", text: $code).font(.caption2)
        Button("保存配对码") { if library.pair(code) { code = "" } }
            .disabled(code.isEmpty || library.syncing)
        if library.paired {
            Button("解除配对", role: .destructive) { _ = library.pair(""); code = "" }
                .disabled(library.syncing)
        }
        Text("转动表冠换片，反向转动回看。双击画面可铺满屏幕，再双击恢复。菜单内左右横滑可返回。").font(.caption2).foregroundStyle(.secondary)
    }

    private func row(_ title: String, _ symbol: String, prominent: Bool = false,
                     toggle: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(mint).frame(width: 18)
                Text(title).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if !toggle { Image(systemName: "chevron.right").foregroundStyle(.secondary) }
            }
            .font(.system(size: prominent ? 16 : 15, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: prominent ? 54 : 48)
            .background(prominent ? mint.opacity(0.18) : Color.white.opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 15))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

private struct Comments: View {
    let relay: Relay
    let id: String
    @State private var rows: [CommentPage.Row] = []
    @State private var cursor = 0
    @State private var more = true
    @State private var busy = false
    @State private var issue = ""
    @State private var request = 0

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.nickname).foregroundStyle(mint).fontWeight(.semibold)
                    Text(row.text).fixedSize(horizontal: false, vertical: true)
                }.font(.caption2)
                Divider()
            }
            if busy { ProgressView() }
            else if !issue.isEmpty {
                Text(issue).font(.caption2)
                Button("重试") { request += 1 }
            } else if more { Button("加载更多") { request += 1 } }
            else { Text(rows.isEmpty ? "还没有评论" : "已经到底了").font(.caption2).foregroundStyle(.secondary) }
        }
        .task(id: request) {
            busy = true
            issue = ""
            defer { busy = false }
            do {
                let page = try await relay.comments(id, cursor: cursor)
                try Task.checkCancellation()
                rows.append(contentsOf: page.rows)
                more = page.hasMore && page.next > cursor && !page.rows.isEmpty
                cursor = page.next
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
}
