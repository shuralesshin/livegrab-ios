import Foundation
import AVFoundation
import UIKit
import UserNotifications

// MARK: - 输出

/// 跨模块共享的轻量状态（避免 @MainActor 隔离问题）
public enum Shared {
    public static var settings: Settings = Settings()
    public static var store: AppStore?
}

public enum OutputStore {
    /// 自定义保存目录（用户在「文件」里选的），通过 security-scoped bookmark 持久化
    public static func customDirectory() -> URL? {
        let settings = Shared.settings
        guard !settings.saveFolderBookmark.isEmpty,
              let data = Data(base64Encoded: settings.saveFolderBookmark) else { return nil }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return nil }
        return url
    }

    public static func rememberFolder(_ url: URL) -> (bookmark: String, name: String) {
        _ = url.startAccessingSecurityScopedResource()
        let data = (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? Data()
        return (data.base64EncodedString(), url.lastPathComponent)
    }

    public static func documentsDirectory() -> URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("流光下载器", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    public static func uniqueURL(name: String, ext: String) -> URL {
        let directory = customDirectory() ?? documentsDirectory()
        let safe = sanitize(name)
        var candidate = directory.appendingPathComponent("\(safe).\(ext)")
        var index = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(safe) (\(index)).\(ext)")
            index += 1
        }
        return candidate
    }

    public static func sanitize(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "\\/:*?\"<>|\r\n\t")
        var result = name.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if result.isEmpty { result = "LiveGrab" }
        if result.count > 80 { result = String(result.prefix(80)) }
        return result
    }

    public static func mime(ext: String) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "ts": return "video/mp2t"
        case "flv": return "video/x-flv"
        case "m4a": return "audio/mp4"
        case "mp3": return "audio/mpeg"
        case "aac": return "audio/aac"
        case "webm": return "video/webm"
        default: return "application/octet-stream"
        }
    }

    public static func isAudio(ext: String) -> Bool {
        ["mp3", "m4a", "aac", "ogg"].contains(ext.lowercased())
    }
}

// MARK: - 音视频封装（AVFoundation）

public enum MediaOps {
    /// 把独立视频轨与音频轨合成一个 MP4（B站 DASH 用）
    public static func merge(video: URL, audio: URL, to output: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)

        if let sourceVideo = try await videoAsset.loadTracks(withMediaType: .video).first,
           let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let duration = try await videoAsset.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceVideo, at: .zero)
        }
        if let sourceAudio = try await audioAsset.loadTracks(withMediaType: .audio).first,
           let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let duration = try await audioAsset.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceAudio, at: .zero)
        }
        try await exportWithFallback(composition, to: output, fileType: .mp4)
    }

    /// 重新封装 / 只保留视频 / 只保留音频
    public static func convert(
        input: URL,
        to output: URL,
        onlyVideo: Bool = false,
        onlyAudio: Bool = false
    ) async throws {
        let asset = AVURLAsset(url: input)
        let composition = AVMutableComposition()
        var added = false

        if !onlyAudio, let video = try await asset.loadTracks(withMediaType: .video).first,
           let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let duration = try await asset.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: video, at: .zero)
            added = true
        }
        if !onlyVideo, let audio = try await asset.loadTracks(withMediaType: .audio).first,
           let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let duration = try await asset.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: audio, at: .zero)
            added = true
        }
        guard added else { throw SourceError("这个文件里没有可用的音视频轨。") }
        try await export(composition, to: output, fileType: onlyAudio ? .m4a : .mp4)
    }

    private static func export(
        _ composition: AVMutableComposition,
        to output: URL,
        fileType: AVFileType,
        preset: String = AVAssetExportPresetPassthrough
    ) async throws {
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        guard let session = AVAssetExportSession(
            asset: composition,
            presetName: preset
        ) else {
            throw SourceError("系统不支持这个封装。")
        }
        session.outputURL = output
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }
        if session.status != .completed {
            throw SourceError("封装失败：\(session.error?.localizedDescription ?? "未知错误")")
        }
    }

    /// 直通封装失败时降级为重新编码，避免 HEVC/异常时间基的作品直接报错
    private static func exportWithFallback(
        _ composition: AVMutableComposition,
        to output: URL,
        fileType: AVFileType
    ) async throws {
        do {
            try await export(composition, to: output, fileType: fileType, preset: AVAssetExportPresetPassthrough)
        } catch {
            Log.shared.warn("直通封装失败（\(error.localizedDescription)），尝试 .mov 直通")
            let mov = output.deletingPathExtension().appendingPathExtension("mov")
            do {
                try await export(composition, to: mov, fileType: .mov, preset: AVAssetExportPresetPassthrough)
                try? FileManager.default.removeItem(at: output)
                try FileManager.default.moveItem(at: mov, to: output)
                Log.shared.info("已用 .mov 直通封装成功")
                return
            } catch {
                Log.shared.warn("mov 直通也失败（\(error.localizedDescription)），改走重新编码")
            }
            try await export(
                composition,
                to: output,
                fileType: fileType,
                preset: AVAssetExportPresetHighestQuality
            )
        }
    }

    public static func duration(_ url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        let duration = try? await asset.load(.duration)
        return duration?.seconds ?? 0
    }
}

// MARK: - 仓库

@MainActor
public final class AppStore: ObservableObject {
    @Published public var settings: Settings
    @Published public var jobs: [Job]
    @Published public var monitors: [Monitor]

    public private(set) lazy var engine: JobEngine = JobEngine(store: self)
    public private(set) lazy var monitorEngine: MonitorEngine = MonitorEngine(store: self)

    private let settingsURL: URL
    private let jobsURL: URL
    private let monitorsURL: URL

    public init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        settingsURL = support.appendingPathComponent("settings.json")
        jobsURL = support.appendingPathComponent("jobs.json")
        monitorsURL = support.appendingPathComponent("monitors.json")

        let loadedSettings = (Self.load(Settings.self, from: settingsURL)) ?? Settings()
        settings = loadedSettings
        Shared.settings = loadedSettings
        jobs = (Self.load([Job].self, from: jobsURL)) ?? []
        monitors = (Self.load([Monitor].self, from: monitorsURL)) ?? []

        // 上次被杀掉的任务标记失败，可重试
        var changed = false
        for index in jobs.indices where jobs[index].state.isActive {
            jobs[index].state = .failed
            jobs[index].error = "上次退出时任务被中断，点「重试」可以继续（支持断点续传）"
            jobs[index].finishedAt = Date().timeIntervalSince1970
            changed = true
        }
        if changed { persistJobs() }
        Shared.store = self

        // 启动自检报告：把「解码出来的关键设置」落盘，便于升级后核对配置有没有被重置
        writeStartupReport()
    }

    /// 供验收/排障使用：记录本次启动读到的设置与是否走了容错解码
    private func writeStartupReport() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let report: [String: Any] = [
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?",
            "audioBitrate": settings.audioBitrate,
            "defaultQuality": settings.defaultQuality,
            "theme": settings.theme,
            "concurrency": settings.concurrency,
            "keepAwake": settings.keepAwake,
            "mockMode": settings.mockMode,
            "guideSeen": settings.guideSeen,
            "notifyOnFinish": settings.notifyOnFinish,
            "bubbleEnabled": settings.bubbleEnabled,
            "biliCookieLength": settings.biliCookie.count,
            "douyinCookieLength": settings.douyinCookie.count,
            "huyaCookieLength": settings.huyaCookie.count,
            "kuaishouCookieLength": settings.kuaishouCookie.count,
            "genericCookieLength": settings.genericCookie.count,
            "biliCookiePrefix": String(settings.biliCookie.prefix(24)),
            "kuaishouCookiePrefix": String(settings.kuaishouCookie.prefix(16)),
            "jobs": jobs.count,
            "monitors": monitors.count,
            "startedAt": ISO8601DateFormatter().string(from: Date())
        ]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: support.appendingPathComponent("startup-report.json"), options: .atomic)
        }
    }

    // MARK: 任务

    public func job(_ id: String) -> Job? { jobs.first { $0.id == id } }

    public func upsert(_ job: Job) {
        if let index = jobs.firstIndex(where: { $0.id == job.id }) {
            jobs[index] = job
        } else {
            jobs.insert(job, at: 0)
        }
        persistJobs()
    }

    public func update(_ id: String, _ transform: (inout Job) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        transform(&jobs[index])
        persistJobs()
    }

    public func removeJob(_ id: String) {
        jobs.removeAll { $0.id == id }
        persistJobs()
    }

    public func clearFinished() {
        jobs.removeAll { $0.state.isFinished }
        persistJobs()
    }

    public func activeJob(for url: String) -> Job? {
        jobs.first { $0.url == url && $0.state.isActive }
    }

    // MARK: 监控

    public func monitor(_ id: String) -> Monitor? { monitors.first { $0.id == id } }

    public func upsertMonitor(_ monitor: Monitor) {
        if let index = monitors.firstIndex(where: { $0.id == monitor.id }) {
            monitors[index] = monitor
        } else {
            monitors.append(monitor)
        }
        persistMonitors()
    }

    public func updateMonitor(_ id: String, _ transform: (inout Monitor) -> Void) {
        guard let index = monitors.firstIndex(where: { $0.id == id }) else { return }
        transform(&monitors[index])
        persistMonitors()
    }

    public func removeMonitor(_ id: String) {
        monitors.removeAll { $0.id == id }
        persistMonitors()
    }

    // MARK: 设置

    public func updateSettings(_ transform: (inout Settings) -> Void) {
        transform(&settings)
        Shared.settings = settings
        persistSettings()
    }

    // MARK: 持久化

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public func persistJobs() { write(jobs, to: jobsURL) }
    public func persistMonitors() { write(monitors, to: monitorsURL) }
    public func persistSettings() { write(settings, to: settingsURL) }
}

// MARK: - 任务引擎

/// 本地通知：任务完成 / 失败 / 直播下播时提醒
public enum LocalNotify {
    public static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            Log.shared.info("通知授权：\(granted)")
        }
    }

    public static func post(title: String, body: String, id: String = UUID().uuidString) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: id,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}

@MainActor
public final class JobEngine: ObservableObject {
    public struct JobRequest {
        public var url: String
        public var title: String
        public var author: String = ""
        public var thumbnail: String = ""
        public var platform: String
        public var kind: String
        public var qualityID: String
        public var wantVideo: Bool
        public var wantAudio: Bool
        public var audioBitrate: Int
        public var audioFormat: String = "m4a"
        public var extra: String = ""
        public var monitorID: String = ""
        public var auto: Bool = false
    }

    private unowned let store: AppStore
    private var controls: [String: JobControl] = [:]
    private var running: Set<String> = []

    public init(store: AppStore) {
        self.store = store
    }

    public func create(_ request: JobRequest) -> Job {
        let job = Job(
            id: UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10).description,
            url: request.url,
            title: request.title.isEmpty ? "未命名内容" : request.title,
            author: request.author,
            thumbnail: request.thumbnail,
            platform: request.platform,
            kind: request.kind,
            qualityID: request.qualityID.isEmpty ? "best" : request.qualityID,
            wantVideo: request.wantVideo,
            wantAudio: request.wantAudio,
            audioBitrate: request.audioBitrate,
            audioFormat: request.audioFormat.isEmpty ? store.settings.audioFormat : request.audioFormat,
            state: .queued,
            phase: request.kind == kKindLive ? Phase.record : Phase.download,
            monitorID: request.monitorID,
            auto: request.auto,
            extra: request.extra
        )
        store.upsert(job)
        pump()
        return job
    }

    public func pump() {
        let limit = min(3, max(1, store.settings.concurrency))
        for job in store.jobs.filter({ $0.state == .queued }) {
            if running.count >= limit { break }
            if running.contains(job.id) { continue }
            start(job)
        }
        updateIdleTimer()
    }

    public func stop(_ id: String) {
        if let control = controls[id] {
            control.stop()
            store.update(id) { $0.state = .stopping; $0.paused = false }
        } else {
            store.update(id) { job in
                if job.state == .queued {
                    job.state = .cancelled
                    job.error = "已取消"
                    job.finishedAt = Date().timeIntervalSince1970
                }
            }
        }
    }

    public func cancel(_ id: String) {
        if let control = controls[id] {
            control.cancel()
        } else {
            store.update(id) { job in
                if job.state.isActive {
                    job.state = .cancelled
                    job.error = "已取消"
                    job.finishedAt = Date().timeIntervalSince1970
                }
            }
        }
    }

    public func retry(_ id: String) {
        store.update(id) { job in
            job.state = .queued
            job.phase = job.isLive ? Phase.record : Phase.download
            job.progress = -1
            job.saveProgress = -1
            job.bytesDone = 0
            job.bytesTotal = 0
            job.speed = 0
            job.error = ""
            job.paused = false
            job.finishedAt = 0
        }
        pump()
    }

    public func remove(_ id: String) {
        cancel(id)
        store.removeJob(id)
    }

    /// 队列上移 / 下移（排队中的任务重排顺序）
    public func move(_ id: String, up: Bool) {
        guard let index = store.jobs.firstIndex(where: { $0.id == id }) else { return }
        let target = up ? index - 1 : index + 1
        guard target >= 0, target < store.jobs.count else { return }
        store.jobs.swapAt(index, target)
        store.persistJobs()
        store.jobs = store.jobs
    }

    private func notifyFinish(_ job: Job) {
        guard store.settings.notifyOnFinish else { return }
        switch job.state {
        case .completed:
            LocalNotify.post(
                title: job.isLive ? "直播录制完成" : "下载完成",
                body: job.title,
                id: job.id
            )
        case .failed:
            LocalNotify.post(title: "任务失败", body: "\(job.title)\n\(ErrorText.friendly(job.error))", id: job.id)
        default:
            break
        }
    }

    /// 保持唤醒：有任务在跑时禁止息屏
    private func updateIdleTimer() {
        let active = store.jobs.contains { $0.state.isActive }
        UIApplication.shared.isIdleTimerDisabled = store.settings.keepAwake && active
    }

    public func togglePause(_ id: String) -> Bool {
        guard let control = controls[id] else { return false }
        let paused = control.togglePause()
        store.update(id) { $0.paused = paused }
        return paused
    }

    private func start(_ job: Job) {
        let control = JobControl()
        controls[job.id] = control
        running.insert(job.id)
        store.update(job.id) { target in
            target.state = .running
            target.phase = target.isLive ? Phase.record : Phase.download
            target.progress = -1
            target.saveProgress = -1
            target.error = ""
            target.paused = false
            target.finishedAt = 0
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                if self.store.settings.mockMode {
                    try await self.runMock(job.id, control: control)
                } else if job.isLive {
                    try await self.runLive(job.id, control: control)
                } else {
                    try await self.runVideo(job.id, control: control)
                }
                if let current = self.store.job(job.id), !current.state.isFinished {
                    self.store.update(job.id) { $0.state = .completed; $0.speed = 0; $0.finishedAt = Date().timeIntervalSince1970 }
                }
            } catch is CancellationError {
                self.store.update(job.id) {
                    $0.state = .cancelled
                    $0.error = "已取消"
                    $0.speed = 0
                    $0.finishedAt = Date().timeIntervalSince1970
                }
            } catch {
                Log.shared.error("任务失败 [\(job.platform)] \(job.url.prefix(140)) :: \(error.localizedDescription)")
                self.store.update(job.id) {
                    $0.state = .failed
                    $0.error = ErrorText.friendly(error.localizedDescription)
                    $0.speed = 0
                    $0.finishedAt = Date().timeIntervalSince1970
                }
            }
            if let finished = self.store.job(job.id) {
                self.notifyFinish(finished)
            }
            self.controls.removeValue(forKey: job.id)
            self.running.remove(job.id)
            self.updateIdleTimer()
            self.pump()
        }
    }

    private func workDirectory(_ jobID: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("jobs/\(jobID)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func updateProgress(_ id: String, progress: Double, done: Int64, total: Int64, speed: Int64 = 0) {
        store.update(id) {
            $0.progress = progress
            $0.bytesDone = done
            $0.bytesTotal = total
            if speed > 0 { $0.speed = speed }
        }
    }

    // MARK: 模拟

    private func runMock(_ id: String, control: JobControl) async throws {
        guard let job = store.job(id) else { return }
        let work = workDirectory(id)
        if job.isLive {
            store.update(id) { $0.phase = Phase.record }
            for step in 0..<20 {
                if control.isInterrupted { break }
                while control.paused {
                    try await Task.sleep(nanoseconds: 300_000_000)
                }
                try await Task.sleep(nanoseconds: 300_000_000)
                store.update(id) {
                    $0.recordSeconds = step * 3
                    $0.bytesDone = Int64(step) * 420_000
                    $0.progress = -1
                }
            }
            store.update(id) { $0.state = .stopping; $0.phase = Phase.saving; $0.saveProgress = 0 }
        } else {
            let total: Int64 = 2_400_000
            for step in 1...20 {
                if control.isInterrupted { throw CancellationError() }
                try await Task.sleep(nanoseconds: 150_000_000)
                let done = total * Int64(step) / 20
                updateProgress(id, progress: Double(step) / 20, done: done, total: total, speed: total / 4)
            }
            store.update(id) { $0.phase = Phase.saving; $0.saveProgress = 0.2 }
        }

        guard let sample = MockData.sampleVideoURL else {
            throw SourceError("缺少示例视频资源（sample.mp4）。")
        }
        let ext = job.kind == kKindLive ? "mp4" : "mp4"
        let target = OutputStore.uniqueURL(name: job.title, ext: ext)
        try FileManager.default.copyItem(at: sample, to: target)
        for step in 1...5 {
            try await Task.sleep(nanoseconds: 60_000_000)
            store.update(id) { $0.saveProgress = Double(step) / 5 }
        }
        store.update(id) {
            $0.saveProgress = 1
            $0.outputURL = target.path
            $0.outputName = target.lastPathComponent
            $0.outputInfo = "模拟数据"
            $0.resolutionNote = "【模拟】\(job.displayQuality)"
            $0.bytesDone = Int64((try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value ?? 0)
            $0.bytesTotal = $0.bytesDone
        }
    }

    // MARK: 视频下载

    /// 编码优先级：H.264 最稳，其次 HEVC，AV1 在 iOS 上无法解码
    private static func codecRank(_ codecs: String) -> Int {
        let lower = codecs.lowercased()
        if lower.hasPrefix("avc") || lower.hasPrefix("h264") { return 0 }
        if lower.hasPrefix("hev") || lower.hasPrefix("hvc") || lower.hasPrefix("hvc1") { return 1 }
        if lower.hasPrefix("av01") || lower.hasPrefix("av1") { return 2 }
        return 3
    }

    private func runVideo(_ id: String, control: JobControl) async throws {
        guard let job = store.job(id) else { return }
        let settings = store.settings
        let work = workDirectory(id)
        switch job.platform {
        case kPlatformBilibili:
            try await bilibiliVideo(id, job: job, settings: settings, work: work, control: control)
        case kPlatformDouyin:
            try await douyinVideo(id, job: job, settings: settings, work: work, control: control)
        case kPlatformKuaishou:
            try await kuaishouVideo(id, job: job, settings: settings, work: work, control: control)
        default:
            try await genericJob(id, job: job, settings: settings, work: work, control: control, live: false)
        }
    }

    private func bilibiliVideo(_ id: String, job: Job, settings: Settings, work: URL, control: JobControl) async throws {
        guard let bvid = Sources.bilibiliBv(job.url) else { throw SourceError("无法识别 B站 视频号。") }
        let info = try await BiliApi.videoInfo(bvid: bvid, cookie: settings.biliCookie)
        let extra = Self.parseExtra(job.extra)
        let page = Int(extra["page"] ?? "") ?? 1
        let cid = Int64(extra["cid"] ?? "") ?? info.pages.first { $0.index == page }?.cid ?? info.cid
        let play = try await BiliApi.playInfo(bvid: bvid, cid: cid, cookie: settings.biliCookie)
        var headers = BiliApi.headers(cookie: settings.biliCookie)
        headers["Accept"] = "*/*"

        guard !play.videos.isEmpty else { throw SourceError("没有拿到可用的视频地址（可能需要 Cookie）。") }
        let targetHeight = QualityTiers.height(of: job.qualityID)
        // 同分辨率下优先 H.264：AVFoundation 对 AV1 无法解码，HEVC 部分封装场景也会失败
        let videos = play.videos.sorted { left, right in
            if left.height != right.height { return left.height > right.height }
            return Self.codecRank(left.codecs) < Self.codecRank(right.codecs)
        }
        let chosen = targetHeight <= 0
            ? videos[0]
            : (videos.first { $0.height <= targetHeight } ?? videos.last!)
        let note = "实际输出 \(qualityLabel(for: chosen.height))"
        Log.shared.info("B站 \(bvid) 选用 \(chosen.height)p \(chosen.codecs)，候选 \(videos.count) 条")
        store.update(id) { $0.resolutionNote = note }

        let audio = play.audios.sorted { $0.bandwidth > $1.bandwidth }
            .first { $0.bandwidth / 1000 <= Int64(job.audioBitrate) } ?? play.audios.last

        if job.wantVideo && job.wantAudio && audio != nil {
            // 必须用 .mp4/.m4a 扩展名：AVFoundation 不认 .m4s，会直接报 "Cannot Open"
            let videoFile = work.appendingPathComponent("video.mp4")
            let audioFile = work.appendingPathComponent("audio.m4a")
            try await fetch(chosen.url, headers: headers, to: videoFile, id: id, control: control, from: 0, to: 0.6)
            try await fetch(audio!.url, headers: headers, to: audioFile, id: id, control: control, from: 0.6, to: 1.0)
            store.update(id) { $0.state = .processing; $0.phase = Phase.saving; $0.saveProgress = 0.1 }
            let merged = work.appendingPathComponent("merged.mp4")
            try await MediaOps.merge(video: videoFile, audio: audioFile, to: merged)
            try await save(id, file: merged, title: job.title, ext: "mp4", note: note)
            return
        }
        if job.wantVideo {
            let videoFile = work.appendingPathComponent("video.mp4")
            try await fetch(chosen.url, headers: headers, to: videoFile, id: id, control: control, from: 0, to: 1)
            try await saveConverted(id, file: videoFile, title: job.title, onlyVideo: !job.wantAudio, onlyAudio: false, note: note)
            return
        }
        if let audio {
            let audioFile = work.appendingPathComponent("audio.m4a")
            try await fetch(audio.url, headers: headers, to: audioFile, id: id, control: control, from: 0, to: 1)
            try await saveConverted(id, file: audioFile, title: job.title, onlyVideo: false, onlyAudio: true, note: "已保存音频")
            return
        }
        throw SourceError("这个视频没有可下载的音轨，请勾选视频。")
    }

    private func douyinVideo(_ id: String, job: Job, settings: Settings, work: URL, control: JobControl) async throws {
        guard let awemeID = Sources.douyinAwemeID(job.url) else { throw SourceError("无法识别抖音作品 ID。") }
        let video = try await DouyinApi.video(awemeID: awemeID, cookie: settings.douyinCookie)
        let targetHeight = QualityTiers.height(of: job.qualityID)
        let candidates = video.bitRates.sorted { $0.height > $1.height }
        let url: String
        if candidates.isEmpty {
            let ratio = targetHeight <= 0 || targetHeight >= 1080 ? "1080p" : (targetHeight >= 720 ? "720p" : "480p")
            url = DouyinApi.withRatio(video.playURL, ratio: ratio)
        } else if targetHeight <= 0 {
            url = candidates[0].url
        } else {
            url = (candidates.first { $0.height <= targetHeight } ?? candidates.last!).url
        }
        var headers = DouyinApi.headers(cookie: settings.douyinCookie)
        headers["Accept"] = "*/*"
        let file = work.appendingPathComponent("source.mp4")
        try await fetch(url, headers: headers, to: file, id: id, control: control, from: 0, to: 1)
        if !job.wantVideo && job.wantAudio {
            try await saveConverted(id, file: file, title: job.title, onlyVideo: false, onlyAudio: true, note: "已保存音频")
        } else if job.wantVideo && !job.wantAudio {
            try await saveConverted(id, file: file, title: job.title, onlyVideo: true, onlyAudio: false, note: "无声 MP4")
        } else {
            try await save(id, file: file, title: job.title, ext: "mp4", note: "已保存无水印 MP4")
        }
    }

    private func kuaishouVideo(_ id: String, job: Job, settings: Settings, work: URL, control: JobControl) async throws {
        guard let photoID = Sources.kuaishouPhotoID(job.url) else { throw SourceError("无法识别快手作品 ID。") }
        let video = try await KuaishouApi.video(photoID: photoID, cookie: settings.kuaishouCookie)
        let rep = KuaishouApi.pick(video, targetHeight: QualityTiers.height(of: job.qualityID))
        let note = "实际输出 \(qualityLabel(for: rep.height))"
        store.update(id) { $0.resolutionNote = note }
        let file = work.appendingPathComponent("source.mp4")
        try await fetch(rep.url, headers: KuaishouApi.headers(cookie: settings.kuaishouCookie), to: file, id: id, control: control, from: 0, to: 1)
        if !job.wantVideo && job.wantAudio {
            try await saveConverted(id, file: file, title: job.title, onlyVideo: false, onlyAudio: true, note: "已保存音频")
        } else if job.wantVideo && !job.wantAudio {
            try await saveConverted(id, file: file, title: job.title, onlyVideo: true, onlyAudio: false, note: note)
        } else {
            try await save(id, file: file, title: job.title, ext: "mp4", note: "已保存无水印 MP4 · " + note)
        }
    }

    // MARK: 通用网页（含嗅探直连）

    private func genericJob(
        _ id: String,
        job: Job,
        settings: Settings,
        work: URL,
        control: JobControl,
        live: Bool
    ) async throws {
        let extra = Self.parseExtra(job.extra)
        var headers = GenericApi.headers(cookie: extra["cookie"].flatMap(Self.decode) ?? settings.genericCookie)
        if let referer = extra["referer"].flatMap(Self.decode) { headers["Referer"] = referer }
        if let origin = extra["origin"].flatMap(Self.decode) { headers["Origin"] = origin }
        if let ua = extra["ua"].flatMap(Self.decode) { headers["User-Agent"] = ua }

        var mediaURL: String
        var isLive = live
        var label = "默认"
        if let encoded = extra["media"], let direct = Self.decode(encoded) {
            let ext = URL(string: direct)?.pathExtension.lowercased() ?? "mp4"
            mediaURL = direct
            isLive = extra["live"] == "1"
            if ext == "m3u8", let probe = await PlaylistProber.probe(url: direct, headers: headers) {
                isLive = !probe.endList
                if !probe.variants.isEmpty {
                    let target = QualityTiers.height(of: job.qualityID)
                    let chosen = target <= 0
                        ? probe.variants.max { $0.height < $1.height }!
                        : (probe.variants.filter { $0.height <= target }.max { $0.height < $1.height } ?? probe.variants.min { $0.height < $1.height }!)
                    mediaURL = chosen.url
                    label = chosen.label
                }
            }
        } else {
            let result = try await GenericApi.analyze(pageURL: job.url, cookie: settings.genericCookie)
            let media = GenericApi.media(for: result, qualityID: job.qualityID)
            mediaURL = media.url
            isLive = media.live
            label = GenericApi.label(of: media)
            headers["Referer"] = result.pageURL
        }
        store.update(id) { $0.resolutionNote = label + (isLive ? " · 直播" : "") }

        if isLive {
            let temp = work.appendingPathComponent("rec.ts")
            store.update(id) { $0.phase = Phase.record; $0.progress = -1 }
            let recorder = HlsLiveRecorder(headers: headers, control: control)
            let exit = await recorder.record(playlistURL: mediaURL, to: temp) { segments, seconds, bytes in
                Task { @MainActor in
                    self.store.update(id) {
                        $0.recordSeconds = Int(seconds)
                        $0.bytesDone = bytes
                        $0.bytesTotal = 0
                        $0.speed = 0
                    }
                }
            }
            if case .cancelled = exit { throw CancellationError() }
            guard FileManager.default.fileExists(atPath: temp.path) else {
                throw SourceError("没有录到内容（直播可能已结束）。")
            }
            store.update(id) { $0.state = .stopping; $0.phase = Phase.saving; $0.saveProgress = 0.2 }
            try await saveConverted(id, file: temp, title: job.title, onlyVideo: !job.wantAudio, onlyAudio: !job.wantVideo, note: label + " · 已录制")
            return
        }

        // 点播
        if mediaURL.lowercased().contains(".m3u8") {
            let temp = work.appendingPathComponent("vod.ts")
            let seconds = try await HlsDownloader.downloadVOD(
                playlistURL: mediaURL,
                headers: headers,
                to: temp,
                control: control
            ) { progress, seconds in
                Task { @MainActor in
                    self.store.update(id) { $0.progress = progress; $0.recordSeconds = Int(seconds) }
                }
            }
            store.update(id) { $0.phase = Phase.saving; $0.saveProgress = 0.2; $0.recordSeconds = Int(seconds) }
            try await saveConverted(id, file: temp, title: job.title, onlyVideo: !job.wantAudio, onlyAudio: !job.wantVideo, note: "\(label) · 已保存")
            return
        }
        let ext = URL(string: mediaURL)?.pathExtension.lowercased() ?? "mp4"
        let file = work.appendingPathComponent("source.\(ext)")
        try await fetch(mediaURL, headers: headers, to: file, id: id, control: control, from: 0, to: 1)
        if !job.wantVideo && job.wantAudio {
            try await saveConverted(id, file: file, title: job.title, onlyVideo: false, onlyAudio: true, note: "已保存音频")
        } else if job.wantVideo && !job.wantAudio {
            try await saveConverted(id, file: file, title: job.title, onlyVideo: true, onlyAudio: false, note: label)
        } else if ["mp4", "m4v", "mov"].contains(ext) {
            try await save(id, file: file, title: job.title, ext: ext, note: label)
        } else {
            try await saveConverted(id, file: file, title: job.title, onlyVideo: false, onlyAudio: false, note: label)
        }
    }

    // MARK: 直播

    private func runLive(_ id: String, control: JobControl) async throws {
        guard let job = store.job(id) else { return }
        let settings = store.settings
        let work = workDirectory(id)
        let extra = Self.parseExtra(job.extra)
        var headers: [String: String] = [:]
        let stream: BiliApi.LiveStream

        switch job.platform {
        case kPlatformBilibili:
            guard let roomID = extra["roomID"] ?? Sources.bilibiliLiveRid(job.url) else {
                throw SourceError("无法识别 B站 直播间号。")
            }
            headers = BiliApi.headers(cookie: settings.biliCookie, referer: "https://live.bilibili.com/\(roomID)")
            stream = try await BiliApi.liveStream(roomID: roomID, qualityID: job.qualityID, cookie: settings.biliCookie)
        case kPlatformDouyin:
            guard let rid = extra["roomID"] ?? Sources.douyinLiveRid(job.url) else {
                throw SourceError("无法识别抖音直播间号。")
            }
            headers = ["Referer": "https://live.douyin.com/\(rid)", "Accept": "*/*"]
            stream = try await DouyinApi.liveStream(webRid: rid, qualityID: job.qualityID, cookie: settings.douyinCookie)
        case kPlatformHuya:
            guard let roomID = extra["roomID"] ?? Sources.huyaRoomID(job.url) else {
                throw SourceError("无法识别虎牙房间号。")
            }
            headers = HuyaApi.headers(cookie: settings.huyaCookie, referer: "https://www.huya.com/\(roomID)")
            stream = try await HuyaApi.liveStream(roomID: roomID, qualityID: job.qualityID, cookie: settings.huyaCookie)
        default:
            try await genericJob(id, job: job, settings: settings, work: work, control: control, live: true)
            return
        }

        if stream.mode == "flv" {
            try await recordFLV(id, url: stream.url, headers: headers, work: work, control: control)
            return
        }
        let temp = work.appendingPathComponent("rec.ts")
        store.update(id) { $0.phase = Phase.record; $0.progress = -1 }
        let recorder = HlsLiveRecorder(headers: headers, control: control)
        let exit = await recorder.record(playlistURL: stream.url, to: temp) { segments, seconds, bytes in
            Task { @MainActor in
                self.store.update(id) {
                    $0.recordSeconds = Int(seconds)
                    $0.bytesDone = bytes
                    $0.bytesTotal = 0
                    $0.speed = 0
                }
            }
        }
        if case .cancelled = exit { throw CancellationError() }
        store.update(id) { $0.state = .stopping; $0.phase = Phase.saving; $0.saveProgress = 0.2 }
        try await saveLive(id, job: job, file: temp)
    }

    private func recordFLV(_ id: String, url: String, headers: [String: String], work: URL, control: JobControl) async throws {
        let temp = work.appendingPathComponent("rec.flv")
        store.update(id) { $0.phase = Phase.record; $0.progress = -1 }
        var total: Int64 = 0
        _ = try await Downloader.appendFile(
            url: url,
            headers: headers,
            to: temp,
            cancelled: { control.isInterrupted },
            onBytes: { bytes in
                total = bytes
                Task { @MainActor in
                    self.store.update(id) { $0.bytesDone = bytes }
                }
            }
        )
        store.update(id) { $0.state = .stopping; $0.phase = Phase.saving; $0.saveProgress = 0.2 }
        guard let job = store.job(id) else { return }
        try await saveLive(id, job: job, file: temp)
    }

    private func saveLive(_ id: String, job: Job, file: URL) async throws {
        // iOS 的 AVFoundation 不支持 MPEG-TS：能封就封，不能封就原样保存并注明
        do {
            try await saveConverted(
                id,
                file: file,
                title: job.title,
                onlyVideo: !job.wantAudio,
                onlyAudio: !job.wantVideo,
                note: "已录制"
            )
        } catch {
            let ext = file.pathExtension.isEmpty ? "ts" : file.pathExtension
            try await save(id, file: file, title: job.title, ext: ext, note: "系统不支持重新封装，已保存原始 \(ext.uppercased()) 流文件")
        }
    }

    // MARK: 下载与保存

    private func fetch(
        _ url: String,
        headers: [String: String],
        to target: URL,
        id: String,
        control: JobControl,
        from: Double,
        to: Double
    ) async throws {
        var lastBytes: Int64 = 0
        var lastTime = Date()
        try await Downloader.download(
            url: url,
            headers: headers,
            to: target,
            retries: 5,
            progress: { done, total in
                let now = Date()
                let fraction = total > 0 ? Double(done) / Double(total) : -1
                var speed: Int64 = 0
                let elapsed = now.timeIntervalSince(lastTime)
                if elapsed > 0.25, done > lastBytes {
                    speed = Int64(Double(done - lastBytes) / elapsed)
                    lastBytes = done
                    lastTime = now
                }
                Task { @MainActor in
                    self.store.update(id) {
                        $0.progress = fraction < 0 ? -1 : from + (to - from) * fraction
                        $0.bytesDone = done
                        $0.bytesTotal = total
                        if speed > 0 { $0.speed = speed }
                    }
                }
            },
            cancelled: { control.isCancelledPublic }
        )
        store.update(id) { $0.progress = to; $0.speed = 0 }
    }

    private func save(_ id: String, file: URL, title: String, ext: String, note: String) async throws {
        store.update(id) { $0.phase = Phase.saving; $0.saveProgress = 0.5 }
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
        let safeName = OutputStore.sanitize(title)
        let stamp = ext.lowercased()

        // 视频只存相册一份，不再往 App 目录里复制
        if stamp == "mp4", await PhotoLibrary.saveVideo(file) {
            store.update(id) {
                $0.saveProgress = 1
                $0.outputURL = ""
                $0.outputName = "\(safeName).mp4"
                $0.outputInfo = "相册"
                $0.resolutionNote = note
                $0.bytesDone = size
                $0.bytesTotal = size
            }
            cleanWork(file)
            return
        }

        // 相册存不了（音频，或用户拒绝了相册权限）→ 落到「文件 App」
        let target = OutputStore.uniqueURL(name: title, ext: ext)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: file, to: target)
        let savedSize = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value ?? size
        store.update(id) {
            $0.saveProgress = 1
            $0.outputURL = target.path
            $0.outputName = target.lastPathComponent
            $0.outputInfo = "文件 App / 流光下载器"
            $0.resolutionNote = note
            $0.bytesDone = savedSize
            $0.bytesTotal = savedSize
        }
        cleanWork(file)
    }

    /// 存好后清掉临时工作目录，避免同一份内容占两处空间
    private func cleanWork(_ file: URL) {
        let directory = file.deletingLastPathComponent()
        guard directory.path.contains("/tmp/jobs/") else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    private func saveConverted(
        _ id: String,
        file: URL,
        title: String,
        onlyVideo: Bool,
        onlyAudio: Bool,
        note: String
    ) async throws {
        store.update(id) { $0.phase = Phase.saving; $0.saveProgress = 0.2 }
        let ext = onlyAudio ? "m4a" : "mp4"
        let temp = file.deletingLastPathComponent().appendingPathComponent("converted.\(ext)")
        do {
            try await MediaOps.convert(input: file, to: temp, onlyVideo: onlyVideo, onlyAudio: onlyAudio)
            try await save(id, file: temp, title: title, ext: ext, note: note)
        } catch {
            // 转换不了就原样保存（例如 TS）
            let originalExt = file.pathExtension.isEmpty ? "mp4" : file.pathExtension
            try await save(id, file: file, title: title, ext: originalExt, note: note + "（原样保存）")
        }
    }

    // MARK: 工具

    public static func parseExtra(_ extra: String) -> [String: String] {
        var result: [String: String] = [:]
        for pair in extra.split(separator: ",") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            result[String(parts[0])] = String(parts[1])
        }
        return result
    }

    public static func decode(_ value: String) -> String? {
        value.removingPercentEncoding ?? value
    }

    public static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
    }
}

private extension JobControl {
    var isCancelledPublic: Bool { cancelled }
}

// MARK: - 监控引擎

@MainActor
public final class MonitorEngine: ObservableObject {
    private unowned let store: AppStore
    private var tasks: [String: Task<Void, Never>] = [:]
    /// 手动停止过的那一场不再自动重录，等这一场直播结束再重新武装
    private var armed: [String: Bool] = [:]

    public init(store: AppStore) {
        self.store = store
    }

    public func startAll() {
        for monitor in store.monitors where monitor.enabled {
            startLoop(monitor)
        }
    }

    public func stopAll() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
    }

    public struct MonitorRequest {
        public var url: String
        public var title: String
        public var thumbnail: String = ""
        public var platform: String
        public var roomID: String = ""
        public var qualityID: String = "best"
        public var wantVideo: Bool = true
        public var wantAudio: Bool = true
        public var audioBitrate: Int = 192
    }

    @discardableResult
    public func add(_ request: MonitorRequest) -> Monitor {
        let roomID = request.roomID.isEmpty
            ? (Sources.bilibiliLiveRid(request.url)
                ?? Sources.douyinLiveRid(request.url)
                ?? Sources.huyaRoomID(request.url)
                ?? "")
            : request.roomID
        let monitor = Monitor(
            id: String(UUID().uuidString.prefix(8)),
            url: request.url,
            title: request.title.isEmpty ? "直播监控" : request.title,
            thumbnail: request.thumbnail,
            platform: request.platform,
            qualityID: request.qualityID,
            wantVideo: request.wantVideo,
            wantAudio: request.wantAudio,
            audioBitrate: request.audioBitrate,
            roomID: roomID
        )
        store.upsertMonitor(monitor)
        armed[monitor.id] = true
        startLoop(monitor)
        return monitor
    }

    public func setEnabled(_ id: String, enabled: Bool) {
        armed[id] = true
        store.updateMonitor(id) {
            $0.enabled = enabled
            $0.status = enabled ? "checking" : "disabled"
            $0.live = false
            $0.error = ""
        }
        if enabled, let monitor = store.monitor(id) {
            startLoop(monitor)
        } else {
            tasks.removeValue(forKey: id)?.cancel()
        }
    }

    public func remove(_ id: String) {
        tasks.removeValue(forKey: id)?.cancel()
        store.removeMonitor(id)
    }

    private func startLoop(_ monitor: Monitor) {
        if tasks[monitor.id] != nil { return }
        tasks[monitor.id] = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                guard let current = self.store.monitor(monitor.id), current.enabled else { break }
                var live = false
                do {
                    let status = try await self.checkLive(current)
                    live = status.live
                    self.store.updateMonitor(current.id) {
                        $0.live = live
                        $0.lastCheck = Date().timeIntervalSince1970
                        $0.error = ""
                        if !status.title.isEmpty, $0.title == "直播监控" || $0.title.isEmpty {
                            $0.title = status.title
                        }
                        if $0.thumbnail.isEmpty { $0.thumbnail = status.cover }
                    }
                    self.syncJob(current, live: live, title: status.title, cover: status.cover)
                } catch {
                    self.store.updateMonitor(current.id) {
                        $0.error = error.localizedDescription
                        $0.lastCheck = Date().timeIntervalSince1970
                        $0.status = current.enabled ? "error" : "disabled"
                    }
                }
                let wait: UInt64 = live ? 18_000_000_000 : 40_000_000_000
                try? await Task.sleep(nanoseconds: wait)
            }
        }
    }

    private struct Status {
        var live: Bool
        var title: String = ""
        var cover: String = ""
    }

    private func checkLive(_ monitor: Monitor) async throws -> Status {
        let settings = store.settings
        if settings.mockMode {
            // 模拟：每两次检查切换一次在线状态，方便看自动开录/停止
            let tick = Int(Date().timeIntervalSince1970 / 20) % 2 == 0
            return Status(live: tick, title: monitor.title, cover: monitor.thumbnail)
        }
        switch monitor.platform {
        case kPlatformBilibili:
            guard let roomID = monitor.roomID.isEmpty ? Sources.bilibiliLiveRid(monitor.url) : monitor.roomID else {
                throw SourceError("无法识别 B站 直播间号")
            }
            let status = try await BiliApi.liveStatus(roomID: roomID, cookie: settings.biliCookie)
            return Status(live: status.live, title: status.title, cover: status.cover)
        case kPlatformDouyin:
            guard let rid = monitor.roomID.isEmpty ? Sources.douyinLiveRid(monitor.url) : monitor.roomID else {
                throw SourceError("无法识别抖音直播间号")
            }
            do {
                let info = try await DouyinApi.live(webRid: rid, cookie: settings.douyinCookie)
                return Status(live: true, title: info.title, cover: info.cover)
            } catch {
                return Status(live: false)
            }
        case kPlatformHuya:
            guard let roomID = monitor.roomID.isEmpty ? Sources.huyaRoomID(monitor.url) : monitor.roomID else {
                throw SourceError("无法识别虎牙房间号")
            }
            let info = try await HuyaApi.live(roomID: roomID, cookie: settings.huyaCookie)
            return Status(live: info.live, title: info.title, cover: info.cover)
        case kPlatformKuaishou:
            throw SourceError("快手直播需要签名接口，暂不支持监控")
        default:
            let result = try await GenericApi.analyze(pageURL: monitor.url, cookie: settings.genericCookie)
            return Status(live: result.medias.contains { $0.live }, title: result.title, cover: result.cover)
        }
    }

    private func syncJob(_ monitor: Monitor, live: Bool, title: String, cover: String) {
        let active = store.jobs.first { $0.monitorID == monitor.id && $0.state.isActive }

        // 没有活跃任务，但上一场是我们自动录且已经结束（含用户手动停止）→ 不再重录
        if active == nil, !monitor.activeJobID.isEmpty,
           let previous = store.job(monitor.activeJobID), previous.state.isFinished {
            armed[monitor.id] = false
            store.updateMonitor(monitor.id) {
                $0.status = live ? "live_waiting" : "offline"
                $0.activeJobID = ""
            }
            if live { return }
        }

        if let active {
            if !live {
                store.engine.stop(active.id)
                store.updateMonitor(monitor.id) { $0.status = "stopping"; $0.activeJobID = active.id }
            } else {
                store.updateMonitor(monitor.id) {
                    $0.status = active.state == .queued ? "queued" : "recording"
                    $0.activeJobID = active.id
                }
            }
            return
        }
        if !live {
            armed[monitor.id] = true
            store.updateMonitor(monitor.id) { $0.status = "offline"; $0.activeJobID = "" }
            return
        }
        guard monitor.enabled else { return }
        if armed[monitor.id] == false {
            store.updateMonitor(monitor.id) { $0.status = "live_waiting"; $0.activeJobID = "" }
            return
        }
        if let existing = store.activeJob(for: monitor.url) {
            store.updateMonitor(monitor.id) { $0.status = "recording"; $0.activeJobID = existing.id }
            return
        }
        let job = store.engine.create(
            JobEngine.JobRequest(
                url: monitor.url,
                title: title.isEmpty ? monitor.title : title,
                thumbnail: cover.isEmpty ? monitor.thumbnail : cover,
                platform: monitor.platform,
                kind: kKindLive,
                qualityID: monitor.qualityID,
                wantVideo: monitor.wantVideo,
                wantAudio: monitor.wantAudio,
                audioBitrate: monitor.audioBitrate,
                extra: "roomID=\(monitor.roomID)",
                monitorID: monitor.id,
                auto: true
            )
        )
        store.updateMonitor(monitor.id) { $0.status = "recording"; $0.activeJobID = job.id }
    }
}
