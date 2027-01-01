import Foundation

// MARK: - 发现页数据模型

struct DiscoverScene: Identifiable {
    let raw: [String: Any]

    init(_ dict: [String: Any]) {
        raw = dict
    }

    var id: String { discoverString(raw["id"]) }
    var name: String { raw["name"] as? String ?? "" }
    var group: String { raw["group"] as? String ?? "" }
    var imageURL: String { raw["img"] as? String ?? "" }
    var source: String { raw["source"] as? String ?? "" }
}

struct DiscoverToplist: Identifiable {
    let raw: [String: Any]

    init(_ dict: [String: Any]) {
        raw = dict
    }

    var id: String { discoverString(raw["id"]) }
    var name: String { raw["name"] as? String ?? "" }
    var imageURL: String { raw["img"] as? String ?? "" }
    var source: String { raw["source"] as? String ?? "wy" }
    var updateFrequency: String { raw["updateFrequency"] as? String ?? "" }

    /// 榜单前几首（name / singer），用于卡片预览
    var previewTracks: [(name: String, singer: String)] {
        let tracks = raw["tracks"] as? [[String: Any]] ?? []
        return tracks.prefix(3).map {
            ($0["name"] as? String ?? "", $0["singer"] as? String ?? "")
        }
    }
}

struct DiscoverBanner: Identifiable {
    let raw: [String: Any]

    init(_ dict: [String: Any]) {
        raw = dict
    }

    var id: String { discoverString(raw["id"]) }
    var title: String { raw["title"] as? String ?? "" }
    var subtitle: String { raw["subtitle"] as? String ?? "" }
    var tag: String { raw["tag"] as? String ?? "" }
    var imageURL: String { raw["img"] as? String ?? "" }
    var source: String { raw["source"] as? String ?? "" }
    var targetType: String { raw["targetType"] as? String ?? "" }
    var targetId: String { discoverString(raw["targetId"]) }
}

struct DiscoverMV: Identifiable {
    let raw: [String: Any]

    init(_ dict: [String: Any]) {
        raw = dict
    }

    var id: String { discoverString(raw["id"]) }
    var name: String { raw["name"] as? String ?? "" }
    var artist: String { raw["artist"] as? String ?? "" }
    var imageURL: String { raw["img"] as? String ?? "" }
    var source: String { raw["source"] as? String ?? "wy" }
    /// 毫秒
    var duration: Int { (raw["duration"] as? NSNumber)?.intValue ?? 0 }
    var playCount: Int { (raw["playCount"] as? NSNumber)?.intValue ?? 0 }

    var durationText: String {
        guard duration > 0 else { return "" }
        let total = duration / 1000
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var playCountText: String {
        if playCount >= 10000 { return String(format: "%.1f万", Double(playCount) / 10000) }
        return "\(playCount)"
    }
}

struct DiscoverOverview {
    let songs: [LXSong]
    let playlists: [LXOnlinePlaylist]
    let toplists: [DiscoverToplist]
    let scenes: [DiscoverScene]
    let banners: [DiscoverBanner]
    let mvs: [DiscoverMV]
}

private func discoverString(_ value: Any?) -> String {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return ""
}

// MARK: - 发现页接口

extension LXAPIClient {

    /// 服务端聚合的发现页数据：新歌、推荐歌单、榜单、场景
    func getDiscoverOverview() async throws -> DiscoverOverview {
        let cfg = AppConfigStore.shared.config
        guard let url = URL(string: cfg.normalizedBaseURL + "/api/music/discover") else {
            throw LXAPIError.invalidURL
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LXAPIError.decoding("发现页数据")
        }
        return DiscoverOverview(
            songs: (obj["songs"] as? [[String: Any]] ?? []).map(LXSong.init),
            playlists: (obj["playlists"] as? [[String: Any]] ?? []).map(LXOnlinePlaylist.init),
            toplists: (obj["toplists"] as? [[String: Any]] ?? []).map(DiscoverToplist.init),
            scenes: (obj["scenes"] as? [[String: Any]] ?? []).map(DiscoverScene.init),
            banners: (obj["banners"] as? [[String: Any]] ?? []).map(DiscoverBanner.init),
            mvs: (obj["mvs"] as? [[String: Any]] ?? []).map(DiscoverMV.init)
        )
    }

    /// MV 播放地址（返回直链 mp4 或 m3u8）
    func getMVDetail(source: String, mvId: String) async throws -> [String: Any] {
        let cfg = AppConfigStore.shared.config
        var comps = URLComponents(string: cfg.normalizedBaseURL + "/api/music/mv/url")!
        comps.queryItems = [
            URLQueryItem(name: "source", value: source),
            URLQueryItem(name: "id", value: mvId),
        ]
        guard let url = comps.url else { throw LXAPIError.invalidURL }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LXAPIError.decoding("MV 信息")
        }
        if let detail = obj["detail"] as? [String: Any] { return detail }
        // 部分版本直接返回顶层字段
        if (obj["url"] as? String)?.isEmpty == false { return obj }
        throw LXAPIError.decoding("MV 地址")
    }

    /// 场景电台（含汽水私人漫游等）歌曲列表
    func getDiscoverScene(sceneId: String, count: Int = 30, page: Int = 1) async throws -> [LXSong] {
        let cfg = AppConfigStore.shared.config
        var comps = URLComponents(string: cfg.normalizedBaseURL + "/api/music/discover/scene")!
        comps.queryItems = [
            URLQueryItem(name: "sceneId", value: sceneId),
            URLQueryItem(name: "count", value: "\(count)"),
            URLQueryItem(name: "page", value: "\(page)"),
        ]
        guard let url = comps.url else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["list"] as? [[String: Any]] else { return [] }
        return list.map(LXSong.init)
    }

    /// 发现页推荐歌单详情
    func getDiscoverPlaylistSongs(source: String, playlistID: String, page: Int = 1) async throws -> [LXSong] {
        let cfg = AppConfigStore.shared.config
        var comps = URLComponents(string: cfg.normalizedBaseURL + "/api/music/discover/playlist")!
        comps.queryItems = [
            URLQueryItem(name: "source", value: source),
            URLQueryItem(name: "id", value: playlistID),
            URLQueryItem(name: "page", value: "\(page)"),
        ]
        guard let url = comps.url else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["list"] as? [[String: Any]] else { return [] }
        return list.map(LXSong.init)
    }
}
