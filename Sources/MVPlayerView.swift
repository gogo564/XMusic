import SwiftUI
import AVKit
import UIKit

/// 全局屏幕方向开关：只有 MV 播放页允许横屏，其余页面锁定竖屏。
/// AppDelegate 的 application(_:supportedInterfaceOrientationsFor:) 读这个值。
enum MVOrientationLock {
    static var allowLandscape = false
}

/// 发现页 MV 播放页：走服务端 /api/music/mv/url 取直链（mp4 / m3u8）
struct MVPlayerView: View {
    let mv: DiscoverMV

    @State private var player: AVPlayer?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let player {
                MVPlayerContainer(player: player)
                    .ignoresSafeArea()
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
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(mv.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onAppear {
            MVOrientationLock.allowLandscape = true
            applyOrientation(landscape: true)
        }
        .onDisappear {
            player?.pause()
            MVOrientationLock.allowLandscape = false
            applyOrientation(landscape: false)
        }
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
            // 用 AVPlayerItem 播放，App 的 AVAudioSession 已是 playback，可与音乐播放共存
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            player = p
            p.play()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// MV 页强制横屏，退出时转回竖屏；Info.plist 已声明横屏，AppDelegate 再按需放行
    private func applyOrientation(landscape: Bool) {
        if #available(iOS 16.0, *) {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first else { return }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscapeRight : .portrait))
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        } else {
            UIDevice.current.setValue(landscape ? UIInterfaceOrientation.landscapeRight.rawValue
                                                : UIInterfaceOrientation.portrait.rawValue,
                                      forKey: "orientation")
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

/// AVPlayerViewController 包装：原生播放控件（进度条 / 倍速 / 全屏）
struct MVPlayerContainer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        controller.allowsPictureInPicturePlayback = false
        controller.updatesNowPlayingInfoCenter = false
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
    }
}
