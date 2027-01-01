import SwiftUI
import SafariServices

// 服务端「发现」聚合页：banner 轮播 / 汽水专栏 / 推荐歌单 / 新歌速递 / 场景电台 / 榜单速览 / MV 精选
struct DiscoverView: View {
    @EnvironmentObject private var player: PlayerManager

    @State private var songs: [LXSong] = []
    @State private var playlists: [LXOnlinePlaylist] = []
    @State private var toplists: [DiscoverToplist] = []
    @State private var scenes: [DiscoverScene] = []
    @State private var banners: [DiscoverBanner] = []
    @State private var mvs: [DiscoverMV] = []

    @State private var hasLoaded = false
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var bannerIndex = 0
    @State private var bannerPausedUntil = Date.distantPast
    @State private var isRefreshingBanners = false

    @State private var playlistOffset = 0

    @State private var safariURL: URL?

    @State private var toast: DiscoverToast?
    @State private var isMatchingAlbum = false

    @State private var pushActive = false
    @State private var pushBanner: DiscoverBanner?
    @State private var pushSongs: [LXSong] = []
    @State private var pushNote: String?

    private let bannerTimer = Timer.publish(every: 4, on: .main, in: .common).autoconnect()
    private let playlistPageSize = 8

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        ScrollView {
            if isLoading && !hasLoaded {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding(.top, 80)
            } else if let message = errorMessage, !hasLoaded {
                VStack(spacing: 12) {
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await load() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 80)
                .padding(.horizontal, 32)
            } else {
                LazyVStack(alignment: .leading, spacing: 24) {
                    sodaEntry
                    if !banners.isEmpty {
                        bannerCarousel(banners)
                    }
                    if !playableScenes(scenes).isEmpty {
                        section("场景电台") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(playableScenes(scenes).prefix(16)) { scene in
                                        NavigationLink(destination: DiscoverSceneView(scene: scene)) {
                                            VStack(alignment: .leading, spacing: 6) {
                                                // 汽水场景封面是「透明底白色线稿」，白卡片上会看不见，
                                                // 所以垫一层深色渐变
                                                ZStack {
                                                    LinearGradient(
                                                        colors: [Color(white: 0.18), Color(white: 0.42)],
                                                        startPoint: .topLeading,
                                                        endPoint: .bottomTrailing
                                                    )
                                                    LXCachedImage(urlString: scene.imageURL,
                                                                  placeholder: "music.note",
                                                                  size: 96,
                                                                  cornerRadius: 0,
                                                                  maxPixel: 288)
                                                }
                                                .frame(width: 96, height: 96)
                                                .cornerRadius(10)
                                                .clipped()

                                                Text(scene.name)
                                                    .font(.system(size: 12))
                                                    .foregroundColor(.primary)
                                                    .lineLimit(1)
                                                    .frame(width: 96, alignment: .leading)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    if !toplists.isEmpty {
                        section("排行榜") {
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(toplists.prefix(8)) { top in
                                    NavigationLink(destination: RankSongsView(rankId: top.id, rankName: top.name, source: top.source)) {
                                        toplistCard(top)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    if !songs.isEmpty {
                        section("新歌速递") {
                            VStack(spacing: 0) {
                                ForEach(Array(songs.prefix(8).enumerated()), id: \.element.id) { idx, song in
                                    SongRow(song: song, showSource: true) { s in
                                        player.play(song: s, in: Array(songs.prefix(8)), index: idx)
                                    }
                                    if idx < min(songs.count, 8) - 1 {
                                        Divider().padding(.leading, 60)
                                    }
                                }
                            }
                        }
                    }
                    if !mvs.isEmpty {
                        section("MV 精选") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(mvs.prefix(12)) { mv in
                                        NavigationLink(destination: MVPlayerView(mv: mv)) {
                                            mvCard(mv)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    if !playlists.isEmpty {
                        section("精选歌单",
                                action: playlists.count > playlistPageSize ? rotatePlaylists : nil) {
                            LazyVGrid(columns: columns, spacing: 16) {
                                ForEach(visiblePlaylists) { playlist in
                                    NavigationLink(destination: DiscoverPlaylistDetailView(playlist: playlist)) {
                                        playlistCard(playlist)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 120).allowsHitTesting(false)
        }
        .background(pushLink)
        .overlay(alignment: .top) { topOverlay }
        .sheet(isPresented: Binding(get: { safariURL != nil },
                                    set: { if !$0 { safariURL = nil } })) {
            if let url = safariURL {
                SafariView(url: url)
                    .ignoresSafeArea()
            }
        }
        .navigationTitle("发现")
        .refreshable {
            await load()
        }
        .onAppear {
            if !hasLoaded {
                Task { await load() }
            }
        }
    }

    private func section<Content: View>(_ title: String,
                                        action: (() -> Void)? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                Spacer(minLength: 0)
                if let action {
                    Button(action: action) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10, weight: .semibold))
                            Text("换一批")
                                .font(.system(size: 11))
                        }
                        .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            content()
        }
    }

    // 汽水专栏入口：我喜欢 / 最近播放 / 我的歌单
    private var sodaEntry: some View {
        NavigationLink(destination: SodaColumnView()) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                    Image(systemName: "drop.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text("汽水专栏")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                    Text("我喜欢 · 最近播放 · 我的歌单")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(0.8))
            }
            .padding(14)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.20, green: 0.52, blue: 0.95),
                             Color(red: 0.38, green: 0.80, blue: 0.92)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .cornerRadius(14)
        }
        .buttonStyle(.plain)
    }

    // 精选歌单本地翻页：服务端固定下发 36 条，换一批就是往后滚动一屏，滚到底再回到开头
    private var visiblePlaylists: [LXOnlinePlaylist] {
        guard playlists.count > playlistPageSize else { return playlists }
        let count = playlists.count
        let start = ((playlistOffset % count) + count) % count
        let rotated = Array(playlists[start...]) + Array(playlists[..<start])
        return Array(rotated.prefix(playlistPageSize))
    }

    private func rotatePlaylists() {
        playlistOffset = (playlistOffset + playlistPageSize) % max(playlists.count, 1)
    }

    private func playlistCard(_ playlist: LXOnlinePlaylist) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            DiscoverCover(urlString: playlist.imageURL, height: 150)
                .frame(maxWidth: .infinity)
                .cornerRadius(10)
                .clipped()

            Text(playlist.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(2)
                // 固定两行高度：标题行数不同会让两列卡片高度不一致，视觉上就是“对不齐”
                .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .topLeading)
            Text(MusicSources.name(playlist.source))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .frame(height: 14, alignment: .leading)
        }
    }

    private func toplistCard(_ top: DiscoverToplist) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                LXCachedImage(urlString: top.imageURL,
                              placeholder: "chart.bar",
                              size: 44,
                              cornerRadius: 6,
                              maxPixel: 132)

                VStack(alignment: .leading, spacing: 2) {
                    Text(top.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(top.updateFrequency.isEmpty ? MusicSources.name(top.source) : top.updateFrequency)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            ForEach(Array(top.previewTracks.enumerated()), id: \.offset) { i, track in
                Text("\(i + 1). \(track.name) - \(track.singer)")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    /// 服务端对 QQ 场景（source=tx）没有取曲实现，实测全部返回空列表；
    /// 先过滤掉，避免用户点进去看到空页
    private func playableScenes(_ scenes: [DiscoverScene]) -> [DiscoverScene] {
        scenes.filter { $0.source != "tx" }
    }

    // 顶部编辑推荐轮播（多平台新碟/焦点）
    private func bannerCarousel(_ banners: [DiscoverBanner]) -> some View {
        let items = Array(banners.prefix(10))
        return ZStack(alignment: .topTrailing) {
            TabView(selection: $bannerIndex) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, banner in
                    Button {
                        handleBannerTap(banner)
                    } label: {
                        bannerCard(banner)
                    }
                    .buttonStyle(.plain)
                    .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .frame(height: 182)
            .onReceive(bannerTimer) { _ in
                guard items.count > 1, Date() >= bannerPausedUntil else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    bannerIndex = (bannerIndex + 1) % items.count
                }
            }

            Button {
                Task { await refreshBanners() }
            } label: {
                HStack(spacing: 4) {
                    if isRefreshingBanners {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 12, height: 12)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    Text("换一批")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.38))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isRefreshingBanners)
            .padding(.top, 8)
            .padding(.trailing, 10)
        }
    }

    private func bannerCard(_ banner: DiscoverBanner) -> some View {
        ZStack(alignment: .bottomLeading) {
            DiscoverCover(urlString: banner.imageURL, height: 168)
                .frame(maxWidth: .infinity)
            LinearGradient(colors: [Color.black.opacity(0.0), Color.black.opacity(0.62)],
                           startPoint: .center,
                           endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                if !banner.tag.isEmpty {
                    Text(banner.tag)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.24))
                        .cornerRadius(4)
                }
                Text(banner.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !banner.subtitle.isEmpty {
                    Text(banner.subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity)
        .cornerRadius(14)
        .clipped()
    }

    private func mvCard(_ mv: DiscoverMV) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                DiscoverCover(urlString: mv.imageURL, height: 96)
                    .frame(width: 168, height: 96)
                    .cornerRadius(10)
                    .clipped()

                Image(systemName: "play.circle.fill")
                    .font(.system(size: 26))
                    .foregroundColor(.white.opacity(0.92))
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                if !mv.durationText.isEmpty {
                    Text(mv.durationText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.black.opacity(0.55))
                        .cornerRadius(3)
                        .padding(6)
                }
            }
            .frame(width: 168, height: 96)

            Text(mv.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
                .frame(width: 168, alignment: .leading)

            Text(mv.playCountText.isEmpty ? mv.artist : "\(mv.artist) · \(mv.playCountText) 次播放")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 168, alignment: .leading)
        }
    }

    // MARK: - banner 点击

    private var pushLink: some View {
        NavigationLink(isActive: $pushActive,
                       destination: BannerTargetView(banner: pushBanner ?? DiscoverBanner([:]),
                                                     prefilledSongs: pushSongs,
                                                     note: pushNote),
                       label: { EmptyView() })
    }

    @ViewBuilder
    private var topOverlay: some View {
        VStack(spacing: 8) {
            if isMatchingAlbum {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.7)
                        .frame(width: 14, height: 14)
                    Text("正在匹配专辑曲目…")
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.systemBackground))
                .clipShape(Capsule())
                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
            }
            if let toast {
                Button {
                    openToast(toast)
                } label: {
                    HStack(spacing: 6) {
                        Text(toast.message)
                            .font(.system(size: 12))
                            .foregroundColor(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if toast.match != nil {
                            Text("查看匹配结果")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.accentColor)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 6)
        .animation(.easeInOut(duration: 0.2), value: toast?.id)
    }

    private func handleBannerTap(_ banner: DiscoverBanner) {
        switch banner.targetType {
        case "song":
            if let song = banner.song {
                player.play(song: song)
            } else {
                showToast("该推荐位缺少歌曲信息，暂无法播放", match: nil, banner: banner)
            }
        case "url":
            guard let url = URL(string: banner.linkURL) else {
                showToast("该推荐位链接无效", match: nil, banner: banner)
                return
            }
            safariURL = url
        case "album":
            if banner.source == "tx" {
                // QQ 专辑详情在服务端必然失败，改为按专辑名静默搜索后直接播放
                Task { await openQQAlbum(banner) }
            } else {
                pushBannerTarget(banner)
            }
        default:
            pushBannerTarget(banner)
        }
    }

    private func pushBannerTarget(_ banner: DiscoverBanner) {
        pushBanner = banner
        pushSongs = []
        pushNote = nil
        pushActive = true
    }

    private func openQQAlbum(_ banner: DiscoverBanner) async {
        guard !isMatchingAlbum else { return }
        isMatchingAlbum = true
        let match = try? await LXAPIClient.shared.searchAlbumSongsByTitle(banner.title, artist: banner.subtitle)
        isMatchingAlbum = false
        guard let match, let first = match.songs.first else {
            showToast("QQ 专辑曲目不可获取，也没能匹配到同名单曲", match: nil, banner: banner)
            return
        }
        if match.score >= 0.55 {
            player.play(song: first, in: match.songs, index: 0)
            showToast("QQ 专辑曲目不可获取，已匹配播放：\(first.name) - \(first.singer)",
                      match: match,
                      banner: banner)
        } else {
            showToast("QQ 专辑曲目不可获取，以下为按专辑名匹配的结果", match: match, banner: banner)
        }
    }

    private func openToast(_ item: DiscoverToast) {
        guard let match = item.match else {
            toast = nil
            return
        }
        push(match: match, banner: item.banner)
        toast = nil
    }

    private func push(match: AlbumMatch, banner: DiscoverBanner?) {
        var dict: [String: Any] = [
            "id": "match-\(UUID().uuidString)",
            "title": match.albumName,
            "source": match.source,
            "tag": "匹配播放",
            "img": banner?.imageURL ?? (match.songs.first?.imageURL ?? ""),
        ]
        dict["subtitle"] = match.artist
        pushBanner = DiscoverBanner(dict)
        pushSongs = match.songs
        pushNote = "QQ 专辑曲目不可获取，以下是按专辑名匹配到的曲目"
        pushActive = true
    }

    private func showToast(_ message: String, match: AlbumMatch?, banner: DiscoverBanner?) {
        let item = DiscoverToast(message: message, match: match, banner: banner)
        toast = item
        Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if toast?.id == item.id {
                toast = nil
            }
        }
    }

    // MARK: - 数据

    private func load() async {
        if !hasLoaded { isLoading = true }
        errorMessage = nil
        do {
            let data = try await LXAPIClient.shared.getDiscoverStream(
                sections: ["banners", "playlists", "mvs", "toplists", "songs", "scenes"]
            )
            applyStream(data)
            // 老服务端没有 stream 接口时会整段返回空，退化到聚合接口
            if banners.isEmpty && playlists.isEmpty && toplists.isEmpty && songs.isEmpty && mvs.isEmpty {
                let ov = try await LXAPIClient.shared.getDiscoverOverview()
                banners = ov.banners
                playlists = ov.playlists
                toplists = ov.toplists
                scenes = ov.scenes
                songs = ov.songs
                mvs = ov.mvs
            }
            hasLoaded = true
        } catch {
            if !hasLoaded {
                errorMessage = "发现页加载失败：\(error.localizedDescription)"
            }
        }
        isLoading = false
    }

    private func applyStream(_ data: [String: [[String: Any]]]) {
        if let arr = data["banners"] {
            banners = arr.map(DiscoverBanner.init)
            // 数据变少时 selection 越界会让 TabView 停在空白页
            if bannerIndex >= max(min(banners.count, 10), 1) { bannerIndex = 0 }
        }
        if let arr = data["playlists"] { playlists = arr.map(LXOnlinePlaylist.init) }
        if let arr = data["toplists"] { toplists = arr.map(DiscoverToplist.init) }
        if let arr = data["scenes"] { scenes = arr.map(DiscoverScene.init) }
        if let arr = data["songs"] { songs = arr.map(LXSong.init) }
        if let arr = data["mvs"] { mvs = arr.map(DiscoverMV.init) }
    }

    private func refreshBanners() async {
        guard !isRefreshingBanners else { return }
        isRefreshingBanners = true
        defer { isRefreshingBanners = false }
        do {
            let data = try await LXAPIClient.shared.getDiscoverStream(sections: ["banners"], refresh: true)
            guard let arr = data["banners"], !arr.isEmpty else {
                showToast("没有拿到新的推荐位，请稍后再试", match: nil, banner: nil)
                return
            }
            banners = arr.map(DiscoverBanner.init)
            bannerIndex = 0
            // 换一批后先暂停自动翻页 8 秒，避免刚换就被翻走
            bannerPausedUntil = Date().addingTimeInterval(8)
        } catch {
            showToast("换一批失败：\(error.localizedDescription)", match: nil, banner: nil)
        }
    }
}

private struct DiscoverToast: Identifiable {
    let id = UUID()
    let message: String
    let match: AlbumMatch?
    let banner: DiscoverBanner?
}

// 发现页推荐歌单详情
struct DiscoverPlaylistDetailView: View {
    let playlist: LXOnlinePlaylist

    @EnvironmentObject private var player: PlayerManager
    @State private var songs: [LXSong] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        AsyncImage(url: URL(string: playlist.imageURL)) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            Image(systemName: "music.note.list").foregroundColor(.secondary)
                        }
                        .frame(width: 88, height: 88)
                        .cornerRadius(10)
                        .clipped()

                        VStack(alignment: .leading, spacing: 4) {
                            Text(playlist.name)
                                .font(.system(size: 16, weight: .bold))
                                .lineLimit(3)
                            if !playlist.author.isEmpty {
                                Text(playlist.author)
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                            }
                            if !playlist.playCount.isEmpty {
                                Text("播放 \(playlist.playCount)")
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    if !playlist.desc.isEmpty {
                        Text(playlist.desc)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .lineLimit(3)
                    }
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
                .padding(.vertical, 4)
            }

            if let message = errorMessage {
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
            load()
        }
    }

    private func playAll() {
        guard !songs.isEmpty else { return }
        player.play(song: songs[0], in: songs, index: 0)
    }

    private func load() {
        guard songs.isEmpty else { return }
        isLoading = true
        Task {
            do {
                let source = playlist.source
                songs = try await LXAPIClient.shared.getDiscoverPlaylistSongs(source: source, playlistID: playlist.id)
                player.silentSetPlaylist(songs)
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}

// 场景电台歌曲列表
struct DiscoverSceneView: View {
    let scene: DiscoverScene

    @EnvironmentObject private var player: PlayerManager
    @State private var songs: [LXSong] = []
    @State private var isLoading = true

    var body: some View {
        List {
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }.padding(30)
            } else if songs.isEmpty {
                Text("该场景暂无歌曲")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(30)
            } else {
                ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                    SongRow(song: song, showSource: true) { s in
                        player.play(song: s, in: songs, index: idx)
                    }
                }
            }
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 120).allowsHitTesting(false)
        }
        .navigationTitle(scene.name)
        .onAppear {
            load()
        }
    }

    private func load() {
        guard songs.isEmpty else { return }
        isLoading = true
        Task {
            do {
                songs = try await LXAPIClient.shared.getDiscoverScene(sceneId: scene.id)
                player.silentSetPlaylist(songs)
            } catch {
                songs = []
            }
            isLoading = false
        }
    }
}

// 发现页矩形封面：走项目内带内存/磁盘缓存的加载器
// （AsyncImage 无缓存、无失败重试，横滑时容易一直停在占位灰块）
struct DiscoverCover: View {
    let urlString: String
    let height: CGFloat
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        Color(.systemGray5)
                        Image(systemName: "music.note.list")
                            .font(.system(size: 28))
                            .foregroundColor(Color(.systemGray))
                    }
                }
            }
            // 显式锁死宽高，避免 scaledToFill 的图片撑宽布局、把两列挤得不对齐
            .frame(width: geo.size.width, height: height)
            .clipped()
        }
        .frame(height: height)
        .task(id: urlString) {
            image = await LXImageLoader.shared.load(urlString, maxPixel: Int(height * 3))
        }
    }
}

// banner 的 url 类型：App 内直接打开网页，不跳出到 Safari
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        return SFSafariViewController(url: url, configuration: config)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
