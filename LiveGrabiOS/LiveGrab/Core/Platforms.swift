import Foundation

// MARK: - 小工具

private func anyDict(_ value: Any?) -> [String: Any] { (value as? [String: Any]) ?? [:] }
private func anyArray(_ value: Any?) -> [Any] { (value as? [Any]) ?? [] }
private func str(_ value: Any?) -> String {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return ""
}
private func int(_ value: Any?) -> Int {
    if let n = value as? NSNumber { return n.intValue }
    if let s = value as? String { return Int(s) ?? 0 }
    return 0
}
private func int64(_ value: Any?) -> Int64 {
    if let n = value as? NSNumber { return n.int64Value }
    if let s = value as? String { return Int64(s) ?? 0 }
    return 0
}
private func double(_ value: Any?) -> Double {
    if let n = value as? NSNumber { return n.doubleValue }
    if let s = value as? String { return Double(s) ?? 0 }
    return 0
}

// MARK: - 哔哩哔哩

public enum BiliApi {
    public static let referer = "https://www.bilibili.com/"
    public static let liveReferer = "https://live.bilibili.com/"

    public static func headers(cookie: String, referer: String = BiliApi.referer) -> [String: String] {
        var map = ["Referer": referer, "Accept": "application/json, text/plain, */*"]
        if !cookie.isEmpty { map["Cookie"] = cookie }
        return map
    }

    public struct VideoInfo {
        public var bvid: String
        public var aid: Int64
        public var cid: Int64
        public var title: String
        public var pic: String
        public var duration: Double
        public var author: String
        public var pages: [VideoPage]
    }

    public struct DashStream {
        public var id: Int
        public var url: String
        public var backup: [String]
        public var bandwidth: Int64
        public var width: Int
        public var height: Int
        public var codecs: String
        public var mime: String
    }

    public struct PlayInfo {
        public var quality: Int
        public var acceptQn: [Int]
        public var acceptDesc: [String]
        public var videos: [DashStream]
        public var audios: [DashStream]
        public var durl: [String]
    }

    public struct LiveStatus {
        public var live: Bool
        public var title: String
        public var author: String
        public var cover: String
        public var online: Int64
        public var roomID: String
    }

    public static func videoInfo(bvid: String, cookie: String) async throws -> VideoInfo {
        let url = "https://api.bilibili.com/x/web-interface/view?bvid=\(bvid)"
        let root = try await Http.json(url, headers: headers(cookie: cookie))
        let code = int(root["code"])
        if code != 0 { throw SourceError(biliError(code, str(root["message"]))) }
        let data = anyDict(root["data"])
        var pages: [VideoPage] = []
        for page in anyArray(data["pages"]) {
            let item = anyDict(page)
            pages.append(
                VideoPage(
                    index: int(item["page"]),
                    cid: int64(item["cid"]),
                    title: str(item["part"]),
                    duration: double(item["duration"])
                )
            )
        }
        return VideoInfo(
            bvid: str(data["bvid"]).isEmpty ? bvid : str(data["bvid"]),
            aid: int64(data["aid"]),
            cid: int64(data["cid"]),
            title: str(data["title"]),
            pic: str(data["pic"]),
            duration: double(data["duration"]),
            author: str(anyDict(data["owner"])["name"]),
            pages: pages
        )
    }

    public static func playInfo(bvid: String, cid: Int64, cookie: String) async throws -> PlayInfo {
        let url = "https://api.bilibili.com/x/player/playurl?bvid=\(bvid)&cid=\(cid)&qn=127&fnval=4048&fnver=0&fourk=1&platform=pc&high_quality=1"
        let root = try await Http.json(url, headers: headers(cookie: cookie))
        let code = int(root["code"])
        if code != 0 { throw SourceError(biliError(code, str(root["message"]))) }
        let data = anyDict(root["data"])
        var acceptQn: [Int] = []
        var acceptDesc: [String] = []
        for value in anyArray(data["accept_quality"]) { acceptQn.append(int(value)) }
        for value in anyArray(data["accept_description"]) { acceptDesc.append(str(value)) }

        var videos: [DashStream] = []
        var audios: [DashStream] = []
        let dash = anyDict(data["dash"])
        for value in anyArray(dash["video"]) {
            let item = anyDict(value)
            let base = str(item["baseUrl"]).isEmpty ? str(item["base_url"]) : str(item["baseUrl"])
            if base.isEmpty { continue }
            var backup: [String] = []
            for b in anyArray(item["backupUrl"]).isEmpty ? anyArray(item["backup_url"]) : anyArray(item["backupUrl"]) {
                let value = str(b)
                if !value.isEmpty { backup.append(value) }
            }
            videos.append(
                DashStream(
                    id: int(item["id"]),
                    url: base,
                    backup: backup,
                    bandwidth: int64(item["bandwidth"]),
                    width: int(item["width"]),
                    height: int(item["height"]),
                    codecs: str(item["codecs"]),
                    mime: str(item["mimeType"])
                )
            )
        }
        for value in anyArray(dash["audio"]) {
            let item = anyDict(value)
            let base = str(item["baseUrl"]).isEmpty ? str(item["base_url"]) : str(item["baseUrl"])
            if base.isEmpty { continue }
            audios.append(
                DashStream(
                    id: int(item["id"]),
                    url: base,
                    backup: [],
                    bandwidth: int64(item["bandwidth"]),
                    width: 0,
                    height: 0,
                    codecs: str(item["codecs"]),
                    mime: str(item["mimeType"])
                )
            )
        }
        var durl: [String] = []
        for value in anyArray(data["durl"]) {
            let url = str(anyDict(value)["url"])
            if !url.isEmpty { durl.append(url) }
        }
        return PlayInfo(
            quality: int(data["quality"]),
            acceptQn: acceptQn,
            acceptDesc: acceptDesc,
            videos: videos,
            audios: audios,
            durl: durl
        )
    }

    public static func liveStatus(roomID: String, cookie: String) async throws -> LiveStatus {
        let url = "https://api.live.bilibili.com/room/v1/Room/get_info?room_id=\(roomID)"
        let root = try await Http.json(url, headers: headers(cookie: cookie, referer: liveReferer))
        let code = int(root["code"])
        if code != 0 { throw SourceError("B站直播状态接口返回 \(code)") }
        let data = anyDict(root["data"])
        return LiveStatus(
            live: int(data["live_status"]) == 1,
            title: str(data["title"]),
            author: str(data["uname"]),
            cover: str(data["user_cover"]).isEmpty ? str(data["keyframe"]) : str(data["user_cover"]),
            online: int64(data["online"]),
            roomID: str(data["room_id"])
        )
    }

    public static func liveQualities(roomID: String, cookie: String) async -> [LiveQuality] {
        guard let (formats, accepted) = try? await roomPlayInfo(roomID: roomID, cookie: cookie, qn: 10000) else {
            return defaultLiveQualities()
        }
        var result: [LiveQuality] = []
        for qn in accepted {
            let label = liveQnLabel(qn)
            let height = qn >= 10000 ? 1080 : (qn >= 250 ? 720 : (qn >= 150 ? 480 : 360))
            if !result.contains(where: { $0.label == label }) {
                result.append(LiveQuality(id: "qn\(qn)", label: label, height: height))
            }
        }
        if result.isEmpty {
            result = formats.isEmpty ? defaultLiveQualities() : defaultLiveQualities()
        }
        return result.sorted { $0.height > $1.height }
    }

    public static func defaultLiveQualities() -> [LiveQuality] {
        [
            LiveQuality(id: "qn10000", label: "原画", height: 1080),
            LiveQuality(id: "qn400", label: "蓝光", height: 1080),
            LiveQuality(id: "qn250", label: "超清", height: 720),
            LiveQuality(id: "qn150", label: "高清", height: 480),
            LiveQuality(id: "qn80", label: "流畅", height: 360)
        ]
    }

    public struct LiveStream {
        public var url: String
        public var mode: String   // hls / flv
    }

    private struct LiveFormat {
        var protocolName: String
        var formatName: String
        var url: String?
    }

    public static func liveStream(roomID: String, qualityID: String, cookie: String) async throws -> LiveStream {
        let qn = Int(qualityID.replacingOccurrences(of: "qn", with: "")) ?? 10000
        let (formats, _) = try await roomPlayInfo(roomID: roomID, cookie: cookie, qn: qn)
        for preferred in ["ts", "fmp4", "flv"] {
            if let match = formats.first(where: { $0.formatName == preferred }), let url = match.url {
                return LiveStream(url: url, mode: preferred == "flv" ? "flv" : "hls")
            }
        }
        throw SourceError("这个直播间没有返回可用的直播流。")
    }

    private static func roomPlayInfo(
        roomID: String,
        cookie: String,
        qn: Int
    ) async throws -> ([LiveFormat], [Int]) {
        let url = "https://api.live.bilibili.com/xlive/web-room/v2/index/getRoomPlayInfo?room_id=\(roomID)&protocol=0,1&format=0,1,2&codec=0&qn=\(qn)&platform=web&ptype=8&dolby=5&panorama=1"
        let root = try await Http.json(url, headers: headers(cookie: cookie, referer: "\(liveReferer)\(roomID)"))
        let code = int(root["code"])
        if code != 0 { throw SourceError("获取直播间信息失败（\(code)）") }
        let data = anyDict(root["data"])
        guard let playurlInfo = data["playurl_info"] as? [String: Any],
              let playurl = playurlInfo["playurl"] as? [String: Any] else {
            throw SourceError("这个直播间当前没有直播流。")
        }
        var formats: [LiveFormat] = []
        var accepted: [Int] = []
        for streamValue in anyArray(playurl["stream"]) {
            let stream = anyDict(streamValue)
            let protocolName = str(stream["protocol_name"])
            for formatValue in anyArray(stream["format"]) {
                let format = anyDict(formatValue)
                let formatName = str(format["format_name"])
                let masterURL = str(format["master_url"])
                for codecValue in anyArray(format["codec"]) {
                    let codec = anyDict(codecValue)
                    if accepted.isEmpty {
                        for qnValue in anyArray(codec["accept_qn"]) { accepted.append(int(qnValue)) }
                    }
                    var resolved: String?
                    if let first = anyArray(codec["url_info"]).first {
                        let info = anyDict(first)
                        let host = str(info["host"])
                        let base = str(codec["base_url"])
                        let extra = str(info["extra"])
                        if !host.isEmpty && !base.isEmpty { resolved = host + base + extra }
                    }
                    if resolved == nil && !masterURL.isEmpty { resolved = masterURL }
                    if let url = resolved {
                        formats.append(LiveFormat(protocolName: protocolName, formatName: formatName, url: url))
                    }
                }
            }
        }
        let ordered = formats.sorted { lhs, rhs in
            func rank(_ name: String) -> Int {
                switch name {
                case "ts": return 0
                case "fmp4": return 1
                default: return 2
                }
            }
            return rank(lhs.formatName) < rank(rhs.formatName)
        }
        return (ordered, accepted)
    }

    public static func biliError(_ code: Int, _ message: String) -> String {
        switch code {
        case -404: return "B站返回：这个视频不存在或已被删除。"
        case -403: return "B站返回：没有权限访问这个视频。"
        case -352: return "B站风控拦截（-352），请在设置里粘贴登录后的 Cookie 再试一次。"
        case 87007, 87008: return "B站返回：该视频需要大会员。"
        case -10403: return "B站返回：地区限制。"
        default: return "B站接口返回 \(code)：\(message)"
        }
    }
}

// MARK: - 抖音

public enum DouyinApi {
    public static func headers(cookie: String = "") -> [String: String] {
        var map = [
            "Referer": "https://www.douyin.com/",
            "Accept": "text/html,application/json,application/xhtml+xml,*/*;q=0.8"
        ]
        if !cookie.isEmpty { map["Cookie"] = cookie }
        return map
    }

    public struct DouyinVideo {
        public var awemeID: String
        public var title: String
        public var author: String
        public var cover: String
        public var duration: Double
        public var playURL: String
        public var bitRates: [(height: Int, url: String)]
    }

    public struct DouyinLive {
        public var live: Bool
        public var title: String
        public var author: String
        public var cover: String
        public var roomID: String
        public var qualities: [LiveQuality]
        public var streams: [String: (flv: String, hls: String)]
    }

    public static func video(awemeID: String, cookie: String = "") async throws -> DouyinVideo {
        var errors: [String] = []
        var pageData: [String: Any]?
        for template in ["https://www.iesdouyin.com/share/video/%@/", "https://www.douyin.com/share/video/%@/"] {
            let url = String(format: template, awemeID)
            do {
                let html = try await Http.text(url, headers: headers(cookie: cookie), mobile: true, retries: 2)
                guard let router = extractRouterData(html) else {
                    errors.append("页面中没有找到作品数据")
                    continue
                }
                let loader = anyDict(router["loaderData"])
                if let candidate = loader["video_(id)/page"] as? [String: Any] ?? loader["video_layout"] as? [String: Any] {
                    pageData = candidate
                    break
                }
                errors.append("页面结构变化")
            } catch {
                errors.append(error.localizedDescription)
            }
        }
        guard let page = pageData else {
            throw SourceError("抖音视频解析失败（\(errors.first ?? "未知原因")）。")
        }
        let videoInfo = anyDict(page["videoInfoRes"])
        let items = anyArray(videoInfo["item_list"])
        guard let first = items.first else {
            throw SourceError("这个抖音作品当前不可访问（可能已删除、仅粉丝可见或需要登录）。")
        }
        let item = anyDict(first)
        let video = anyDict(item["video"])
        var base = firstURL(anyDict(video["play_addr"]))
        if base.isEmpty {
            throw SourceError("这是抖音图文作品，没有可下载的视频或音频。")
        }
        base = stripWatermark(base)
        var bitRates: [(Int, String)] = []
        for value in anyArray(video["bit_rate"]) {
            let entry = anyDict(value)
            let height = int(entry["height"])
            let url = firstURL(anyDict(entry["play_addr"]))
            if !url.isEmpty { bitRates.append((height > 0 ? height : 720, stripWatermark(url))) }
        }
        let durationMs = double(video["duration"])
        return DouyinVideo(
            awemeID: awemeID,
            title: str(item["desc"]).trimmingCharacters(in: .whitespaces).isEmpty
                ? "抖音视频 \(awemeID)"
                : str(item["desc"]).trimmingCharacters(in: .whitespaces),
            author: str(anyDict(item["author"])["nickname"]),
            cover: firstURL(anyDict(video["cover"])).isEmpty
                ? firstURL(anyDict(video["origin_cover"]))
                : firstURL(anyDict(video["cover"])),
            duration: durationMs > 0 ? durationMs / 1000 : 0,
            playURL: base,
            bitRates: bitRates
        )
    }

    public static func withRatio(_ url: String, ratio: String) -> String {
        if let regex = try? NSRegularExpression(pattern: #"([?&])ratio=[^&]*"#),
           let match = regex.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)),
           let range = Range(match.range, in: url) {
            var result = url
            result.replaceSubrange(range, with: "ratio=\(ratio)")
            return result
        }
        return url + (url.contains("?") ? "&" : "?") + "ratio=" + ratio
    }

    private static func stripWatermark(_ url: String) -> String {
        url.replacingOccurrences(of: "/playwm/", with: "/play/")
            .replacingOccurrences(of: "/playwm?", with: "/play?")
    }

    private static func firstURL(_ mapping: [String: Any]) -> String {
        for key in ["url_list", "urlList"] {
            for value in anyArray(mapping[key]) {
                let url = str(value)
                if url.hasPrefix("http") { return url }
            }
        }
        return ""
    }

    /// 从 HTML 里抠出 `_ROUTER_DATA` 的 JSON 对象
    public static func extractRouterData(_ html: String) -> [String: Any]? {
        guard let marker = html.range(of: "_ROUTER_DATA") else { return nil }
        let afterMarker = html[marker.upperBound...]
        guard let equals = afterMarker.firstIndex(of: "=") else { return nil }
        let afterEquals = html[equals...]
        guard let start = afterEquals.firstIndex(of: "{") else { return nil }
        guard let raw = extractBalancedObject(html, startIndex: start) else { return nil }
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }

    public static func extractBalancedObject(_ text: String, startIndex: String.Index) -> String? {
        guard startIndex < text.endIndex, text[startIndex] == "{" else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = startIndex
        while index < text.endIndex {
            let char = text[index]
            if inString {
                if escaped { escaped = false }
                else if char == "\\" { escaped = true }
                else if char == "\"" { inString = false }
            } else {
                if char == "\"" { inString = true }
                else if char == "{" { depth += 1 }
                else if char == "}" {
                    depth -= 1
                    if depth == 0 { return String(text[startIndex...index]) }
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    // MARK: 直播

    public static func live(webRid: String, cookie: String = "") async throws -> DouyinLive {
        // 先试 webcast 接口，失败改页面解析
        if let result = try? await liveViaApi(webRid: webRid, cookie: cookie) {
            return result
        }
        return try await liveViaPage(webRid: webRid, cookie: cookie)
    }

    private static func liveViaApi(webRid: String, cookie: String) async throws -> DouyinLive {
        let merged = mergeCookie(cookie, try? await ensureCookie(webRid))
        let query = "aid=6383&app_name=douyin_web&live_id=1&device_platform=web&language=zh-CN"
            + "&browser_language=zh-CN&browser_platform=Win32&browser_name=Chrome&browser_version=131.0.0.0"
            + "&web_rid=\(webRid)"
        var headers: [String: String] = ["Referer": "https://live.douyin.com/\(webRid)", "Accept": "application/json, text/plain, */*"]
        if !merged.isEmpty { headers["Cookie"] = merged }
        let body = try await Http.text(
            "https://live.douyin.com/webcast/room/web/enter/?\(query)",
            headers: headers,
            retries: 1
        )
        if body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
            throw SourceError("抖音直播接口返回了网页（风控）")
        }
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SourceError("抖音直播接口返回了空内容")
        }
        let dataBlock = anyDict(root["data"])
        let rooms = anyArray(dataBlock["data"])
        guard let firstRoom = rooms.first else { throw SourceError("这个直播间当前未开播或已结束。") }
        let room = anyDict(firstRoom)
        if int(room["status"]) != 2 { throw SourceError("「\(str(room["title"]))」当前未开播或已结束。") }

        var streams: [String: (flv: String, hls: String)] = [:]
        var qualities: [LiveQuality] = []
        if let flvMap = anyDict(anyDict(room["stream_url"])["flv_pull_url"]) as [String: Any]? {
            for (key, _) in flvMap {
                let url = str(flvMap[key])
                if url.isEmpty { continue }
                streams[key] = (url, "")
                qualities.append(LiveQuality(id: key, label: liveKeyLabel(key), height: key == "FULL_HD1" ? 1080 : 720))
            }
        }
        if streams.isEmpty { throw SourceError("没有找到可用的抖音直播流地址。") }
        return DouyinLive(
            live: true,
            title: str(room["title"]).isEmpty ? "抖音直播间 \(webRid)" : str(room["title"]),
            author: str(anyDict(room["owner"])["nickname"]),
            cover: firstURL(anyDict(room["cover"])),
            roomID: str(room["id_str"]),
            qualities: qualities.sorted { $0.height > $1.height },
            streams: streams
        )
    }

    private static func liveViaPage(webRid: String, cookie: String) async throws -> DouyinLive {
        let merged = mergeCookie(cookie, try? await ensureCookie(webRid))
        var headers: [String: String] = [
            "Referer": "https://live.douyin.com/\(webRid)",
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        ]
        if !merged.isEmpty { headers["Cookie"] = merged }
        let html = try await Http.text("https://live.douyin.com/\(webRid)", headers: headers, retries: 2)
        if html.count < 5000 { throw SourceError("抖音直播页返回异常。") }
        guard let marker = html.range(of: "stream_url") else {
            throw SourceError("「抖音直播间 \(webRid)」当前未开播或已结束。")
        }
        let position = html.distance(from: html.startIndex, to: marker.lowerBound)
        let start = max(0, position - 60000)
        let end = min(html.count, position + 60000)
        let lower = html.index(html.startIndex, offsetBy: start)
        let upper = html.index(html.startIndex, offsetBy: end)
        let window = String(html[lower..<upper])
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\\"", with: "\"")

        var hls: [String: String] = [:]
        var flv: [String: String] = [:]
        if let regex = try? NSRegularExpression(pattern: #"\"(FULL_HD1|HD1|SD1|SD2)\":\"(https?://[^\"]+)\""#) {
            for match in regex.matches(in: window, range: NSRange(window.startIndex..., in: window)) {
                guard let keyRange = Range(match.range(at: 1), in: window),
                      let urlRange = Range(match.range(at: 2), in: window) else { continue }
                let key = String(window[keyRange])
                let url = String(window[urlRange])
                if url.contains(".m3u8") { hls[key] = url }
                else if url.contains(".flv") { flv[key] = url }
            }
        }
        if hls.isEmpty && flv.isEmpty {
            throw SourceError("当前没有可用的抖音直播流（可能未开播、付费观看或已结束）。")
        }
        var qualities: [LiveQuality] = []
        var streams: [String: (flv: String, hls: String)] = [:]
        for key in ["FULL_HD1", "HD1", "SD1", "SD2"] {
            let hlsURL = hls[key] ?? ""
            let flvURL = flv[key] ?? ""
            if hlsURL.isEmpty && flvURL.isEmpty { continue }
            streams[key] = (flvURL, hlsURL)
            qualities.append(
                LiveQuality(id: key, label: liveKeyLabel(key), height: key == "FULL_HD1" ? 1080 : (key == "HD1" ? 720 : 480))
            )
        }
        let nickname = mostFrequent(window, pattern: #"\"nickname\":\"([^\"]{1,30})\""#)
        return DouyinLive(
            live: true,
            title: nickname.isEmpty ? "抖音直播间 \(webRid)" : nickname,
            author: nickname,
            cover: "",
            roomID: webRid,
            qualities: qualities,
            streams: streams
        )
    }

    public static func liveStream(webRid: String, qualityID: String, cookie: String = "") async throws -> BiliApi.LiveStream {
        let info = try await live(webRid: webRid, cookie: cookie)
        let key = info.streams[qualityID] != nil ? qualityID : (info.streams.keys.first ?? "")
        guard let pair = info.streams[key] else { throw SourceError("没有找到这个清晰度的直播流。") }
        if !pair.hls.isEmpty { return BiliApi.LiveStream(url: pair.hls, mode: "hls") }
        if !pair.flv.isEmpty { return BiliApi.LiveStream(url: pair.flv, mode: "flv") }
        throw SourceError("直播流地址为空。")
    }

    private static func ensureCookie(_ webRid: String) async throws -> String {
        // 先访问直播间页，让服务端下发 ttwid 到 CookieStorage，再把 Cookie 拼回来
        _ = try? await Http.follow("https://live.douyin.com/\(webRid)")
        guard let url = URL(string: "https://live.douyin.com/\(webRid)") else { return "" }
        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        if cookies.contains(where: { $0.name == "ttwid" }) {
            return cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        }
        _ = try? await Http.follow("https://live.douyin.com/")
        let fallback = (HTTPCookieStorage.shared.cookies ?? []).filter { $0.name == "ttwid" }
        return fallback.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    private static func mergeCookie(_ user: String, _ fallback: String?) -> String {
        let extra = fallback ?? ""
        if user.isEmpty { return extra }
        if user.contains("ttwid=") { return user }
        if extra.isEmpty { return user }
        return user.trimmingCharacters(in: CharacterSet(charactersIn: "; ")) + "; " + extra
    }

    private static func mostFrequent(_ text: String, pattern: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        var counts: [String: Int] = [:]
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range(at: 1), in: text) else { continue }
            counts[String(text[range]), default: 0] += 1
        }
        return counts.max { $0.value < $1.value }?.key ?? ""
    }
}

// MARK: - 虎牙

public enum HuyaApi {
    public static func headers(cookie: String = "", referer: String = "https://www.huya.com/") -> [String: String] {
        var map = ["Referer": referer, "Accept": "application/json, text/plain, */*"]
        if !cookie.isEmpty { map["Cookie"] = cookie }
        return map
    }

    public struct HuyaLive {
        public var live: Bool
        public var title: String
        public var author: String
        public var cover: String
        public var roomID: String
        public var qualities: [LiveQuality]
        public var streams: [String: (flv: String, hls: String)]
        public var note: String
    }

    public static func live(roomID: String, cookie: String = "") async throws -> HuyaLive {
        let url = "https://mp.huya.com/cache.php?m=Live&do=profileRoom&roomid=\(roomID)"
        let root = try await Http.json(url, headers: headers(cookie: cookie, referer: "https://www.huya.com/\(roomID)"))
        if int(root["status"]) != 200 {
            throw SourceError("虎牙接口返回 \(int(root["status"]))")
        }
        let data = anyDict(root["data"])
        let liveData = anyDict(data["liveData"])
        let profile = anyDict(data["profileInfo"])
        let title = str(liveData["introduction"]).isEmpty
            ? (str(liveData["contentIntro"]).isEmpty ? "虎牙直播间 \(roomID)" : str(liveData["contentIntro"]))
            : str(liveData["introduction"])
        let author = str(profile["nick"])
        if str(data["liveStatus"]) != "ON" || data["stream"] == nil {
            return HuyaLive(
                live: false, title: title, author: author, cover: str(profile["avatar180"]),
                roomID: roomID, qualities: [], streams: [:],
                note: "当前未开播。可以勾选「监控这个直播间」，开播后自动开始录制。"
            )
        }
        let stream = anyDict(data["stream"])
        let hlsURL = anyArray(anyDict(stream["hls"])["multiLine"]).first.map { str(anyDict($0)["url"]) } ?? ""
        let flvURL = anyArray(anyDict(stream["flv"])["multiLine"]).first.map { str(anyDict($0)["url"]) } ?? ""
        if hlsURL.isEmpty && flvURL.isEmpty {
            throw SourceError("虎牙没有返回可用的直播流。")
        }
        var qualities: [LiveQuality] = [LiveQuality(id: "default", label: "默认（接口推荐清晰度）", height: 1080)]
        var streams: [String: (flv: String, hls: String)] = ["default": (flvURL, hlsURL)]
        if !hlsURL.isEmpty, hlsURL.contains("ratio=") {
            var low = hlsURL
            if let regex = try? NSRegularExpression(pattern: #"ratio=\d+"#),
               let match = regex.firstMatch(in: hlsURL, range: NSRange(hlsURL.startIndex..., in: hlsURL)),
               let range = Range(match.range, in: hlsURL) {
                low.replaceSubrange(range, with: "ratio=500")
                streams["ratio500"] = ("", low)
                qualities.append(LiveQuality(id: "ratio500", label: "流畅（省流量）", height: 360))
            }
        }
        return HuyaLive(
            live: true, title: title, author: author, cover: str(profile["avatar180"]),
            roomID: roomID, qualities: qualities, streams: streams,
            note: "直播中 · 录制会持续到直播结束或你点「停止并保存」。"
        )
    }

    public static func liveStream(roomID: String, qualityID: String, cookie: String = "") async throws -> BiliApi.LiveStream {
        let info = try await live(roomID: roomID, cookie: cookie)
        if !info.live { throw SourceError("虎牙「\(info.title)」当前未开播。") }
        let key = info.streams[qualityID] != nil ? qualityID : "default"
        guard let pair = info.streams[key] else { throw SourceError("虎牙直播流地址为空。") }
        if !pair.hls.isEmpty { return BiliApi.LiveStream(url: pair.hls, mode: "hls") }
        if !pair.flv.isEmpty { return BiliApi.LiveStream(url: pair.flv, mode: "flv") }
        throw SourceError("虎牙直播流地址为空。")
    }
}

// MARK: - 快手

public enum KuaishouApi {
    public static func headers(cookie: String) -> [String: String] {
        var map = [
            "Referer": "https://www.kuaishou.com/",
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "zh-CN,zh;q=0.9"
        ]
        if !cookie.isEmpty { map["Cookie"] = cookie }
        return map
    }

    public struct Rep {
        public var url: String
        public var height: Int
        public var width: Int
        public var bitrate: Int64
    }

    public struct KsVideo {
        public var photoID: String
        public var title: String
        public var author: String
        public var cover: String
        public var durationSec: Double
        public var reps: [Rep]
    }

    public static func video(photoID: String, cookie: String) async throws -> KsVideo {
        if cookie.isEmpty {
            throw SourceError("快手短视频需要登录 Cookie。请到「设置 → 快手 Cookie」粘贴登录后的 Cookie 再解析。")
        }
        let html = try await Http.text("https://www.kuaishou.com/short-video/\(photoID)", headers: headers(cookie: cookie), retries: 2)
        guard html.count > 5000 else { throw SourceError("快手作品页返回异常。") }
        guard let marker = html.range(of: "__APOLLO_STATE__"),
              let start = html[marker.upperBound...].firstIndex(of: "{") else {
            throw SourceError("快手页面结构变化，没有找到作品数据。")
        }
        guard let raw = DouyinApi.extractBalancedObject(html, startIndex: start),
              let data = raw.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SourceError("快手页面数据解析失败。")
        }

        var title = ""
        var author = ""
        var cover = ""
        var durationMs: Double = 0
        var reps: [Rep] = []

        func walk(_ node: Any?, depth: Int) {
            if depth > 14 { return }
            if let dict = node as? [String: Any] {
                let typename = str(dict["__typename"])
                if typename == "VisionVideoDetailPhoto" || (dict["caption"] != nil && dict["duration"] != nil) {
                    if title.isEmpty { title = str(dict["caption"]).trimmingCharacters(in: .whitespacesAndNewlines) }
                    if cover.isEmpty { cover = str(dict["coverUrl"]) }
                    if durationMs == 0 { durationMs = double(dict["duration"]) }
                }
                if typename == "VisionVideoDetailAuthor" && author.isEmpty {
                    author = str(dict["name"]).isEmpty ? str(dict["userName"]) : str(dict["name"])
                }
                let direct = str(dict["url"])
                let height = int(dict["height"])
                if direct.hasPrefix("http"), height > 0,
                   direct.contains(".mp4") || direct.contains(".m3u8") {
                    reps.append(
                        Rep(
                            url: direct,
                            height: height,
                            width: int(dict["width"]),
                            bitrate: int64(dict["avgBitrate"]).nonzero ?? int64(dict["maxBitrate"])
                        )
                    )
                }
                for (_, value) in dict { walk(value, depth: depth + 1) }
            } else if let array = node as? [Any] {
                for value in array { walk(value, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)

        if reps.isEmpty {
            throw SourceError("没有从快手页面里找到视频地址（作品可能已删除或 Cookie 已过期）。")
        }
        let deduped = Dictionary(grouping: reps, by: { $0.url })
            .compactMap { $0.value.first }
            .sorted { $0.height > $1.height }
        return KsVideo(
            photoID: photoID,
            title: title.isEmpty ? "快手视频 \(photoID)" : title,
            author: author,
            cover: cover,
            durationSec: durationMs > 0 ? durationMs / 1000 : 0,
            reps: deduped
        )
    }

    public static func pick(_ video: KsVideo, targetHeight: Int) -> Rep {
        if targetHeight <= 0 { return video.reps[0] }
        return video.reps.first { $0.height <= targetHeight } ?? video.reps.last!
    }
}

private extension Int64 {
    var nonzero: Int64? { self == 0 ? nil : self }
}
