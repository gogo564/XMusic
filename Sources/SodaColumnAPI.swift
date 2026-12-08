import Foundation

// MARK: - 汽水专栏（复用服务端已登录的汽水账号）
//
// 接口来自 lxserver v2.2.1：
//   私人漫游  /api/music/discover/scene?sceneId=__qishui_personal__&preference=familiar|new
//   我喜欢    /api/music/qishui/liked
//   最近播放  /api/music/qishui/recent
//   我的歌单  /api/music/qishui/playlists
//   歌单详情  /api/music/qishui/playlist/detail
//
// 后四个是账号级接口，需带 App 用户 token；服务端未登录汽水时返回 success:false。
// 换源交给服务端默认策略，App 侧不做 qishui 独占曲的兜底（与网页端一致）。

enum SodaColumnError: LocalizedError {
    case notLoggedIn
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: return "汽水未登录，请先到网页端登录汽水账号"
        case .server(let msg): return msg
        }
    }
}

struct SodaPlaylistItem: Identifiable {
    let raw: [String: Any]

    init(_ dict: [String: Any]) {
        raw = dict
    }

    var id: String { sodaString(raw["id"]) }
    var ownerId: String { sodaString(raw["ownerId"]) }
    var name: String { raw["name"] as? String ?? "未命名歌单" }
    var imageURL: String { raw["img"] as? String ?? "" }
    var author: String { raw["author"] as? String ?? "" }
    var total: Int {
        if let v = raw["total"] as? Int { return v }
        if let s = raw["total"] as? String { return Int(s) ?? 0 }
        return 0
    }
    var isLiked: Bool { (raw["isLiked"] as? Bool) ?? false }
    var isOwned: Bool { (raw["isOwned"] as? Bool) ?? false }
}

struct SodaSongPage {
    let songs: [LXSong]
    let nextCursor: String
    let hasMore: Bool
}

private func sodaString(_ value: Any?) -> String {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return ""
}

extension LXAPIClient {

    /// 私人漫游（preference：familiar 熟悉 / new 尝鲜）
    func getSodaRoam(preference: String, count: Int = 30) async throws -> [LXSong] {
        let obj = try await sodaGet("/api/music/discover/scene", query: [
            URLQueryItem(name: "sceneId", value: "__qishui_personal__"),
            URLQueryItem(name: "preference", value: preference),
            URLQueryItem(name: "count", value: "\(count)"),
            URLQueryItem(name: "page", value: "1"),
        ])
        let list = obj["list"] as? [[String: Any]] ?? []
        return list.map(LXSong.init)
    }

    func getSodaLiked(cursor: String = "0", count: Int = 50) async throws -> SodaSongPage {
        try await sodaSongPage("/api/music/qishui/liked", cursor: cursor, count: count)
    }

    func getSodaRecent(cursor: String = "0", count: Int = 50) async throws -> SodaSongPage {
        try await sodaSongPage("/api/music/qishui/recent", cursor: cursor, count: count)
    }

    func getSodaPlaylists() async throws -> [SodaPlaylistItem] {
        let obj = try await sodaGet("/api/music/qishui/playlists")
        return (obj["list"] as? [[String: Any]] ?? []).map(SodaPlaylistItem.init)
    }

    func getSodaPlaylistSongs(id: String, ownerId: String, cursor: String = "0", count: Int = 50) async throws -> SodaSongPage {
        try await sodaSongPage("/api/music/qishui/playlist/detail", cursor: cursor, count: count, extra: [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "ownerId", value: ownerId),
        ])
    }

    // MARK: - 内部请求

    private func sodaSongPage(_ path: String, cursor: String, count: Int, extra: [URLQueryItem] = []) async throws -> SodaSongPage {
        var query = extra
        query.append(URLQueryItem(name: "cursor", value: cursor))
        query.append(URLQueryItem(name: "count", value: "\(count)"))
        let obj = try await sodaGet(path, query: query)
        let list = obj["list"] as? [[String: Any]] ?? []
        return SodaSongPage(
            songs: list.map(LXSong.init),
            nextCursor: sodaString(obj["nextCursor"]),
            hasMore: (obj["hasMore"] as? Bool) ?? false
        )
    }

    private func sodaGet(_ path: String, query: [URLQueryItem] = []) async throws -> [String: Any] {
        try await withAuthRetry {
            let cfg = AppConfigStore.shared.config
            var comps = URLComponents(string: cfg.normalizedBaseURL + path)
            if !query.isEmpty { comps?.queryItems = query }
            guard let url = comps?.url else { throw LXAPIError.invalidURL }

            var request = URLRequest(url: url)
            request.allHTTPHeaderFields = headers(cfg)
            let (data, response) = try await URLSession.shared.data(for: request)

            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            // 401 交给 withAuthRetry 重新登录后重试
            if status == 401 { try ensureOK(response) }
            // 403：服务端没有可用的汽水账号
            if status == 403 { throw SodaColumnError.notLoggedIn }

            // 注意：未登录汽水时服务端返回的是 HTTP 500 + {success:false,message:"请先扫码登录汽水账号"}，
            // 必须先读 body 判断，直接 ensureOK 只会得到一个无意义的 HTTP 错误。
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                try ensureOK(response)
                throw LXAPIError.decoding("汽水数据")
            }
            if let ok = obj["success"] as? Bool, ok == false {
                let msg = obj["message"] as? String ?? "汽水接口返回失败"
                if msg.contains("登录") || msg.lowercased().contains("login") {
                    throw SodaColumnError.notLoggedIn
                }
                throw SodaColumnError.server(msg)
            }
            // 其他非 200 的 JSON 响应（例如网关错误）仍按 HTTP 错误处理
            try ensureOK(response)
            return obj
        }
    }
}
