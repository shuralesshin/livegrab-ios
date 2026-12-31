import Foundation

/// HTTP 基础：URLSession + 桌面 UA + 重试
public enum Http {
    public static let desktopUA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    public static let mobileUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.2 Mobile/15E148 Safari/604.1"

    public static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 600
        config.httpAdditionalHeaders = ["Accept-Language": "zh-CN,zh;q=0.9,en;q=0.7"]
        return URLSession(configuration: config)
    }()

    public static func request(
        _ url: String,
        headers: [String: String] = [:],
        mobile: Bool = false
    ) -> URLRequest? {
        guard let target = URL(string: url) else { return nil }
        var request = URLRequest(url: target)
        request.httpMethod = "GET"
        request.setValue(mobile ? mobileUA : desktopUA, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers where !value.isEmpty {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return request
    }

    public static func text(
        _ url: String,
        headers: [String: String] = [:],
        mobile: Bool = false,
        retries: Int = 3
    ) async throws -> String {
        var lastError: Error?
        for attempt in 0..<max(1, retries) {
            do {
                guard let request = request(url, headers: headers, mobile: mobile) else {
                    throw SourceError("链接格式不正确：\(url)")
                }
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    let body = String(decoding: data.prefix(160), as: UTF8.self)
                        .replacingOccurrences(of: "\n", with: " ")
                    throw SourceError("HTTP \(http.statusCode) \(body)")
                }
                return String(decoding: data, as: UTF8.self)
            } catch {
                lastError = error
                if attempt < retries - 1 {
                    try? await Task.sleep(nanoseconds: UInt64(400_000_000 * (attempt + 1)))
                }
            }
        }
        throw SourceError("网络请求失败：\(lastError?.localizedDescription ?? "未知错误")")
    }

    public static func json(
        _ url: String,
        headers: [String: String] = [:],
        mobile: Bool = false,
        retries: Int = 3
    ) async throws -> [String: Any] {
        let body = try await text(url, headers: headers, mobile: mobile, retries: retries)
        guard let data = body.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SourceError("返回内容不是 JSON")
        }
        return object
    }

    /// 跟随跳转，返回最终地址与页面内容
    public static func follow(_ url: String, mobile: Bool = false) async throws -> (String, String) {
        guard let request = request(url, headers: [:], mobile: mobile) else {
            throw SourceError("链接格式不正确")
        }
        let (data, response) = try await session.data(for: request)
        let finalURL = response.url?.absoluteString ?? url
        return (finalURL, String(decoding: data, as: UTF8.self))
    }
}

/// 断点续传下载器
public enum Downloader {
    public static let bufferSize = 256 * 1024

    public static func download(
        url: String,
        headers: [String: String],
        to target: URL,
        retries: Int = 5,
        progress: @escaping (Int64, Int64) -> Void,
        cancelled: @escaping () -> Bool
    ) async throws {
        var lastError: Error?
        for attempt in 0..<max(1, retries) {
            if cancelled() { throw CancellationError() }
            do {
                try await downloadOnce(
                    url: url,
                    headers: headers,
                    to: target,
                    progress: progress,
                    cancelled: cancelled
                )
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                if attempt < retries - 1 {
                    try? await Task.sleep(nanoseconds: UInt64(600_000_000 * (attempt + 1)))
                }
            }
        }
        throw SourceError("下载失败：\(lastError?.localizedDescription ?? "未知错误")")
    }

    private static func downloadOnce(
        url: String,
        headers: [String: String],
        to target: URL,
        progress: @escaping (Int64, Int64) -> Void,
        cancelled: @escaping () -> Bool
    ) async throws {
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var existing: Int64 = 0
        if FileManager.default.fileExists(atPath: target.path) {
            existing = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value ?? 0
        }
        var requestHeaders = headers
        requestHeaders["Range"] = "bytes=\(existing)-"
        guard var request = Http.request(url, headers: requestHeaders) else {
            throw SourceError("链接格式不正确")
        }
        request.timeoutInterval = 30

        let (bytes, response) = try await Http.session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw SourceError("响应异常") }
        if http.statusCode == 416 {
            progress(existing, existing)
            return
        }
        if !(200..<300).contains(http.statusCode) {
            throw SourceError("HTTP \(http.statusCode)")
        }
        if http.statusCode == 200 && existing > 0 {
            try? FileManager.default.removeItem(at: target)
            existing = 0
        }
        let contentLength = http.expectedContentLength
        let total = contentLength > 0 ? existing + contentLength : 0

        if !FileManager.default.fileExists(atPath: target.path) {
            FileManager.default.createFile(atPath: target.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: target)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(max(0, existing)))

        var done = existing
        var buffer = Data()
        buffer.reserveCapacity(bufferSize)
        var lastReport = Date.distantPast
        progress(done, total)

        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= bufferSize {
                try handle.write(contentsOf: buffer)
                done += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if cancelled() { throw CancellationError() }
                if Date().timeIntervalSince(lastReport) > 0.25 {
                    lastReport = Date()
                    progress(done, total)
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            done += Int64(buffer.count)
        }
        progress(done, total > 0 ? total : done)
    }

    /// 追加到文件末尾（HLS 分片 / FLV 直播流）
    public static func appendFile(
        url: String,
        headers: [String: String],
        to target: URL,
        cancelled: @escaping () -> Bool,
        onBytes: @escaping (Int64) -> Void = { _ in }
    ) async throws -> Int64 {
        guard var request = Http.request(url, headers: headers) else {
            throw SourceError("链接格式不正确")
        }
        request.timeoutInterval = 30
        let (bytes, response) = try await Http.session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SourceError("HTTP 错误")
        }
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !FileManager.default.fileExists(atPath: target.path) {
            FileManager.default.createFile(atPath: target.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: target)
        defer { try? handle.close() }
        try handle.seekToEnd()

        var written: Int64 = 0
        var buffer = Data()
        buffer.reserveCapacity(bufferSize)
        var lastReport = Date.distantPast
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= bufferSize {
                try handle.write(contentsOf: buffer)
                written += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if cancelled() { throw CancellationError() }
                if Date().timeIntervalSince(lastReport) > 0.4 {
                    lastReport = Date()
                    onBytes(written)
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            written += Int64(buffer.count)
        }
        onBytes(written)
        return written
    }

    /// 小文件（分片 / 密钥）读进内存，支持 Range
    public static func bytes(
        url: String,
        headers: [String: String],
        rangeStart: Int64 = -1,
        rangeEnd: Int64 = -1
    ) async throws -> Data {
        var requestHeaders = headers
        if rangeStart >= 0 {
            requestHeaders["Range"] = rangeEnd >= rangeStart
                ? "bytes=\(rangeStart)-\(rangeEnd)"
                : "bytes=\(rangeStart)-"
        }
        guard var request = Http.request(url, headers: requestHeaders) else {
            throw SourceError("链接格式不正确")
        }
        request.timeoutInterval = 30
        var lastError: Error?
        for attempt in 0..<3 {
            do {
                let (data, response) = try await Http.session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw SourceError("响应异常") }
                if !(200..<300).contains(http.statusCode) { throw SourceError("HTTP \(http.statusCode)") }
                return data
            } catch {
                lastError = error
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: 300_000_000 * UInt64(attempt + 1))
                }
            }
        }
        throw SourceError("下载分片失败：\(lastError?.localizedDescription ?? "未知错误")")
    }
}
