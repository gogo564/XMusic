import SwiftUI
import AVKit

/// 发现页 MV 播放页：走服务端 /api/music/mv/url 取直链（mp4 / m3u8）
struct MVPlayerView: View {
    let mv: DiscoverMV

    @State private var player: AVPlayer?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea(edges: .bottom)
            } else if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在加载 MV…")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary)
                    Text(errorMessage ?? "MV 加载失败")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button("重试") {
                        Task { await load() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(mv.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear { player?.pause() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let detail = try await LXAPIClient.shared.getMVDetail(source: mv.source, mvId: mv.id)
            guard var urlString = detail["url"] as? String, !urlString.isEmpty else {
                errorMessage = "该 MV 暂无可播放地址"
                return
            }
            // 咪咕等平台返回 m3u8，走服务端代理绕开跨域限制
            if urlString.contains(".m3u8") {
                let cfg = AppConfigStore.shared.config
                if let encoded = urlString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
                    urlString = cfg.normalizedBaseURL + "/api/music/mv/proxy?url=" + encoded
                }
            }
            guard let url = URL(string: urlString) else {
                errorMessage = "MV 地址无效"
                return
            }
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            player = p
            p.play()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
