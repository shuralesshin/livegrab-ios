import Foundation

/// 解析入口：链接 → AnalyzeResult
public enum Analyzer {
    public static func analyze(_ text: String, settings: Settings) async throws -> AnalyzeResult {
        if settings.mockMode {
            return MockData.result(for: text)
        }
        let source = try await Sources.normalize(text)
        switch (source.platform, source.kind) {
        case (kPlatformBilibili, kKindLive):
            return try await bilibiliLive(source, settings)
        case (kPlatformBilibili, kKindVideo):
            return try await bilibiliVideo(source, settings)
        case (kPlatformDouyin, kKindVideo):
            return try await douyinVideo(source, settings)
        case (kPlatformDouyin, kKindLive):
            return try await douyinLive(source, settings)
        case (kPlatformHuya, kKindLive):
            return try await huyaLive(source, settings)
        case (kPlatformKuaishou, kKindVideo):
            return try await kuaishouVideo(source, settings)
        case (kPlatformKuaishou, kKindLive):
            throw SourceError("快手直播的流地址需要签名接口，目前只支持快手短视频。")
        case (kPlatformOther, _):
            return try await genericPage(source, settings)
        default:
            throw SourceError("这个链接不是可下载的视频或直播。")
        }
    }

    // MARK: B站视频

    private static func bilibiliVideo(_ source: Source, _ settings: Settings) async throws -> AnalyzeResult {
        guard let bvid = Sources.bilibiliBv(source.url) else {
            throw SourceError("没有识别出 B站 视频号，请粘贴 www.bilibili.com/video/BV… 形式的链接。")
        }
        let info = try await BiliApi.videoInfo(bvid: bvid, cookie: settings.biliCookie)
        let page = max(1, Sources.bilibiliPage(source.url))
        let selected = info.pages.first { $0.index == page } ?? info.pages.first
        let cid = selected?.cid ?? info.cid
        if cid <= 0 { throw SourceError("没有拿到分P信息。") }
        let play = try await BiliApi.playInfo(bvid: bvid, cid: cid, cookie: settings.biliCookie)

        let heights = Array(Set(play.videos.map { $0.height }.filter { $0 > 0 })).sorted(by: >)
        let qualities: [QualityOption] = QualityTiers.all.map { tier in
            let available = tier.height == 0 || heights.isEmpty || heights.contains { $0 >= tier.height }
            return QualityOption(id: tier.id, label: tier.label, height: tier.height, available: available)
        }
        let loggedIn = settings.biliCookie.uppercased().contains("SESSDATA")
        let note: String
        if loggedIn {
            note = "已使用登录 Cookie，最高可解析 \(heights.isEmpty ? "未知" : qualityLabel(for: heights[0]))。"
        } else {
            note = "未登录：一般最高 720P。到「设置」粘贴 B站 Cookie 后可解析 1080P / 2K / 4K。当前最高 "
                + (heights.isEmpty ? "未知" : qualityLabel(for: heights[0])) + "。"
        }
        return AnalyzeResult(
            url: source.url,
            platform: kPlatformBilibili,
            kind: kKindVideo,
            title: info.title.isEmpty ? "B站视频 \(bvid)" : info.title,
            author: info.author,
            thumbnail: info.pic,
            duration: info.duration,
            webpageURL: "https://www.bilibili.com/video/\(bvid)" + (page > 1 ? "?p=\(page)" : ""),
            qualities: qualities,
            defaultQuality: defaultQuality(settings),
            note: note,
            bvid: bvid,
            aid: info.aid,
            multiPages: info.pages
        )
    }

    // MARK: B站直播

    private static func bilibiliLive(_ source: Source, _ settings: Settings) async throws -> AnalyzeResult {
        guard let roomID = Sources.bilibiliLiveRid(source.url) else {
            throw SourceError("没有识别出 B站 直播间号。")
        }
        let status = try await BiliApi.liveStatus(roomID: roomID, cookie: settings.biliCookie)
        let qualities = status.live
            ? await BiliApi.liveQualities(roomID: status.roomID.isEmpty ? roomID : status.roomID, cookie: settings.biliCookie)
            : BiliApi.defaultLiveQualities()
        return AnalyzeResult(
            url: source.url,
            platform: kPlatformBilibili,
            kind: kKindLive,
            title: status.title.isEmpty ? "B站直播间 \(roomID)" : status.title,
            author: status.author,
            thumbnail: status.cover,
            webpageURL: "https://live.bilibili.com/\(roomID)",
            liveQualities: qualities,
            defaultQuality: qualities.first?.id ?? "qn10000",
            note: status.live
                ? "直播中 · 在线 \(status.online)。录制会持续到直播结束或你点「停止并保存」。"
                : "当前未开播。可以勾选「监控这个直播间」，开播后自动开始录制。",
            roomID: roomID
        )
    }

    // MARK: 抖音

    private static func douyinVideo(_ source: Source, _ settings: Settings) async throws -> AnalyzeResult {
        guard let awemeID = Sources.douyinAwemeID(source.url) else {
            throw SourceError("没有识别出抖音作品 ID。")
        }
        let video = try await DouyinApi.video(awemeID: awemeID, cookie: settings.douyinCookie)
        let qualities = [
            QualityOption(id: "1080", label: "1080P", height: 1080),
            QualityOption(id: "720", label: "720P", height: 720),
            QualityOption(id: "480", label: "480P", height: 480)
        ]
        return AnalyzeResult(
            url: source.url,
            platform: kPlatformDouyin,
            kind: kKindVideo,
            title: video.title,
            author: video.author,
            thumbnail: video.cover,
            duration: video.duration,
            webpageURL: "https://www.douyin.com/video/\(awemeID)",
            qualities: qualities,
            defaultQuality: defaultQuality(settings),
            note: (settings.douyinCookie.isEmpty ? "" : "已使用登录 Cookie。")
                + "保存的是无水印 MP4，清晰度取决于作品本身。",
            awemeID: awemeID,
            playURL: video.playURL
        )
    }

    private static func douyinLive(_ source: Source, _ settings: Settings) async throws -> AnalyzeResult {
        guard let rid = Sources.douyinLiveRid(source.url) else {
            throw SourceError("没有识别出抖音直播间号。")
        }
        do {
            let info = try await DouyinApi.live(webRid: rid, cookie: settings.douyinCookie)
            return AnalyzeResult(
                url: source.url,
                platform: kPlatformDouyin,
                kind: kKindLive,
                title: info.title,
                author: info.author,
                thumbnail: info.cover,
                webpageURL: "https://live.douyin.com/\(rid)",
                liveQualities: info.qualities,
                defaultQuality: info.qualities.first?.id ?? "FULL_HD1",
                note: "直播中 · 录制会持续到直播结束或你点「停止并保存」。",
                roomID: rid
            )
        } catch {
            return AnalyzeResult(
                url: source.url,
                platform: kPlatformDouyin,
                kind: kKindLive,
                title: "抖音直播间 \(rid)",
                webpageURL: "https://live.douyin.com/\(rid)",
                liveQualities: BiliApi.defaultLiveQualities(),
                defaultQuality: "FULL_HD1",
                note: "当前未开播（\(error.localizedDescription)）。可以勾选「监控这个直播间」。",
                roomID: rid
            )
        }
    }

    // MARK: 虎牙

    private static func huyaLive(_ source: Source, _ settings: Settings) async throws -> AnalyzeResult {
        guard let roomID = Sources.huyaRoomID(source.url) else {
            throw SourceError("没有识别出虎牙房间号。")
        }
        let info = try await HuyaApi.live(roomID: roomID, cookie: settings.huyaCookie)
        return AnalyzeResult(
            url: source.url,
            platform: kPlatformHuya,
            kind: kKindLive,
            title: info.title,
            author: info.author,
            thumbnail: info.cover,
            webpageURL: "https://www.huya.com/\(roomID)",
            liveQualities: info.qualities,
            defaultQuality: info.qualities.first?.id ?? "default",
            note: info.note,
            roomID: roomID
        )
    }

    // MARK: 快手

    private static func kuaishouVideo(_ source: Source, _ settings: Settings) async throws -> AnalyzeResult {
        guard let photoID = Sources.kuaishouPhotoID(source.url) else {
            throw SourceError("没有识别出快手作品 ID。")
        }
        let video = try await KuaishouApi.video(photoID: photoID, cookie: settings.kuaishouCookie)
        let qualities = video.reps.map {
            QualityOption(id: "\($0.height)", label: qualityLabel(for: $0.height), height: $0.height)
        }
        return AnalyzeResult(
            url: source.url,
            platform: kPlatformKuaishou,
            kind: kKindVideo,
            title: video.title,
            author: video.author,
            thumbnail: video.cover,
            duration: video.durationSec,
            webpageURL: "https://www.kuaishou.com/short-video/\(photoID)",
            qualities: qualities,
            defaultQuality: qualities.first?.id ?? "best",
            note: "已使用登录 Cookie。保存的是无水印直链，按作品原有清晰度。",
            photoID: photoID
        )
    }

    // MARK: 通用网页

    private static func genericPage(_ source: Source, _ settings: Settings) async throws -> AnalyzeResult {
        let result = try await GenericApi.analyze(pageURL: source.url, cookie: settings.genericCookie)
        let heights = Dictionary(grouping: result.medias, by: { $0.height })
        let qualities = result.medias.enumerated().map { index, media in
            let uniqueHeight = media.height > 0 && (heights[media.height]?.count ?? 0) == 1
            return QualityOption(
                id: uniqueHeight ? "h\(media.height)" : "m\(index)",
                label: GenericApi.label(of: media) + (media.live ? " · 直播" : ""),
                height: media.height
            )
        }
        let hasLive = result.medias.contains { $0.live }
        return AnalyzeResult(
            url: source.url,
            platform: kPlatformOther,
            kind: hasLive ? kKindLive : kKindVideo,
            title: result.title,
            author: result.author,
            thumbnail: result.cover,
            duration: result.durationSec,
            webpageURL: result.pageURL,
            qualities: qualities,
            defaultQuality: qualities.first?.id ?? "m0",
            note: result.note
        )
    }

    private static func defaultQuality(_ settings: Settings) -> String {
        QualityTiers.all.contains { $0.id == settings.defaultQuality } ? settings.defaultQuality : "best"
    }
}
