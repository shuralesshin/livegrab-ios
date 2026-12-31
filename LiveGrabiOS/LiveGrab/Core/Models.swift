import Foundation

// MARK: - 平台

public let kPlatformBilibili = "bilibili"
public let kPlatformDouyin = "douyin"
public let kPlatformHuya = "huya"
public let kPlatformKuaishou = "kuaishou"
public let kPlatformOther = "other"

public let kKindVideo = "video"
public let kKindLive = "live"

public func platformLabel(_ platform: String) -> String {
    switch platform {
    case kPlatformBilibili: return "哔哩哔哩"
    case kPlatformDouyin: return "抖音"
    case kPlatformHuya: return "虎牙"
    case kPlatformKuaishou: return "快手"
    default: return "其他站点"
    }
}

// MARK: - 任务状态

public enum JobState: String, Codable, CaseIterable {
    case queued, running, processing, stopping, completed, failed, cancelled

    public var isActive: Bool {
        switch self {
        case .queued, .running, .processing, .stopping: return true
        default: return false
        }
    }

    public var isFinished: Bool { !isActive }
}

public enum Phase {
    public static let download = "download"
    public static let record = "record"
    public static let saving = "saving"
}

// MARK: - 清晰度

public struct QualityOption: Identifiable, Codable, Hashable {
    public var id: String
    public var label: String
    public var height: Int
    public var available: Bool

    public init(id: String, label: String, height: Int = 0, available: Bool = true) {
        self.id = id
        self.label = label
        self.height = height
        self.available = available
    }
}

public struct LiveQuality: Identifiable, Codable, Hashable {
    public var id: String
    public var label: String
    public var height: Int

    public init(id: String, label: String, height: Int = 0) {
        self.id = id
        self.label = label
        self.height = height
    }
}

public enum QualityTiers {
    public static let all: [QualityOption] = [
        QualityOption(id: "best", label: "最高画质"),
        QualityOption(id: "2160", label: "4K", height: 2160),
        QualityOption(id: "1440", label: "2K", height: 1440),
        QualityOption(id: "1080", label: "1080P", height: 1080),
        QualityOption(id: "720", label: "720P", height: 720),
        QualityOption(id: "480", label: "480P", height: 480),
        QualityOption(id: "360", label: "360P", height: 360)
    ]

    public static let audioBitrates: [Int] = [320, 192, 128, 96]

    public static func height(of id: String) -> Int {
        if let value = Int(id) { return value }
        return 0
    }
}

public func qualityLabel(for height: Int) -> String {
    switch height {
    case let h where h >= 4320: return "8K"
    case let h where h >= 2160: return "4K"
    case let h where h >= 1440: return "2K"
    case let h where h >= 1080: return "1080P"
    case let h where h >= 720: return "720P"
    case let h where h >= 480: return "480P"
    case let h where h >= 360: return "360P"
    default: return "\(height)P"
    }
}

public func liveQnLabel(_ qn: Int) -> String {
    switch qn {
    case 30000: return "杜比"
    case 20000: return "4K"
    case 15000: return "2K"
    case 10000: return "原画"
    case 400: return "蓝光"
    case 250: return "超清"
    case 150: return "高清"
    case 80: return "流畅"
    default: return "原画"
    }
}

public func liveKeyLabel(_ key: String) -> String {
    // B站直播清晰度形如 "qn10000"，先剥掉前缀再查表
    if key.lowercased().hasPrefix("qn"), let qn = Int(key.dropFirst(2)) {
        return liveQnLabel(qn)
    }
    switch key {
    case "origin": return "原画"
    case "uhd": return "蓝光"
    case "hd": return "超清"
    case "sd": return "高清"
    case "ld": return "标清"
    case "FULL_HD1": return "原画"
    case "HD1": return "高清"
    case "SD1": return "标清"
    case "SD2": return "流畅"
    case "default": return "默认清晰度"
    case "best": return "最高画质"
    default:
        if let qn = Int(key) { return liveQnLabel(qn) }
        return key
    }
}

// MARK: - 解析结果

public struct VideoPage: Codable, Hashable {
    public var index: Int
    public var cid: Int64
    public var title: String
    public var duration: Double
}

public struct AnalyzeResult: Identifiable {
    public var id = UUID()
    public var url: String
    public var platform: String
    public var kind: String
    public var title: String
    public var author: String = ""
    public var thumbnail: String = ""
    public var duration: Double?
    public var webpageURL: String = ""
    public var qualities: [QualityOption] = []
    public var liveQualities: [LiveQuality] = []
    public var defaultQuality: String = "best"
    public var note: String = ""
    public var roomID: String = ""
    public var awemeID: String = ""
    public var photoID: String = ""
    public var bvid: String = ""
    public var aid: Int64 = 0
    public var playURL: String = ""
    public var multiPages: [VideoPage] = []

    public var platformName: String { platformLabel(platform) }
    public var isLive: Bool { kind == kKindLive }
}

// MARK: - 任务

public struct Job: Identifiable, Codable {
    public var id: String
    public var url: String
    public var title: String
    public var author: String = ""
    public var thumbnail: String = ""
    public var platform: String = kPlatformOther
    public var kind: String = kKindVideo
    public var qualityID: String = "best"
    public var wantVideo: Bool = true
    public var wantAudio: Bool = true
    public var audioBitrate: Int = 192
    public var audioFormat: String = "m4a"
    public var state: JobState = .queued
    public var phase: String = Phase.download
    public var progress: Double = -1
    public var saveProgress: Double = -1
    public var bytesDone: Int64 = 0
    public var bytesTotal: Int64 = 0
    public var speed: Int64 = 0
    public var recordSeconds: Int = 0
    public var outputURL: String = ""
    public var outputName: String = ""
    public var outputInfo: String = ""
    public var resolutionNote: String = ""
    public var error: String = ""
    public var monitorID: String = ""
    public var auto: Bool = false
    public var paused: Bool = false
    public var createdAt: TimeInterval = Date().timeIntervalSince1970
    public var finishedAt: TimeInterval = 0
    public var extra: String = ""

    public init(
        id: String,
        url: String,
        title: String,
        author: String = "",
        thumbnail: String = "",
        platform: String = kPlatformOther,
        kind: String = kKindVideo,
        qualityID: String = "best",
        wantVideo: Bool = true,
        wantAudio: Bool = true,
        audioBitrate: Int = 192,
        audioFormat: String = "m4a",
        state: JobState = .queued,
        phase: String = Phase.download,
        progress: Double = -1,
        saveProgress: Double = -1,
        bytesDone: Int64 = 0,
        bytesTotal: Int64 = 0,
        speed: Int64 = 0,
        recordSeconds: Int = 0,
        outputURL: String = "",
        outputName: String = "",
        outputInfo: String = "",
        resolutionNote: String = "",
        error: String = "",
        monitorID: String = "",
        auto: Bool = false,
        paused: Bool = false,
        createdAt: TimeInterval = Date().timeIntervalSince1970,
        finishedAt: TimeInterval = 0,
        extra: String = ""
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.author = author
        self.thumbnail = thumbnail
        self.platform = platform
        self.kind = kind
        self.qualityID = qualityID
        self.wantVideo = wantVideo
        self.wantAudio = wantAudio
        self.audioBitrate = audioBitrate
        self.audioFormat = audioFormat
        self.state = state
        self.phase = phase
        self.progress = progress
        self.saveProgress = saveProgress
        self.bytesDone = bytesDone
        self.bytesTotal = bytesTotal
        self.speed = speed
        self.recordSeconds = recordSeconds
        self.outputURL = outputURL
        self.outputName = outputName
        self.outputInfo = outputInfo
        self.resolutionNote = resolutionNote
        self.error = error
        self.monitorID = monitorID
        self.auto = auto
        self.paused = paused
        self.createdAt = createdAt
        self.finishedAt = finishedAt
        self.extra = extra
    }

    public var isLive: Bool { kind == kKindLive }

    public var displayQuality: String {
        if qualityID == "best" { return "最高画质" }
        if qualityID.hasPrefix("h"), let height = Int(qualityID.dropFirst()) {
            return qualityLabel(for: height)
        }
        if qualityID.hasPrefix("qn"), let qn = Int(qualityID.dropFirst(2)) {
            return liveQnLabel(qn)
        }
        if qualityID.hasPrefix("m") { return "默认" }
        if let height = Int(qualityID) { return qualityLabel(for: height) }
        return liveKeyLabel(qualityID)
    }

    public var platformName: String { platformLabel(platform) }
}

// MARK: - 监控

public struct Monitor: Identifiable, Codable {
    public var id: String
    public var url: String
    public var title: String
    public var thumbnail: String = ""
    public var platform: String = kPlatformOther
    public var qualityID: String = "best"
    public var wantVideo: Bool = true
    public var wantAudio: Bool = true
    public var audioBitrate: Int = 192
    public var enabled: Bool = true
    public var status: String = "checking"
    public var live: Bool = false
    public var error: String = ""
    public var lastCheck: TimeInterval = 0
    public var activeJobID: String = ""
    public var roomID: String = ""
    public var createdAt: TimeInterval = Date().timeIntervalSince1970

    public var statusText: String {
        switch status {
        case "checking": return "检查中"
        case "offline": return "未开播"
        case "live_waiting": return "直播中等待"
        case "recording": return "录制中"
        case "queued": return "排队中"
        case "stopping": return "停止中"
        case "error": return "出错"
        case "disabled": return "已关闭"
        default: return status
        }
    }
}

// MARK: - 设置

public struct Settings: Codable {
    public var audioBitrate: Int = 192
    public var audioFormat: String = "m4a"
    public var defaultQuality: String = "best"
    public var biliCookie: String = ""
    public var douyinCookie: String = ""
    public var huyaCookie: String = ""
    public var kuaishouCookie: String = ""
    public var genericCookie: String = ""
    public var theme: String = "auto"
    public var concurrency: Int = 2
    public var keepAwake: Bool = true
    public var mockMode: Bool = false
    public var saveFolderBookmark: String = ""
    public var saveFolderName: String = ""
    /// 应用内悬浮球是否显示
    public var bubbleEnabled: Bool = false
    /// 首次启动引导是否已看过
    public var guideSeen: Bool = false
    /// 任务完成时发本地通知
    public var notifyOnFinish: Bool = true

    public init() {}

    public var audioBitrateKbps: Int {
        [320, 192, 128, 96].contains(audioBitrate) ? audioBitrate : 192
    }

    /// 容错解码：旧版本写下的 settings.json 缺少新增字段时，用默认值补齐而不是整体丢配置
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Settings()
        audioBitrate = (try? container.decodeIfPresent(Int.self, forKey: .audioBitrate)) ?? fallback.audioBitrate
        audioFormat = (try? container.decodeIfPresent(String.self, forKey: .audioFormat)) ?? fallback.audioFormat
        defaultQuality = (try? container.decodeIfPresent(String.self, forKey: .defaultQuality)) ?? fallback.defaultQuality
        biliCookie = (try? container.decodeIfPresent(String.self, forKey: .biliCookie)) ?? ""
        douyinCookie = (try? container.decodeIfPresent(String.self, forKey: .douyinCookie)) ?? ""
        huyaCookie = (try? container.decodeIfPresent(String.self, forKey: .huyaCookie)) ?? ""
        kuaishouCookie = (try? container.decodeIfPresent(String.self, forKey: .kuaishouCookie)) ?? ""
        genericCookie = (try? container.decodeIfPresent(String.self, forKey: .genericCookie)) ?? ""
        theme = (try? container.decodeIfPresent(String.self, forKey: .theme)) ?? fallback.theme
        concurrency = (try? container.decodeIfPresent(Int.self, forKey: .concurrency)) ?? fallback.concurrency
        keepAwake = (try? container.decodeIfPresent(Bool.self, forKey: .keepAwake)) ?? fallback.keepAwake
        mockMode = (try? container.decodeIfPresent(Bool.self, forKey: .mockMode)) ?? false
        saveFolderBookmark = (try? container.decodeIfPresent(String.self, forKey: .saveFolderBookmark)) ?? ""
        saveFolderName = (try? container.decodeIfPresent(String.self, forKey: .saveFolderName)) ?? ""
        bubbleEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .bubbleEnabled)) ?? false
        guideSeen = (try? container.decodeIfPresent(Bool.self, forKey: .guideSeen)) ?? false
        notifyOnFinish = (try? container.decodeIfPresent(Bool.self, forKey: .notifyOnFinish)) ?? true
    }
}

// MARK: - 错误

public struct SourceError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// 把常见的原始错误码翻译成中文建议（对应 Android 版的 friendlyMessage）
public enum ErrorText {
    public static func friendly(_ raw: String) -> String {
        let text = raw
        func has(_ needle: String) -> Bool { text.range(of: needle, options: .caseInsensitive) != nil }

        if has("-20970") || has("-22406") {
            return "Apple 账号验证失败：请用 Apple ID 主密码（不支持 App 专用密码），或稍等 10 分钟再试。"
        }
        if has("cancelled") || has("已取消") { return "已取消" }
        if has("timed out") || has("超时") { return "网络超时，请检查网络后重试。" }
        if has("offline") || has("internet connection appears to be offline") {
            return "网络不可用，请检查 Wi-Fi / 蜂窝数据。"
        }
        if has("403") { return "服务器拒绝访问（403）：多半是缺少 Referer 或 Cookie。可以到「设置 → 其他站点 Cookie」补上。" }
        if has("404") { return "内容不存在（404）：链接可能已失效或作品被删除。" }
        if has("-352") { return "B站风控拦截：请在「设置 → B站 Cookie」粘贴登录后的 Cookie 再试。" }
        if has("风控") || has("risk") { return "触发平台风控：稍后重试，或补上该平台的登录 Cookie。" }
        if has("没有从快手页面") { return "快手没有返回视频地址：Cookie 可能已过期，请重新导入。" }
        if has("no such module") { return raw }
        return raw
    }
}
