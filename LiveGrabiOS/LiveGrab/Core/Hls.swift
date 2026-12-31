import Foundation
import CommonCrypto

// MARK: - 播放列表模型

public struct HlsKey: Codable, Hashable {
    public var method: String
    public var uri: String
    public var iv: String?

    public init(method: String, uri: String, iv: String? = nil) {
        self.method = method
        self.uri = uri
        self.iv = iv
    }

    public var encrypted: Bool {
        method.uppercased() == "AES-128" && !uri.isEmpty
    }
}

public struct HlsSegment: Identifiable, Hashable {
    public var id: Int { index }
    public var index: Int
    public var url: String
    public var duration: Double
    public var key: HlsKey?
    public var rangeLength: Int64
    public var rangeOffset: Int64
}

public struct HlsPlaylist {
    public var mediaSequence: Int64
    public var targetDuration: Int
    public var endList: Bool
    public var mapURI: String?
    public var segments: [HlsSegment]
}

// MARK: - 解析

public enum HlsParser {
    public static func parse(_ text: String, playlistURL: String) -> HlsPlaylist {
        var mediaSequence: Int64 = 0
        var targetDuration = 3
        var endList = false
        var mapURI: String?
        var segments: [HlsSegment] = []
        var pendingDuration: Double = -1
        var pendingKey: HlsKey?
        var pendingRangeLength: Int64 = -1
        var pendingRangeOffset: Int64 = -1
        var nextRangeCursor: Int64 = -1
        var index = 0

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                mediaSequence = Int64(line.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count).trimmingCharacters(in: .whitespaces)) ?? 0
            } else if line.hasPrefix("#EXT-X-TARGETDURATION:") {
                targetDuration = Int(line.dropFirst("#EXT-X-TARGETDURATION:".count).trimmingCharacters(in: .whitespaces)) ?? 3
            } else if line == "#EXT-X-ENDLIST" {
                endList = true
            } else if line.hasPrefix("#EXT-X-MAP:") {
                if let uri = quoted(line, key: "URI") {
                    mapURI = resolve(playlistURL, uri)
                }
            } else if line.hasPrefix("#EXT-X-KEY:") {
                let method = attribute(line, key: "METHOD") ?? ""
                let uri = quoted(line, key: "URI") ?? ""
                let iv = attribute(line, key: "IV")
                if method.uppercased() == "NONE" || uri.isEmpty {
                    pendingKey = nil
                } else {
                    pendingKey = HlsKey(method: method, uri: resolve(playlistURL, uri), iv: iv)
                }
            } else if line.hasPrefix("#EXT-X-BYTERANGE:") {
                let value = line.dropFirst("#EXT-X-BYTERANGE:".count).trimmingCharacters(in: .whitespaces)
                let parts = value.split(separator: "@", omittingEmptySubsequences: false)
                let length = Int64(parts.first.map(String.init) ?? "") ?? -1
                let offset = parts.count > 1 ? Int64(String(parts[1])) : nil
                pendingRangeLength = length
                pendingRangeOffset = offset ?? nextRangeCursor
            } else if line.hasPrefix("#EXTINF:") {
                let value = line.dropFirst("#EXTINF:".count)
                let durationText = value.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? ""
                pendingDuration = Double(durationText.trimmingCharacters(in: .whitespaces)) ?? 0
            } else if line.hasPrefix("#") {
                continue
            } else {
                let rangeLength = pendingRangeLength
                let rangeOffset = pendingRangeOffset >= 0 ? pendingRangeOffset : 0
                segments.append(
                    HlsSegment(
                        index: index,
                        url: resolve(playlistURL, line),
                        duration: pendingDuration >= 0 ? pendingDuration : Double(targetDuration),
                        key: pendingKey,
                        rangeLength: rangeLength,
                        rangeOffset: rangeOffset
                    )
                )
                if rangeLength > 0 {
                    nextRangeCursor = rangeOffset + rangeLength
                }
                index += 1
                pendingDuration = -1
                pendingRangeLength = -1
                pendingRangeOffset = -1
            }
        }
        return HlsPlaylist(
            mediaSequence: mediaSequence,
            targetDuration: targetDuration,
            endList: endList,
            mapURI: mapURI,
            segments: segments
        )
    }

    private static func quoted(_ line: String, key: String) -> String? {
        let marker = "\(key)=\""
        guard let start = line.range(of: marker) else { return nil }
        let rest = line[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }

    private static func attribute(_ line: String, key: String) -> String? {
        let marker = "\(key)="
        guard let start = line.range(of: marker) else { return nil }
        let rest = line[start.upperBound...]
        let value = rest.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        return value.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
    }

    /// 相对地址补全（分片需要带上播放列表的鉴权参数）
    public static func resolve(_ base: String, _ reference: String) -> String {
        let ref = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if ref.isEmpty { return base }
        if ref.hasPrefix("http://") || ref.hasPrefix("https://") { return ref }
        if ref.hasPrefix("//") { return "https:\(ref)" }

        guard let baseURL = URL(string: base) else { return ref }
        let scheme = baseURL.scheme ?? "https"
        let host = baseURL.host ?? ""
        if ref.hasPrefix("/") {
            var absolute = "\(scheme)://\(host)\(ref)"
            if !ref.contains("?"), let query = baseURL.query, !query.isEmpty {
                absolute += "?" + query
            }
            return absolute
        }
        let path = baseURL.path
        let directory = (path as NSString).deletingLastPathComponent
        var target = directory.hasSuffix("/") ? "\(directory)\(ref)" : "\(directory)/\(ref)"
        if !ref.contains("?"), let query = baseURL.query, !query.isEmpty {
            target += "?" + query
        }
        return "\(scheme)://\(host)\(target)"
    }

    /// 主播放列表里的变体
    public struct Variant {
        public var url: String
        public var label: String
        public var height: Int
        public var bandwidth: Int
    }

    public static func variants(_ text: String, playlistURL: String) -> [Variant] {
        var result: [Variant] = []
        var pendingInfo: String?
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                pendingInfo = line
                continue
            }
            if line.isEmpty || line.hasPrefix("#") { continue }
            if let info = pendingInfo {
                let height = capture(info, pattern: #"RESOLUTION=\d+x(\d+)"#).flatMap(Int.init) ?? 0
                let bandwidth = capture(info, pattern: #"BANDWIDTH=(\d+)"#).flatMap(Int.init) ?? 0
                result.append(
                    Variant(
                        url: resolve(playlistURL, line),
                        label: height > 0 ? "\(height)P · HLS" : "HLS · \(bandwidth / 1000) kbps",
                        height: height,
                        bandwidth: bandwidth
                    )
                )
                pendingInfo = nil
            }
        }
        return result
    }

    private static func capture(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1 else { return nil }
        guard let groupRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[groupRange])
    }
}

// MARK: - AES-128 解密

public enum HlsCrypto {
    public static func fetchKey(
        _ key: HlsKey,
        headers: [String: String],
        cache: inout [String: Data]
    ) async throws -> Data {
        if let cached = cache[key.uri] { return cached }
        let data = try await Downloader.bytes(url: key.uri, headers: headers)
        let keyBytes: Data
        if data.count == 16 || data.count == 32 {
            keyBytes = data
        } else if data.count >= 16 {
            keyBytes = data.prefix(16)
        } else {
            throw SourceError("HLS 密钥长度异常（\(data.count) 字节）")
        }
        cache[key.uri] = keyBytes
        return keyBytes
    }

    public static func resolveIV(_ key: HlsKey, sequence: Int64) -> Data {
        if let hex = key.iv?.replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: ""), !hex.isEmpty {
            if let bytes = hexToData(hex) {
                if bytes.count == 16 { return bytes }
                var padded = Data(repeating: 0, count: 16)
                padded.append(bytes.suffix(16))
                return padded.suffix(16)
            }
        }
        var value = UInt64(bitPattern: sequence)
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in stride(from: 15, through: 8, by: -1) {
            bytes[i] = UInt8(value & 0xFF)
            value >>= 8
        }
        return Data(bytes)
    }

    public static func hexToData(_ hex: String) -> Data? {
        let clean = hex.filter { $0.isHexDigit }
        // 非法字符直接判失败，避免把 "zz" 这类输入当成空数据
        guard clean.count == hex.count else { return nil }
        guard !clean.isEmpty, clean.count % 2 == 0 else { return nil }
        var data = Data(capacity: clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    public static func decryptAES128(_ data: Data, key: Data, iv: Data) throws -> Data {
        guard key.count == 16 || key.count == 32 else {
            throw SourceError("HLS 密钥长度不正确")
        }
        let capacity = data.count + kCCBlockSizeAES128
        var output = Data(count: capacity)
        var outLength = 0
        let status: Int32 = output.withUnsafeMutableBytes { outBytes in
            data.withUnsafeBytes { dataBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress,
                            key.count,
                            ivBytes.baseAddress,
                            dataBytes.baseAddress,
                            data.count,
                            outBytes.baseAddress,
                            capacity,
                            &outLength
                        )
                    }
                }
            }
        }
        guard status == Int32(kCCSuccess) else {
            throw SourceError("HLS 分片解密失败（\(status)）")
        }
        return output.prefix(outLength)
    }
}

// MARK: - 任务控制

public final class JobControl: @unchecked Sendable {
    public private(set) var cancelled = false
    public private(set) var stopped = false
    public private(set) var paused = false
    private let lock = NSLock()

    public init() {}

    public func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }

    public func stop() {
        lock.lock(); stopped = true; lock.unlock()
    }

    public func togglePause() -> Bool {
        lock.lock(); paused.toggle(); let value = paused; lock.unlock()
        return value
    }

    public func interrupt() {
        lock.lock(); cancelled = true; stopped = true; lock.unlock()
    }

    public var isInterrupted: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled || stopped
    }
}

// MARK: - HLS 点播下载

public enum HlsDownloader {
    /// 下载一个点播播放列表的全部分片并顺序拼接，返回总时长（秒）
    public static func downloadVOD(
        playlistURL: String,
        headers: [String: String],
        to target: URL,
        control: JobControl,
        progress: @escaping (Double, Double) -> Void
    ) async throws -> Double {
        let text = try await Http.text(playlistURL, headers: headers)
        let playlist = HlsParser.parse(text, playlistURL: playlistURL)
        guard !playlist.segments.isEmpty else {
            throw SourceError("播放列表里没有分片（可能是主播放列表或加密列表）。")
        }
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var seconds: Double = 0
        var keyCache: [String: Data] = [:]
        if let mapURI = playlist.mapURI {
            _ = try await Downloader.appendFile(
                url: mapURI,
                headers: headers,
                to: target,
                cancelled: { control.isInterrupted }
            )
        }
        let total = playlist.segments.count
        for segment in playlist.segments {
            if control.cancelled { throw CancellationError() }
            if control.stopped { throw CancellationError() }
            let sequence = playlist.mediaSequence + Int64(segment.index)
            try await appendSegment(
                segment,
                deviceSequence: sequence,
                headers: headers,
                to: target,
                control: control,
                keyCache: &keyCache
            )
            seconds += segment.duration
            progress(Double(segment.index + 1) / Double(total), seconds)
        }
        return seconds
    }

    /// 单个分片：加密 / 字节范围 / 普通三种情况
    public static func appendSegment(
        _ segment: HlsSegment,
        deviceSequence: Int64,
        headers: [String: String],
        to target: URL,
        control: JobControl,
        keyCache: inout [String: Data]
    ) async throws {
        let rangeEnd: Int64 = segment.rangeLength > 0 ? segment.rangeOffset + segment.rangeLength - 1 : -1
        if let key = segment.key, key.encrypted {
            let data = try await Downloader.bytes(
                url: segment.url,
                headers: headers,
                rangeStart: segment.rangeOffset,
                rangeEnd: rangeEnd
            )
            let keyBytes = try await HlsCrypto.fetchKey(key, headers: headers, cache: &keyCache)
            let iv = HlsCrypto.resolveIV(key, sequence: deviceSequence)
            let plain = try HlsCrypto.decryptAES128(data, key: keyBytes, iv: iv)
            try append(plain, to: target)
            return
        }
        if segment.rangeLength > 0 {
            let data = try await Downloader.bytes(
                url: segment.url,
                headers: headers,
                rangeStart: segment.rangeOffset,
                rangeEnd: rangeEnd
            )
            try append(data, to: target)
            return
        }
        _ = try await Downloader.appendFile(
            url: segment.url,
            headers: headers,
            to: target,
            cancelled: { control.isInterrupted }
        )
    }

    private static func append(_ data: Data, to target: URL) throws {
        if !FileManager.default.fileExists(atPath: target.path) {
            FileManager.default.createFile(atPath: target.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: target)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }
}

// MARK: - HLS 直播录制

public final class HlsLiveRecorder {
    public enum Exit { case streamEnded, userStopped, cancelled }

    private let headers: [String: String]
    private let control: JobControl

    public init(headers: [String: String], control: JobControl) {
        self.headers = headers
        self.control = control
    }

    public func record(
        playlistURL: String,
        to target: URL,
        onUpdate: @escaping (Int, Double, Int64) -> Void
    ) async -> Exit {
        try? FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var startSequence: Int64 = -1
        var written = 0
        var seconds: Double = 0
        var bytes: Int64 = 0
        var mapWritten = false
        var failures = 0
        var keyCache: [String: Data] = [:]

        while true {
            if control.cancelled { return .cancelled }
            if control.stopped { return .userStopped }

            let text: String
            do {
                text = try await Http.text(playlistURL, headers: headers, retries: 1)
            } catch {
                failures += 1
                if failures >= 12 { return .streamEnded }
                try? await Task.sleep(nanoseconds: UInt64(min(3_000, 800 * failures)) * 1_000_000)
                continue
            }
            failures = 0
            let playlist = HlsParser.parse(text, playlistURL: playlistURL)
            if startSequence < 0 { startSequence = playlist.mediaSequence }

            if !mapWritten, let mapURI = playlist.mapURI {
                let currentControl = control
                if let writtenBytes = try? await Downloader.appendFile(
                    url: mapURI,
                    headers: headers,
                    to: target,
                    cancelled: { currentControl.isInterrupted }
                ) {
                    bytes += writtenBytes
                    mapWritten = true
                }
            }

            let nextSequence = startSequence + Int64(written)
            var progressed = false
            for segment in playlist.segments {
                let sequence = playlist.mediaSequence + Int64(segment.index)
                if sequence < nextSequence { continue }
                while control.paused && !control.isInterrupted {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                }
                if control.cancelled { return .cancelled }
                if control.stopped { return .userStopped }
                do {
                    let before = fileSize(target)
                    try await HlsDownloader.appendSegment(
                        segment,
                        deviceSequence: sequence,
                        headers: headers,
                        to: target,
                        control: control,
                        keyCache: &keyCache
                    )
                    let after = fileSize(target)
                    bytes += max(0, after - before)
                    written += 1
                    seconds += segment.duration
                    progressed = true
                    onUpdate(written, seconds, bytes)
                } catch is CancellationError {
                    return control.cancelled ? .cancelled : .userStopped
                } catch {
                    failures += 1
                    if failures > 12 { return .streamEnded }
                    break
                }
            }
            if playlist.endList { return .streamEnded }
            let waitMs = progressed ? 400 : max(800, min(3000, playlist.targetDuration * 500))
            try? await Task.sleep(nanoseconds: UInt64(waitMs) * 1_000_000)
        }
    }

    private func fileSize(_ url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    }
}

// MARK: - 探测播放列表（判断直播/点播 + 变体）

public struct PlaylistProbe {
    public var endList: Bool
    public var variants: [HlsParser.Variant]
}

public enum PlaylistProber {
    public static func probe(url: String, headers: [String: String]) async -> PlaylistProbe? {
        guard let text = try? await Http.text(url, headers: headers, retries: 1) else { return nil }
        guard text.contains("#EXTM3U") else { return nil }
        var endList = text.contains("#EXT-X-ENDLIST")
        let variants = HlsParser.variants(text, playlistURL: url)
        if let first = variants.first,
           let variantText = try? await Http.text(first.url, headers: headers, retries: 1) {
            endList = variantText.contains("#EXT-X-ENDLIST")
        }
        return PlaylistProbe(endList: endList, variants: variants)
    }
}
