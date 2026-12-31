import Foundation

/// 通用网页识别：把任意网页当成「可能含视频/直播」的页面来扫
public enum GenericApi {
    public static let protocolHLS = "hls"
    public static let protocolFile = "file"

    public struct Media {
        public var url: String
        public var protocolName: String
        public var ext: String
        public var label: String
        public var height: Int
        public var bandwidth: Int64
        public var live: Bool
    }

    public struct GenericResult {
        public var pageURL: String
        public var title: String
        public var author: String
        public var cover: String
        public var durationSec: Double?
        public var medias: [Media]
        public var note: String
    }

    private static let mediaExts = ["mp4", "m3u8", "flv", "webm", "mov", "m4v", "mp3", "m4a", "aac", "ogg", "ts"]

    public static func headers(cookie: String) -> [String: String] {
        var map = [
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.7"
        ]
        if !cookie.isEmpty { map["Cookie"] = cookie }
        return map
    }

    /// 输入本身就是媒体直链
    public static func directMedia(_ url: String) -> Media? {
        let clean = url.components(separatedBy: "#").first ?? url
        let lower = clean.lowercased()
        guard let ext = mediaExts.first(where: { lower.contains(".\($0)") }) else { return nil }
        let isHLS = ext == "m3u8"
        return Media(
            url: clean,
            protocolName: isHLS ? protocolHLS : protocolFile,
            ext: ext,
            label: isHLS ? "HLS 直播/点播（直链）" : "原始文件（直链）",
            height: 0,
            bandwidth: 0,
            live: false
        )
    }

    public static func analyze(pageURL: String, cookie: String = "") async throws -> GenericResult {
        if let direct = directMedia(pageURL) {
            if let probe = await PlaylistProber.probe(url: direct.url, headers: headers(cookie: cookie)) {
                let live = !probe.endList
                let medias: [Media]
                if probe.variants.isEmpty {
                    var single = direct
                    single.live = live
                    medias = [single]
                } else {
                    medias = probe.variants
                        .map { variant in
                            Media(
                                url: variant.url,
                                protocolName: protocolHLS,
                                ext: "m3u8",
                                label: variant.label,
                                height: variant.height,
                                bandwidth: Int64(variant.bandwidth),
                                live: live
                            )
                        }
                        .sorted { $0.height > $1.height }
                }
                return GenericResult(
                    pageURL: pageURL,
                    title: URL(string: direct.url)?.lastPathComponent ?? "网页媒体",
                    author: "",
                    cover: "",
                    durationSec: nil,
                    medias: medias,
                    note: live
                        ? "这是一个直播播放列表，会用「录制」的方式保存。"
                        : "这是一个 HLS 点播播放列表（共 \(medias.count) 个清晰度），下载完会自动封装成 MP4。"
                )
            }
            return GenericResult(
                pageURL: pageURL,
                title: URL(string: direct.url)?.lastPathComponent ?? "网页媒体",
                author: "",
                cover: "",
                durationSec: nil,
                medias: [direct],
                note: "这是一个直链媒体，直接下载保存。"
            )
        }

        let (finalURL, html) = try await Http.follow(pageURL)
        if html.isEmpty { throw SourceError("这个页面没有返回内容。") }

        let meta = metaTags(html)
        let title = (meta["og:title"] ?? firstCapture(html, #"<title>([^<]{0,200})</title>"#) ?? "网页媒体")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cover = meta["og:image"] ?? ""
        let author = meta["og:site_name"] ?? ""
        let duration = findDuration(html)

        var candidates = Set<String>()
        for key in ["og:video", "og:video:url", "og:video:secure_url", "twitter:player:stream"] {
            if let value = meta[key], value.hasPrefix("http"), !value.contains("embed") {
                candidates.insert(value)
            }
        }
        for match in allMatches(html, #"<(?:video|source|audio)[^>]+(?:src|data-src|data-url)=["']([^"']+)["']"#) {
            candidates.insert(HlsParser.resolve(finalURL, unescape(match)))
        }
        let unescaped = unescape(html)
        for match in allMatches(unescaped, #""(?:url|src|playUrl|play_url|videoUrl|video_url|file|m3u8|hls|streamUrl|stream_url|contentUrl|mediaUrl)"\s*:\s*"([^"]{8,400})""#) {
            candidates.insert(HlsParser.resolve(finalURL, match))
        }
        if let regex = try? NSRegularExpression(
            pattern: #"https?://[^\s"'<>\\]{6,400}?\.(?:mp4|m3u8|flv|webm|mov|m4v|mp3|m4a|aac|ogg|ts)(?:[?#][^\s"'<>\\]{0,300})?"#,
            options: [.caseInsensitive]
        ) {
            for match in regex.matches(in: unescaped, range: NSRange(unescaped.startIndex..., in: unescaped)) {
                if let range = Range(match.range, in: unescaped) {
                    candidates.insert(String(unescaped[range]))
                }
            }
        }

        // 一层 iframe
        let iframes = Array(Set(allMatches(html, #"<iframe[^>]+src=["']([^"']+)["']"#)
            .map { HlsParser.resolve(finalURL, unescape($0)) }
            .filter { $0.hasPrefix("http") }))
            .prefix(3)
        for iframe in iframes {
            guard let (iframeFinal, iframeHTML) = try? await Http.follow(iframe), !iframeHTML.isEmpty else { continue }
            let iframeUnescaped = unescape(iframeHTML)
            for match in allMatches(iframeUnescaped, #""(?:url|src|playUrl|videoUrl|file|m3u8|streamUrl|contentUrl)"\s*:\s*"([^"]{8,400})""#) {
                candidates.insert(HlsParser.resolve(iframeFinal, match))
            }
            if let regex = try? NSRegularExpression(pattern: #"https?://[^\s"'<>\\]{6,400}\.(?:mp4|m3u8|flv|webm|ts)(?:[?#][^\s"'<>\\]{0,300})?"#, options: [.caseInsensitive]) {
                for match in regex.matches(in: iframeUnescaped, range: NSRange(iframeUnescaped.startIndex..., in: iframeUnescaped)) {
                    if let range = Range(match.range, in: iframeUnescaped) {
                        candidates.insert(String(iframeUnescaped[range]))
                    }
                }
            }
        }

        let cleaned = candidates
            .map { $0.replacingOccurrences(of: "&amp;", with: "&") }
            .filter { value in mediaExts.contains { value.lowercased().contains(".\($0)") } }
            .prefix(24)
        if cleaned.isEmpty {
            throw SourceError(
                "这个页面里没有找到可直接下载的视频/直播地址。常见原因：地址由 JS 计算或需要签名、" +
                "或内容需要登录。可以试试「网页嗅探」，或者直接粘贴 m3u8 / mp4 直链。"
            )
        }

        var medias: [Media] = []
        for candidate in cleaned {
            if candidate.contains(".m3u8") {
                if let probe = await PlaylistProber.probe(url: candidate, headers: headers(cookie: cookie)) {
                    if probe.variants.isEmpty {
                        medias.append(
                            Media(
                                url: candidate, protocolName: protocolHLS, ext: "m3u8",
                                label: probe.endList ? "HLS 点播" : "HLS 直播",
                                height: 0, bandwidth: 0, live: !probe.endList
                            )
                        )
                    } else {
                        for variant in probe.variants {
                            medias.append(
                                Media(
                                    url: variant.url, protocolName: protocolHLS, ext: "m3u8",
                                    label: variant.label, height: variant.height,
                                    bandwidth: Int64(variant.bandwidth), live: !probe.endList
                                )
                            )
                        }
                    }
                }
            } else {
                let ext = mediaExts.first { candidate.lowercased().contains(".\($0)") } ?? "mp4"
                let audio = ["mp3", "m4a", "aac", "ogg"].contains(ext)
                medias.append(
                    Media(
                        url: candidate, protocolName: protocolFile, ext: ext,
                        label: audio ? "音频文件（\(ext.uppercased())）" : "文件（\(ext.uppercased())）",
                        height: 0, bandwidth: 0, live: false
                    )
                )
            }
        }
        var seen = Set<String>()
        let deduped = medias.filter { seen.insert($0.url).inserted }
            .sorted { lhs, rhs in
                if lhs.height != rhs.height { return lhs.height > rhs.height }
                if lhs.bandwidth != rhs.bandwidth { return lhs.bandwidth > rhs.bandwidth }
                return (lhs.protocolName == protocolHLS) && (rhs.protocolName != protocolHLS)
            }
            .prefix(16)
        if deduped.isEmpty { throw SourceError("找到了媒体地址，但都无法解析（可能是加密流或需要鉴权）。") }

        let hasLive = deduped.contains { $0.live }
        return GenericResult(
            pageURL: finalURL,
            title: title,
            author: author,
            cover: cover,
            durationSec: duration,
            medias: Array(deduped),
            note: "从网页里找到 \(deduped.count) 个媒体地址"
                + (hasLive ? "，其中包含直播流（会按「录制」保存）" : "")
                + "。只支持页面上真实存在的直链。"
        )
    }

    public static func media(for result: GenericResult, qualityID: String) -> Media {
        if qualityID.hasPrefix("h"), let height = Int(qualityID.dropFirst()) {
            if let match = result.medias.first(where: { $0.height == height }) { return match }
        }
        if qualityID.hasPrefix("m"), let index = Int(qualityID.dropFirst()),
           result.medias.indices.contains(index) {
            return result.medias[index]
        }
        let height = QualityTiers.height(of: qualityID)
        if height > 0 {
            return result.medias.first { $0.height > 0 && $0.height <= height } ?? result.medias.last!
        }
        return result.medias.first!
    }

    public static func label(of media: Media) -> String {
        if media.height > 0 { return qualityLabel(for: media.height) }
        return media.label.isEmpty ? "默认" : media.label
    }

    // MARK: 工具

    private static func unescape(_ html: String) -> String {
        html.replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\u002f", with: "/")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#x2F;", with: "/")
            .replacingOccurrences(of: "&#47;", with: "/")
    }

    private static func metaTags(_ html: String) -> [String: String] {
        var result: [String: String] = [:]
        let pattern = #"<meta[^>]+(?:property|name)=["'](og:video|og:video:url|og:video:secure_url|og:title|og:image|og:site_name|twitter:player:stream)["'][^>]*content=["']([^"']*)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return result }
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let keyRange = Range(match.range(at: 1), in: html),
                  let valueRange = Range(match.range(at: 2), in: html) else { continue }
            let key = String(html[keyRange]).lowercased()
            if result[key] == nil { result[key] = String(html[valueRange]) }
        }
        return result
    }

    private static func allMatches(_ text: String, _ pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[range])
        }
    }

    private static func firstCapture(_ text: String, _ pattern: String) -> String? {
        allMatches(text, pattern).first
    }

    private static func findDuration(_ html: String) -> Double? {
        for pattern in [#""duration"\s*:\s*"?(\d+(?:\.\d+)?)"?"#, #"itemprop=["']duration["'][^>]*content=["']([^"']+)["']"#] {
            if let value = allMatches(html, pattern).first, let number = Double(value), number > 0 {
                return number > 10000 ? number / 1000 : number
            }
        }
        return nil
    }
}
