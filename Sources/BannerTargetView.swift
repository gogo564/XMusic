import SwiftUI

/// 发现页 banner 落地页：按 targetType 拉取专辑 / 歌单曲目
struct BannerTargetView: View {
    let banner: DiscoverBanner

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
                } else {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                        SongRow(song: song, showSource: true) { s in
                            player.play(song: s, in: songs, index: idx)
                        }
                    }
                }
            }
        }
        .navigationTitle(banner.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        switch banner.targetType {
        case "album":
            songs = (try? await LXAPIClient.shared.getAlbumSongs(source: banner.source,
                                                                 albumID: banner.targetId,
                                                                 cover: banner.imageURL)) ?? []
            if songs.isEmpty { errorMessage = "该专辑暂无曲目（可能为付费专辑或区域限制）" }
        case "playlist", "songlist":
            songs = (try? await LXAPIClient.shared.getDiscoverPlaylistSongs(source: banner.source,
                                                                           playlistID: banner.targetId)) ?? []
            if songs.isEmpty { errorMessage = "该歌单暂无曲目" }
        default:
            errorMessage = "该推荐位暂不支持打开（类型：\(banner.targetType)）"
        }
    }

    private func playAll() {
        guard let first = songs.first else { return }
        player.play(song: first, in: songs, index: 0)
    }
}
