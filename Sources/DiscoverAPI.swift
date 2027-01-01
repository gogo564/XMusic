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

    /// song 型 banner 自带完整歌曲对象（旧的 /api/music/discover 不带，只有 stream 接口才有）
    var song: LXSong? {
        guard let dict = raw["song"] as? [String: Any] else { return nil }
        return LXSong(dict)
    }

    /// url 型 banner 的落地地址（服务端字段名各版本不一致，逐个兜底）
    var linkURL: String {
        for key in ["url", "link", "jumpUrl", "targetUrl"] {
            if let s = raw[key] as? String, !s.isEmpty { return s }
        }
        if targetType == "url", targetId.hasPrefix("http") { return targetId }
        return ""
    }
}

struct DiscoverMV: Identifiable {
    let raw: [String: Any]

    init(_ dict: [String: Any]) {
        raw = dict
    }

    var id: String { discoverString(raw["id"]) }
    var name: String { raw["name"] as? String ?? "" }
    var artist: String { raw["artist"] as? String ?? "" }
    var imageURL: String {
        raw["img"] as? String ?? (raw["cover"] as? String ?? "")
    }
    var source: String { raw["source"] as? String ?? "wy" }
    var tag: String { raw["tag"] as? String ?? "" }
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

// MARK: - QQ 专辑兜底：按专辑标题静默搜索

/// 服务端 uin=0 硬编码匿名，QQ 专辑详情接口必然失败（上游返回 code=1101 需登录）。
/// 这里退一步：用专辑标题去搜索同名单曲，匹配度够高就直接播放，否则把匹配列表交给用户自己挑。
struct AlbumMatch {
    let songs: [LXSong]
    let source: String
    let albumName: String
    let artist: String
    let score: Double
}

private func discoverString(_ value: Any?) -> String {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return ""
}

private func discoverArray(_ value: Any?) -> [[String: Any]]? {
    if let arr = value as? [[String: Any]] { return arr }
    if let dict = value as? [String: Any],
       let arr = dict["list"] as? [[String: Any]] { return arr }
    return nil
}

// MARK: - 发现页接口

extension LXAPIClient {

    /// 流式发现页接口：返回 NDJSON，逐行 {"key":"banners","data":[...]}。
    /// refresh = true 即"换一批"（服务端会重新抽一批推荐位）。
    func getDiscoverStream(sections: [String],
                          refresh: Bool = false) async throws -> [String: [[String: Any]]] {
        let cfg = AppConfigStore.shared.config
        var comps = URLComponents(string: cfg.normalizedBaseURL + "/api/music/discover/stream")!
        var query: [URLQueryItem] = []
        if !sections.isEmpty {
            query.append(URLQueryItem(name: "sections", value: sections.joined(separator: ",")))
        }
        if refresh {
            query.append(URLQueryItem(name: "refresh", value: "1"))
        }
        comps.queryItems = query
        guard let url = comps.url else { throw LXAPIError.invalidURL }

        var request = URLRequest(url: url)
        request.allHTTPHeaderFields = headers(cfg)
        let (data, response) = try await URLSession.shared.data(for: request)
        try ensureOK(response)
        return parseDiscoverNDJSON(data)
    }

    /// 服务端聚合的发现页数据（老接口，stream 不可用时兜底）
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

    /// 歌曲对应的 MV 列表（mvId 优先，其次 songmid，最后才用歌名模糊匹配）
    func getMVList(source: String,
                   songmid: String = "",
                   name: String = "",
                   singer: String = "",
                   mvId: String = "") async throws -> [DiscoverMV] {
        let cfg = AppConfigStore.shared.config
        var comps = URLComponents(string: cfg.normalizedBaseURL + "/api/music/mv/list")!
        var query = [URLQueryItem(name: "source", value: source)]
        if !mvId.isEmpty { query.append(URLQueryItem(name: "mvId", value: mvId)) }
        if !songmid.isEmpty { query.append(URLQueryItem(name: "songmid", value: songmid)) }
        if !name.isEmpty { query.append(URLQueryItem(name: "name", value: name)) }
        if !singer.isEmpty { query.append(URLQueryItem(name: "singer", value: singer)) }
        comps.queryItems = query
        guard let url = comps.url else { throw LXAPIError.invalidURL }

        var request = URLRequest(url: url)
        request.allHTTPHeaderFields = headers(cfg)
        let (data, response) = try await URLSession.shared.data(for: request)
        try ensureOK(response)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = discoverArray(obj["list"] ?? obj) else { return [] }
        return list.map(DiscoverMV.init)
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

    /// 按专辑名静默搜索可播放曲目：qq 专辑详情取不到时用（tx → wy → kw 依次降级）
    func searchAlbumSongsByTitle(_ title: String, artist: String = "") async throws -> AlbumMatch? {
        let keyword = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return nil }

        for source in ["tx", "wy", "kw"] {
            let albums = (try? await searchMulti(name: keyword, source: source, type: "album", limit: 10)) ?? []
            for raw in albums.prefix(4) {
                let albumName = raw["name"] as? String ?? ""
                let albumArtist = raw["artistName"] as? String ?? (raw["artist"] as? String ?? "")
                let albumID = discoverString(raw["id"])
                guard !albumID.isEmpty else { continue }

                var score = discoverSimilarity(albumName, keyword)
                if !artist.isEmpty {
                    // 副标题未必是歌手名，歌手只做加分项，不能把专辑名匹配度拉低
                    score = max(score, score * 0.6 + discoverSimilarity(albumArtist, artist) * 0.4)
                }
                guard score >= 0.45 else { continue }

                let cover = raw["picUrl"] as? String ?? (raw["img"] as? String ?? "")
                let songs = (try? await getAlbumSongs(source: source, albumID: albumID, cover: cover)) ?? []
                guard !songs.isEmpty else { continue }
                return AlbumMatch(songs: songs,
                                  source: source,
                                  albumName: albumName.isEmpty ? keyword : albumName,
                                  artist: albumArtist,
                                  score: score)
            }
        }
        return nil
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

// MARK: - NDJSON 解析

private func parseDiscoverNDJSON(_ data: Data) -> [String: [[String: Any]]] {
    guard let text = String(data: data, encoding: .utf8) else { return [:] }
    var result: [String: [[String: Any]]] = [:]
    for line in text.split(separator: "\n") {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let lineData = trimmed.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any],
              let key = obj["key"] as? String else { continue }
        result[key] = discoverArray(obj["data"]) ?? []
    }
    return result
}

// MARK: - 字符串相似度（专辑名 / 歌手名匹配）

private func discoverNormalize(_ value: String) -> [Character] {
    // 去掉空格、标点、括号等噪声，只留中英数字，避免"《xxx》 (Deluxe)"这类差异影响匹配
    value.lowercased().unicodeScalars
        .filter { CharacterSet.alphanumerics.contains($0) || $0.value > 0x2E80 }
        .map { Character($0) }
}

private func discoverSimilarity(_ a: String, _ b: String) -> Double {
    let x = discoverNormalize(a)
    let y = discoverNormalize(b)
    guard !x.isEmpty, !y.isEmpty else { return 0 }
    if x == y { return 1 }
    let lcs = discoverLCSLength(x, y)
    return Double(lcs) / Double(max(x.count, y.count))
}

private func discoverLCSLength(_ a: [Character], _ b: [Character]) -> Int {
    guard !a.isEmpty, !b.isEmpty else { return 0 }
    var prev = Array(repeating: 0, count: b.count + 1)
    var cur = prev
    for i in 1...a.count {
        for j in 1...b.count {
            cur[j] = a[i - 1] == b[j - 1] ? prev[j - 1] + 1 : max(prev[j], cur[j - 1])
        }
        prev = cur
    }
    return prev[b.count]
}
