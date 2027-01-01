import SwiftUI

/// 发现页 banner 落地页：按 targetType 拉取专辑 / 歌单曲目。
/// 也用于 QQ 专辑的「按专辑名匹配」结果页（prefilledSongs 直接给定曲目，不再请求）。
struct BannerTargetView: View {
    let banner: DiscoverBanner
    var prefilledSongs: [LXSong] = []
    var note: String? = nil

    @EnvironmentObject private var player: PlayerManager
    @State private var songs: [LXSong] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    LXCachedImage(urlString: banner.imageURL,
                                  placeholder: "square.stack",
                                  size: 84,
                                  cornerRadius: 10,
                                  maxPixel: 252)

                    VStack(alignment: .leading, spacing: 4) {
                        if !banner.tag.isEmpty {
                            Text(banner.tag)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor)
                                .cornerRadius(4)
                        }
                        Text(banner.title)
                            .font(.system(size: 15, weight: .bold))
                            .lineLimit(3)
                        if !banner.subtitle.isEmpty {
                            Text(banner.subtitle)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 0)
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

            if let note {
                Section {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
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
                    Text("暂无可播放曲目")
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
        .navigationTitle(banner.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        if !prefilledSongs.isEmpty {
            songs = prefilledSongs
            isLoading = false
            return
        }
        guard songs.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        switch banner.targetType {
        case "album":
            songs = await fetchAlbum()
            if songs.isEmpty { errorMessage = "该专辑暂无曲目（可能为付费专辑或区域限制）" }
        case "playlist", "songlist":
            songs = await fetchPlaylist()
            if songs.isEmpty { errorMessage = "该歌单暂无曲目" }
        case "song":
            if let song = banner.song {
                songs = [song]
            } else {
                errorMessage = "该推荐位缺少歌曲信息"
            }
        default:
            // 目标类型缺失/未知时按 id 依次尝试歌单、专辑，避免推荐位直接打不开
            songs = await fetchPlaylist()
            if songs.isEmpty { songs = await fetchAlbum() }
            if songs.isEmpty { errorMessage = "该推荐位暂无可播放曲目（类型：\(banner.targetType)）" }
        }
    }

    private func fetchAlbum() async -> [LXSong] {
        guard !banner.targetId.isEmpty else { return [] }
        return (try? await LXAPIClient.shared.getAlbumSongs(source: banner.source,
                                                            albumID: banner.targetId,
                                                            cover: banner.imageURL)) ?? []
    }

    private func fetchPlaylist() async -> [LXSong] {
        guard !banner.targetId.isEmpty else { return [] }
        return (try? await LXAPIClient.shared.getDiscoverPlaylistSongs(source: banner.source,
                                                                      playlistID: banner.targetId)) ?? []
    }

    private func playAll() {
        guard let first = songs.first else { return }
        player.play(song: first, in: songs, index: 0)
    }
}
