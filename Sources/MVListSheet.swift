import SwiftUI

/// 歌曲右侧「MV」徽标点开后的列表：一首歌可能对应多个版本（原版 / Live / 官方MV）
struct MVListSheet: View {
    let song: LXSong

    @Environment(\.dismiss) private var dismiss
    @State private var mvs: [DiscoverMV] = []
    @State private var isLoading = true
    @State private var message: String?

    var body: some View {
        NavigationView {
            Group {
                if isLoading {
                    VStack { Spacer(); ProgressView("正在查找 MV…"); Spacer() }
                } else if mvs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "video.slash")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text(message ?? "未找到该歌曲的 MV")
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
                } else {
                    List(mvs) { mv in
                        NavigationLink(destination: MVPlayerView(mv: mv)) {
                            HStack(spacing: 12) {
                                LXCachedImage(urlString: mv.imageURL,
                                              placeholder: "video",
                                              size: 56,
                                              cornerRadius: 8,
                                              maxPixel: 168)
                                    .frame(width: 56, height: 56)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(mv.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .lineLimit(1)
                                    Text("\(mv.artist) · \(MusicSources.name(mv.source))")
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                    if !mv.tag.isEmpty {
                                        Text(mv.tag)
                                            .font(.system(size: 9))
                                            .foregroundColor(.accentColor)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("MV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            let list = try await LXAPIClient.shared.getMVList(source: song.source,
                                                              songmid: song.songmid ?? "",
                                                              name: song.name,
                                                              singer: song.singer,
                                                              mvId: mvId)
            mvs = list
            if list.isEmpty { message = "该歌曲暂无 MV" }
        } catch {
            message = "MV 查找失败：\(error.localizedDescription)"
        }
    }

    private var mvId: String {
        if let v = song["mvId"] as? String { return v }
        if let v = song["mvId"] as? NSNumber { return v.stringValue }
        if let v = song["mvId"] as? Int { return String(v) }
        if let v = song["mvID"] as? String { return v }
        return ""
    }
}
