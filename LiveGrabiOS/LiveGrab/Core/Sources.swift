import Foundation

public struct Source {
    public var url: String
    public var platform: String
    public var kind: String
}

/// 链接识别与短链展开（与 Android 版逻辑一致）
public enum Sources {
    private static let urlPattern = #"https?://[^\s<>"'，。；、）】》]+"#
    private static let trailing = CharacterSet(charactersIn: ".,;:!?)]}>，。；：！？、）】》」』")

    private static let shortHosts: Set<String> = [
        "b23.tv", "bili2233.cn", "v.douyin.com", "v.iesdouyin.com", "iesdouyin.com",
        "v.kuaishou.com", "v.m.chenzhongtech.com"
    ]

    public static func extractFirstURL(_ text: String) throws -> String {
        let cleaned = text.replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { throw SourceError("请先粘贴一个链接。") }

        var url: String?
        if let regex = try? NSRegularExpression(pattern: urlPattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
           let range = Range(match.range, in: cleaned) {
            url = String(cleaned[range])
        } else if let regex = try? NSRegularExpression(pattern: #"^(?:[\w-]+\.)+[a-z]{2,}/"#, options: [.caseInsensitive]),
                  regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)) != nil {
            url = "https://" + (cleaned.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? cleaned)
        }
        guard var result = url else {
            throw SourceError("没有识别到有效链接，请粘贴以 http(s):// 开头的地址。")
        }
        while let last = result.last, String(last).rangeOfCharacter(from: trailing) != nil {
            result.removeLast()
        }
        return result
    }

    public static func normalize(_ text: String) async throws -> Source {
        var url = try extractFirstURL(text)
        if !url.lowercased().hasPrefix("http") { url = "https://" + url }
        var host = hostOf(url)
        if shortHosts.contains(host) {
            url = try await resolveShortLink(url)
            host = hostOf(url)
        }
        if host.hasSuffix("bilibili.com") || host.hasSuffix("b23.tv") {
            return sourceOf(canonicalBilibili(url))
        }
        if host.hasSuffix("douyin.com") || host.hasSuffix("iesdouyin.com") {
            return sourceOf(canonicalDouyin(url))
        }
        if host.hasSuffix("huya.com") {
            return sourceOf(canonicalHuya(url))
        }
        if host.hasSuffix("kuaishou.com") || host.hasSuffix("chenzhongtech.com") {
            return sourceOf(canonicalKuaishou(url))
        }
        return sourceOf(url)
    }

    private static func resolveShortLink(_ url: String) async throws -> String {
        var lastError: Error?
        for mobile in [false, true] {
            do {
                let (finalURL, body) = try await Http.follow(url, mobile: mobile)
                var candidates = [finalURL]
                let pattern = #"https?://(?:www\.)?(?:bilibili\.com/video/[A-Za-z0-9]+|live\.bilibili\.com/\d+|(?:www\.)?douyin\.com/(?:video|note)/\d+|live\.douyin\.com/\d+|(?:www\.)?iesdouyin\.com/share/video/\d+|(?:www\.)?huya\.com/[A-Za-z0-9]+|(?:www\.)?kuaishou\.com/short-video/[A-Za-z0-9_-]+|live\.kuaishou\.com/u/[A-Za-z0-9_-]+)"#
                if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                    for match in regex.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
                        if let range = Range(match.range, in: body) {
                            candidates.append(String(body[range]))
                        }
                    }
                }
                for candidate in candidates {
                    if shortHosts.contains(hostOf(candidate)) { continue }
                    if looksSupported(candidate) { return candidate }
                }
            } catch {
                lastError = error
            }
        }
        throw SourceError("短链接展开失败，请检查网络后重试，或直接粘贴跳转后的完整链接。（\(lastError?.localizedDescription ?? "")）")
    }

    private static func looksSupported(_ url: String) -> Bool {
        let pattern = #"(bilibili\.com/video/|live\.bilibili\.com/|douyin\.com/(video|note)/|live\.douyin\.com/|iesdouyin\.com/share/video/|huya\.com/[A-Za-z0-9]+|kuaishou\.com/(short-video|photo)/|live\.kuaishou\.com/u/)"#
        return url.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func canonicalBilibili(_ url: String) -> String {
        let host = hostOf(url)
        let path = pathOf(url)
        if host == "live.bilibili.com",
           let rid = capture(path, pattern: #"/(?:blanc/)?(\d+)"#) {
            return "https://live.bilibili.com/\(rid)"
        }
        if host.hasSuffix("bilibili.com"), let bv = capture(path, pattern: #"/video/([A-Za-z0-9]+)"#) {
            let page = queryOf(url)["p"]?.first ?? ""
            let suffix = (page.isEmpty || page == "1" || page == "0") ? "" : "?p=\(page)"
            return "https://www.bilibili.com/video/\(bv)\(suffix)"
        }
        return "https://\(host)\(path)"
    }

    private static func canonicalDouyin(_ url: String) -> String {
        let host = hostOf(url)
        let path = pathOf(url)
        let query = queryOf(url)
        if host == "live.douyin.com", let rid = capture(path, pattern: #"/(\d+)"#) {
            return "https://live.douyin.com/\(rid)"
        }
        if let modal = query["modal_id"]?.first, !modal.isEmpty, modal.allSatisfy({ $0.isNumber }) {
            return "https://www.douyin.com/video/\(modal)"
        }
        if let id = capture(path, pattern: #"/(?:video|note|share/video)/(\d+)"#) {
            return "https://www.douyin.com/video/\(id)"
        }
        if let webRid = query["web_rid"]?.first, !webRid.isEmpty, webRid.allSatisfy({ $0.isNumber }) {
            return "https://live.douyin.com/\(webRid)"
        }
        return "https://\(host)\(path)"
    }

    private static func canonicalHuya(_ url: String) -> String {
        let host = hostOf(url)
        let path = pathOf(url)
        if let rid = capture(path, pattern: #"^/([A-Za-z0-9]+)"#), rid != "l" {
            return "https://www.huya.com/\(rid)"
        }
        return "https://\(host)\(path)"
    }

    private static func canonicalKuaishou(_ url: String) -> String {
        let host = hostOf(url)
        let path = pathOf(url)
        if host.hasPrefix("live.") {
            if let user = capture(path, pattern: #"/u/([A-Za-z0-9_-]+)"#) {
                return "https://live.kuaishou.com/u/\(user)"
            }
            return "https://\(host)\(path)"
        }
        if let id = capture(path, pattern: #"/(?:short-video|photo)/([A-Za-z0-9_-]+)"#) {
            return "https://www.kuaishou.com/short-video/\(id)"
        }
        if let photoId = queryOf(url)["photoId"]?.first, !photoId.isEmpty {
            return "https://www.kuaishou.com/short-video/\(photoId)"
        }
        return "https://\(host)\(path)"
    }

    private static func sourceOf(_ url: String) -> Source {
        let host = hostOf(url)
        let path = pathOf(url)
        if host == "live.bilibili.com" { return Source(url: url, platform: kPlatformBilibili, kind: kKindLive) }
        if host == "live.douyin.com" { return Source(url: url, platform: kPlatformDouyin, kind: kKindLive) }
        if host.hasSuffix("huya.com") {
            let rid = capture(path, pattern: #"^/([A-Za-z0-9]+)"#)
            let kind = (rid != nil && rid != "l") ? kKindLive : "unknown"
            return Source(url: url, platform: kPlatformHuya, kind: kind)
        }
        if host.hasPrefix("live.") && host.hasSuffix("kuaishou.com") {
            return Source(url: url, platform: kPlatformKuaishou, kind: kKindLive)
        }
        if host.hasSuffix("kuaishou.com") || host.hasSuffix("chenzhongtech.com") {
            let isVideo = path.range(of: #"/(?:short-video|photo)/[A-Za-z0-9_-]+"#, options: .regularExpression) != nil
            return Source(url: url, platform: kPlatformKuaishou, kind: isVideo ? kKindVideo : "unknown")
        }
        if host.hasSuffix("bilibili.com") {
            let isVideo = path.range(of: #"/video/|/bangumi/play/"#, options: .regularExpression) != nil
            return Source(url: url, platform: kPlatformBilibili, kind: isVideo ? kKindVideo : "unknown")
        }
        if host.hasSuffix("douyin.com") || host.hasSuffix("iesdouyin.com") {
            let isVideo = path.range(of: #"/(?:video|note|share/video)/\d+"#, options: .regularExpression) != nil
            return Source(url: url, platform: kPlatformDouyin, kind: isVideo ? kKindVideo : "unknown")
        }
        return Source(url: url, platform: kPlatformOther, kind: "unknown")
    }

    // MARK: 取 ID

    public static func bilibiliLiveRid(_ url: String) -> String? {
        capture(url, pattern: #"live\.bilibili\.com/(?:blanc/)?(\d+)"#)
    }

    public static func bilibiliBv(_ url: String) -> String? {
        if let bv = capture(pathOf(url), pattern: #"/video/([A-Za-z0-9]+)"#) { return bv }
        return capture(url, pattern: #"[Bb][Vv]([A-Za-z0-9]{10})"#).map { "BV" + $0 }
    }

    public static func bilibiliPage(_ url: String) -> Int {
        Int(queryOf(url)["p"]?.first ?? "") ?? 1
    }

    public static func douyinAwemeID(_ url: String) -> String? {
        capture(url, pattern: #"/(?:video|note|share/video)/(\d+)"#)
    }

    public static func douyinLiveRid(_ url: String) -> String? {
        if let rid = capture(url, pattern: #"live\.douyin\.com/(\d+)"#) { return rid }
        return queryOf(url)["web_rid"]?.first
    }

    public static func huyaRoomID(_ url: String) -> String? {
        capture(url, pattern: #"huya\.com/([A-Za-z0-9]+)"#)
    }

    public static func kuaishouPhotoID(_ url: String) -> String? {
        capture(pathOf(url), pattern: #"/(?:short-video|photo)/([A-Za-z0-9_-]+)"#)
    }

    public static func kuaishouLiveUserID(_ url: String) -> String? {
        capture(url, pattern: #"live\.kuaishou\.com/u/([A-Za-z0-9_-]+)"#)
    }

    // MARK: 工具

    static func hostOf(_ url: String) -> String {
        guard let components = URLComponents(string: url) else { return "" }
        return (components.host ?? "").lowercased()
    }

    static func pathOf(_ url: String) -> String {
        guard let components = URLComponents(string: url) else { return "/" }
        return components.path.isEmpty ? "/" : components.path
    }

    public static func queryOf(_ url: String) -> [String: [String]] {
        guard let components = URLComponents(string: url), let items = components.queryItems else { return [:] }
        var result: [String: [String]] = [:]
        for item in items {
            result[item.name, default: []].append(item.value ?? "")
        }
        return result
    }

    public static func capture(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
              let group = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[group])
    }
}
