import SwiftUI

private enum Panel: String {
    case main = "视频菜单", comments = "评论", saved = "我的片单", settings = "播放与同步"
}

struct Drawer: View {
    @ObservedObject var feed: Timeline
    @ObservedObject var library: Library
    @Binding var local: Bool
    let close: () -> Void
    @State private var panel = Panel.main
    @ObservedObject var list = ReadingList.shared
    @State private var code = ""
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            Button(action: back) {
                HStack(spacing: 5) {
                    Image(systemName: panel == .main ? "xmark.circle.fill" : "chevron.left.circle.fill")
                        .foregroundStyle(mint)
                    Text(panel.rawValue).font(.system(size: 13, weight: .bold))
                    Spacer()
                }.padding(.leading, 14).frame(height: 36).contentShape(Rectangle())
            }.buttonStyle(.plain)
            ScrollView {
                VStack(spacing: 6) {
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
                .padding(.horizontal, 9).padding(.bottom, 20)
            }.id(panel)
        }
        .padding(.top, 7)
        .simultaneousGesture(DragGesture(minimumDistance: 22).onEnded { gesture in
            let delta = gesture.translation
            if delta.width < -32 && -delta.width > abs(delta.height) * 1.3 { back() }
        })
    }

    private func back() {
        if panel == .main { close() } else { code = ""; panel = .main }
    }

    @ViewBuilder private var actions: some View {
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
        row("播放与同步", "slider.horizontal.3") { panel = .settings }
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
        Toggle("先下载再播", isOn: $local).font(.caption2)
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
        Text("上滑下一条，下滑上一条。点按暂停，左滑关闭菜单。").font(.caption2).foregroundStyle(.secondary)
    }

    private func row(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(mint).frame(width: 18)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }.font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 11).frame(minHeight: 36)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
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
