import Foundation

/// 模拟数据：不需要联网、不需要 Cookie，就能把整套流程点一遍
public enum MockData {
    public static func result(for text: String) -> AnalyzeResult {
        let lower = text.lowercased()
        if lower.contains("live") {
            return AnalyzeResult(
                url: text,
                platform: kPlatformBilibili,
                kind: kKindLive,
                title: "【模拟】直播间 · 跨年特别节目",
                author: "模拟主播",
                thumbnail: "",
                webpageURL: text,
                liveQualities: [
                    LiveQuality(id: "qn10000", label: "原画", height: 1080),
                    LiveQuality(id: "qn250", label: "超清", height: 720),
                    LiveQuality(id: "qn150", label: "高清", height: 480)
                ],
                defaultQuality: "qn10000",
                note: "【模拟数据】不会真的联网；开始录制后会模拟分片进度，停止时把示例视频保存成成品。",
                roomID: "1000"
            )
        }
        if lower.contains("huya") {
            return AnalyzeResult(
                url: text,
                platform: kPlatformHuya,
                kind: kKindLive,
                title: "【模拟】虎牙直播间 · 赛事直播",
                author: "模拟主播",
                webpageURL: text,
                liveQualities: [
                    LiveQuality(id: "default", label: "默认（接口推荐清晰度）", height: 1080),
                    LiveQuality(id: "ratio500", label: "流畅（省流量）", height: 360)
                ],
                defaultQuality: "default",
                note: "【模拟数据】虎牙直播录制流程演练。",
                roomID: "798"
            )
        }
        if lower.contains("other") || lower.contains("example") {
            return AnalyzeResult(
                url: text,
                platform: kPlatformOther,
                kind: kKindVideo,
                title: "【模拟】网页嗅探到的视频",
                author: "example.com",
                webpageURL: text,
                qualities: [
                    QualityOption(id: "h1080", label: "1080P", height: 1080),
                    QualityOption(id: "h720", label: "720P", height: 720),
                    QualityOption(id: "h480", label: "480P", height: 480)
                ],
                defaultQuality: "h1080",
                note: "【模拟数据】任意网页识别结果演示。"
            )
        }
        return AnalyzeResult(
            url: text,
            platform: kPlatformBilibili,
            kind: kKindVideo,
            title: "【模拟】示例视频 · 10 秒",
            author: "模拟 UP 主",
            duration: 10,
            webpageURL: text,
            qualities: QualityTiers.all,
            defaultQuality: "best",
            note: "【模拟数据】下载会用打包在 App 里的示例视频走真实保存流程。",
            bvid: "BV1mock"
        )
    }

    /// 打包进 App 的示例视频（模拟下载用）
    public static var sampleVideoURL: URL? {
        Bundle.main.url(forResource: "sample", withExtension: "mp4")
    }
}
