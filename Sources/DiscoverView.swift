import SwiftUI

// 服务端「发现」聚合页：推荐歌单 / 新歌速递 / 场景电台 / 榜单速览
struct DiscoverView: View {
    @EnvironmentObject private var player: PlayerManager

    @State private var overview: DiscoverOverview?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var bannerIndex = 0

    private let bannerTimer = Timer.publish(every: 4, on: .main, in: .common).autoconnect()

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        ScrollView {
            if overview == nil && isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding(.top, 80)
            } else if let message = errorMessage, overview == nil {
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
            } else if let ov = overview {
                LazyVStack(alignment: .leading, spacing: 24) {
                    sodaEntry
                    if !ov.banners.isEmpty {
                        bannerCarousel(ov.banners)
                    }
                    if !playableScenes(ov.scenes).isEmpty {
                        section("场景电台") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(playableScenes(ov.scenes).prefix(16)) { scene in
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
                    if !ov.toplists.isEmpty {
                        section("排行榜") {
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(ov.toplists.prefix(8)) { top in
                                    NavigationLink(destination: RankSongsView(rankId: top.id, rankName: top.name, source: top.source)) {
                                        toplistCard(top)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    if !ov.songs.isEmpty {
                        section("新歌速递") {
                            VStack(spacing: 0) {
                                ForEach(Array(ov.songs.prefix(8).enumerated()), id: \.element.id) { idx, song in
                                    SongRow(song: song, showSource: true) { s in
                                        player.play(song: s, in: Array(ov.songs.prefix(8)), index: idx)
                                    }
                                    if idx < min(ov.songs.count, 8) - 1 {
                                        Divider().padding(.leading, 60)
                                    }
                                }
                            }
                        }
                    }
                    if !ov.mvs.isEmpty {
                        section("MV 精选") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(ov.mvs.prefix(12)) { mv in
                                        NavigationLink(destination: MVPlayerView(mv: mv)) {
                                            mvCard(mv)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    if !ov.playlists.isEmpty {
                        section("精选歌单") {
                            LazyVGrid(columns: columns, spacing: 16) {
                                ForEach(ov.playlists.prefix(8)) { playlist in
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
        .navigationTitle("发现")
        .refreshable {
            await load()
        }
        .onAppear {
            if overview == nil {
                Task { await load() }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
            content()
        }
    }

    // 汽水专栏入口：私人漫游 / 我喜欢 / 最近播放 / 我的歌单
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
                    Text("私人漫游 · 我喜欢 · 最近播放 · 我的歌单")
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
        return TabView(selection: $bannerIndex) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, banner in
                NavigationLink(destination: BannerTargetView(banner: banner)) {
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
                .buttonStyle(.plain)
                .tag(idx)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .frame(height: 182)
        .onReceive(bannerTimer) { _ in
            guard items.count > 1 else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                bannerIndex = (bannerIndex + 1) % items.count
            }
        }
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

    private func load() async {
        if overview == nil { isLoading = true }
        errorMessage = nil
        do {
            overview = try await LXAPIClient.shared.getDiscoverOverview()
        } catch {
            if overview == nil {
                errorMessage = "发现页加载失败：\(error.localizedDescription)"
            }
        }
        isLoading = false
    }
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
