import SwiftUI

// 汽水专栏：私人漫游 / 我喜欢 / 最近播放 / 我的歌单
// 全部复用服务端已登录的汽水账号，App 内不做汽水登录与歌曲导入。
struct SodaColumnView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case roam = "私人漫游"
        case liked = "我喜欢"
        case recent = "最近播放"
        case playlists = "我的歌单"

        var id: String { rawValue }
    }

    private enum RoamPreference: String, CaseIterable, Identifiable {
        case familiar = "熟悉"
        case new = "尝鲜"

        var id: String { rawValue }
        var apiValue: String { self == .familiar ? "familiar" : "new" }
    }

    @EnvironmentObject private var player: PlayerManager

    @State private var tab: Tab = .roam
    @State private var roamPreference: RoamPreference = .familiar

    @State private var songs: [LXSong] = []
    @State private var playlists: [SodaPlaylistItem] = []
    @State private var nextCursor = ""
    @State private var hasMore = false

    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var message: String?

    private var loadKey: String {
        tab == .roam ? "\(tab.rawValue)#\(roamPreference.rawValue)" : tab.rawValue
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            content
        }
        .navigationTitle("汽水专栏")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading)
            }
        }
        .task(id: loadKey) {
            await load()
        }
    }

    // MARK: - 顶部分区

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Tab.allCases) { item in
                    Button {
                        tab = item
                    } label: {
                        Text(item.rawValue)
                            .font(.system(size: 13, weight: tab == item ? .semibold : .regular))
                            .foregroundColor(tab == item ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(tab == item ? Color.accentColor : Color(.secondarySystemBackground))
                            .cornerRadius(16)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    // MARK: - 内容

    @ViewBuilder
    private var content: some View {
        if isLoading && songs.isEmpty && playlists.isEmpty {
            VStack { Spacer(); ProgressView("加载中…"); Spacer() }
        } else if let message, songs.isEmpty, playlists.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.system(size: 34))
                    .foregroundColor(.secondary)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await load() }
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if tab == .playlists {
            playlistGrid
        } else {
            songList
        }
    }

    private var songList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if tab == .roam {
                    Picker("漫游口味", selection: $roamPreference) {
                        ForEach(RoamPreference.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                }

                if !songs.isEmpty {
                    Button {
                        player.play(song: songs[0], in: songs, index: 0)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                            Text("播放全部（\(songs.count)）")
                        }
                        .font(.system(size: 14, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }

                ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                    SongRow(song: song, showSource: true) { s in
                        player.play(song: s, in: songs, index: idx)
                    }
                    // SongRow 依赖 List 的默认行内边距，放进 ScrollView 后会顶满屏幕，这里补上
                    .padding(.horizontal, 16)
                    Divider().padding(.leading, 76)
                }

                if songs.isEmpty && !isLoading {
                    Text(message ?? "暂无歌曲")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                }

                if hasMore {
                    loadMoreButton
                }

                Color.clear.frame(height: 120)
            }
        }
    }

    private var loadMoreButton: some View {
        Button {
            Task { await loadMore() }
        } label: {
            HStack(spacing: 6) {
                Spacer()
                if isLoadingMore {
                    ProgressView()
                } else {
                    Text("加载更多")
                }
                Spacer()
            }
            .font(.system(size: 13))
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    private var playlistGrid: some View {
        let columns = [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
        ]
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(playlists) { item in
                        NavigationLink(destination: SodaPlaylistDetailView(playlist: item)) {
                            playlistCard(item)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if playlists.isEmpty && !isLoading {
                    Text(message ?? "暂无歌单")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                }

                Color.clear.frame(height: 120)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
    }

    private func playlistCard(_ item: SodaPlaylistItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            DiscoverCover(urlString: item.imageURL, height: 150)
                .frame(maxWidth: .infinity)
                .cornerRadius(10)
                .clipped()

            Text(item.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(2)
                // 固定两行高度，避免两列卡片高低不一
                .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .topLeading)

            Text("\(item.total) 首" + (item.author.isEmpty ? "" : " · \(item.author)"))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(height: 14, alignment: .leading)
        }
    }

    // MARK: - 数据

    private func load() async {
        isLoading = true
        message = nil
        nextCursor = ""
        hasMore = false
        do {
            switch tab {
            case .roam:
                let list = try await LXAPIClient.shared.getSodaRoam(preference: roamPreference.apiValue)
                guard !Task.isCancelled else { isLoading = false; return }
                songs = list
                playlists = []
            case .liked:
                let page = try await LXAPIClient.shared.getSodaLiked()
                guard !Task.isCancelled else { isLoading = false; return }
                songs = page.songs
                nextCursor = page.nextCursor
                hasMore = page.hasMore
                playlists = []
            case .recent:
                let page = try await LXAPIClient.shared.getSodaRecent()
                guard !Task.isCancelled else { isLoading = false; return }
                songs = page.songs
                nextCursor = page.nextCursor
                hasMore = page.hasMore
                playlists = []
            case .playlists:
                let list = try await LXAPIClient.shared.getSodaPlaylists()
                guard !Task.isCancelled else { isLoading = false; return }
                playlists = list
                songs = []
            }
        } catch {
            guard !Task.isCancelled else { isLoading = false; return }
            songs = []
            playlists = []
            message = friendlyMessage(error)
        }
        isLoading = false
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        message = nil
        do {
            let page: SodaSongPage
            switch tab {
            case .liked:
                page = try await LXAPIClient.shared.getSodaLiked(cursor: nextCursor)
            case .recent:
                page = try await LXAPIClient.shared.getSodaRecent(cursor: nextCursor)
            default:
                isLoadingMore = false
                return
            }
            let existing = Set(songs.map { $0.id })
            songs.append(contentsOf: page.songs.filter { !existing.contains($0.id) })
            nextCursor = page.nextCursor
            hasMore = page.hasMore
        } catch {
            message = friendlyMessage(error)
        }
        isLoadingMore = false
    }
}

// 汽水歌单详情
struct SodaPlaylistDetailView: View {
    let playlist: SodaPlaylistItem

    @EnvironmentObject private var player: PlayerManager

    @State private var songs: [LXSong] = []
    @State private var nextCursor = ""
    @State private var hasMore = false
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    DiscoverCover(urlString: playlist.imageURL, height: 92)
                        .frame(width: 92)
                        .cornerRadius(8)
                        .clipped()

                    VStack(alignment: .leading, spacing: 6) {
                        Text(playlist.name)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(2)
                        Text("\(playlist.total) 首")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        if !playlist.author.isEmpty {
                            Text(playlist.author)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 4)

                Button {
                    playAll()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                        Text("播放全部")
                    }
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(songs.isEmpty)
            }

            if let message {
                Section {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                }
            }

            Section {
                if isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(20)
                } else if songs.isEmpty {
                    Text("暂无歌曲")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(20)
                } else {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                        SongRow(song: song, showSource: true) { s in
                            player.play(song: s, in: songs, index: idx)
                        }
                    }

                    if hasMore {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            HStack(spacing: 6) {
                                Spacer()
                                if isLoadingMore { ProgressView() } else { Text("加载更多") }
                                Spacer()
                            }
                            .font(.system(size: 13))
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 120).allowsHitTesting(false)
        }
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if songs.isEmpty {
                Task { await load() }
            }
        }
    }

    private func playAll() {
        guard !songs.isEmpty else { return }
        player.play(song: songs[0], in: songs, index: 0)
    }

    private func load() async {
        isLoading = true
        message = nil
        do {
            let page = try await LXAPIClient.shared.getSodaPlaylistSongs(id: playlist.id, ownerId: playlist.ownerId)
            guard !Task.isCancelled else { isLoading = false; return }
            songs = page.songs
            nextCursor = page.nextCursor
            hasMore = page.hasMore
        } catch {
            guard !Task.isCancelled else { isLoading = false; return }
            message = friendlyMessage(error)
        }
        isLoading = false
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        do {
            let page = try await LXAPIClient.shared.getSodaPlaylistSongs(
                id: playlist.id,
                ownerId: playlist.ownerId,
                cursor: nextCursor
            )
            let existing = Set(songs.map { $0.id })
            songs.append(contentsOf: page.songs.filter { !existing.contains($0.id) })
            nextCursor = page.nextCursor
            hasMore = page.hasMore
        } catch {
            message = friendlyMessage(error)
        }
        isLoadingMore = false
    }
}

private func friendlyMessage(_ error: Error) -> String {
    if let lx = error as? LXAPIError, case let .http(code, _) = lx, code == 401 || code == 403 {
        return "汽水未登录，请先到网页端登录汽水账号"
    }
    return error.localizedDescription
}
