import XCTest
import LiveGrab
import CommonCrypto

final class HlsParserTests: XCTestCase {
    func testParsesSegmentsMapAndEndList() {
        let playlist = """
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-MEDIA-SEQUENCE:431476484
        #EXT-X-TARGETDURATION:1
        #EXT-X-MAP:URI="h1794896942.m4s"
        #EXTINF:1.00,abc
        431476484.m4s
        #EXTINF:1.00,def
        431476485.m4s
        #EXT-X-ENDLIST
        """
        let base = "https://d1--cn-gotcha104.bilivideo.com/live-bvc/1/index.m3u8?expires=1&sign=abc"
        let parsed = HlsParser.parse(playlist, playlistURL: base)
        XCTAssertEqual(parsed.mediaSequence, 431476484)
        XCTAssertEqual(parsed.targetDuration, 1)
        XCTAssertTrue(parsed.endList)
        XCTAssertEqual(parsed.segments.count, 2)
        XCTAssertEqual(parsed.segments[0].duration, 1.0, accuracy: 0.001)
        XCTAssertEqual(
            parsed.segments[0].url,
            "https://d1--cn-gotcha104.bilivideo.com/live-bvc/1/431476484.m4s?expires=1&sign=abc"
        )
        XCTAssertEqual(
            parsed.mapURI,
            "https://d1--cn-gotcha104.bilivideo.com/live-bvc/1/h1794896942.m4s?expires=1&sign=abc"
        )
    }

    func testParsesAESKeyAndByteRange() {
        let playlist = """
        #EXTM3U
        #EXT-X-MEDIA-SEQUENCE:7
        #EXT-X-KEY:METHOD=AES-128,URI="key.bin",IV=0x000102030405060708090A0B0C0D0E0F
        #EXT-X-BYTERANGE:1000@0
        #EXTINF:2.0,
        seg0.ts
        #EXT-X-BYTERANGE:500
        #EXTINF:2.0,
        seg0.ts
        #EXT-X-KEY:METHOD=NONE
        #EXTINF:2.0,
        seg1.ts
        """
        let parsed = HlsParser.parse(playlist, playlistURL: "https://cdn.example.com/v/index.m3u8")
        XCTAssertEqual(parsed.segments.count, 3)

        let first = parsed.segments[0]
        XCTAssertEqual(first.url, "https://cdn.example.com/v/seg0.ts")
        XCTAssertEqual(first.rangeLength, 1000)
        XCTAssertEqual(first.rangeOffset, 0)
        XCTAssertEqual(first.key?.encrypted, true)
        XCTAssertEqual(first.key?.uri, "https://cdn.example.com/v/key.bin")

        XCTAssertEqual(parsed.segments[1].rangeLength, 500)
        XCTAssertEqual(parsed.segments[1].rangeOffset, 1000)
        XCTAssertNil(parsed.segments[2].key)
    }

    func testMasterPlaylistVariants() {
        let master = """
        #EXTM3U
        #EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=2149280,RESOLUTION=1280x720,NAME="720"
        url_0/193039199_mp4_h264_aac_hd_7.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=246440,RESOLUTION=320x184
        url_2/193039199_mp4_h264_aac_ld_7.m3u8
        """
        let variants = HlsParser.variants(master, playlistURL: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")
        XCTAssertEqual(variants.count, 2)
        XCTAssertEqual(variants[0].height, 720)
        XCTAssertEqual(variants[0].bandwidth, 2149280)
        XCTAssertEqual(
            variants[1].url,
            "https://test-streams.mux.dev/x36xhzz/url_2/193039199_mp4_h264_aac_ld_7.m3u8"
        )
    }

    func testResolveRelativeAndAbsolute() {
        XCTAssertEqual(
            HlsParser.resolve("https://cdn.example.com/a/b/index.m3u8?token=1", "seg1.ts"),
            "https://cdn.example.com/a/b/seg1.ts?token=1"
        )
        XCTAssertEqual(
            HlsParser.resolve("https://cdn.example.com/a/b/index.m3u8?token=1", "/root/seg.ts"),
            "https://cdn.example.com/root/seg.ts?token=1"
        )
        XCTAssertEqual(
            HlsParser.resolve("https://cdn.example.com/a/index.m3u8", "https://other.example.com/x.ts"),
            "https://other.example.com/x.ts"
        )
    }
}

final class HlsCryptoTests: XCTestCase {
    func testHexToData() {
        let data = HlsCrypto.hexToData("000102030405060708090A0B0C0D0E0F")
        XCTAssertEqual(data?.count, 16)
        XCTAssertEqual(data?.first, 0)
        XCTAssertEqual(data?.last, 15)
        XCTAssertNil(HlsCrypto.hexToData("zz"))
    }

    func testAES128RoundTrip() throws {
        let key = Data(repeating: 0x11, count: 16)
        let iv = HlsCrypto.hexToData("000102030405060708090A0B0C0D0E0F")!
        let plain = Data("hello-livegrab".utf8)

        // 用 CommonCrypto 加密，再用 App 的解密逻辑还原
        var encrypted = Data(count: plain.count + kCCBlockSizeAES128)
        var length = 0
        let status = encrypted.withUnsafeMutableBytes { outBytes in
            plain.withUnsafeBytes { dataBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, key.count, ivBytes.baseAddress,
                            dataBytes.baseAddress, plain.count,
                            outBytes.baseAddress, plain.count + kCCBlockSizeAES128, &length
                        )
                    }
                }
            }
        }
        XCTAssertEqual(status, Int32(kCCSuccess))
        let decrypted = try HlsCrypto.decryptAES128(encrypted.prefix(length), key: key, iv: iv)
        XCTAssertEqual(String(decoding: decrypted, as: UTF8.self), "hello-livegrab")
    }

    func testIVDerivedFromSequence() {
        let key = HlsKey(method: "AES-128", uri: "k", iv: nil)
        let iv = HlsCrypto.resolveIV(key, sequence: 258)
        XCTAssertEqual(iv.count, 16)
        XCTAssertEqual(iv[14], 1)
        XCTAssertEqual(iv[15], 2)
    }
}

final class SourcesTests: XCTestCase {
    func testExtractFirstURLFromShareText() throws {
        let text = "3.14 复制打开抖音，看看【某某的作品】 https://www.douyin.com/video/6961737553342991651 复制此链接"
        let url = try Sources.extractFirstURL(text)
        XCTAssertEqual(url, "https://www.douyin.com/video/6961737553342991651")
    }

    func testExtractStripsChinesePunctuation() throws {
        let url = try Sources.extractFirstURL("看这个 https://www.bilibili.com/video/BV1xx411c7mD，很好看")
        XCTAssertEqual(url, "https://www.bilibili.com/video/BV1xx411c7mD")
    }

    func testExtractRejectsPlainText() {
        XCTAssertThrowsError(try Sources.extractFirstURL("这只是一段没有链接的文字"))
    }

    func testNormalizeBilibiliVideo() async throws {
        let source = try await Sources.normalize("https://www.bilibili.com/video/BV1xx411c7mD?spm_id_from=333.1007&p=2")
        XCTAssertEqual(source.platform, kPlatformBilibili)
        XCTAssertEqual(source.kind, kKindVideo)
        XCTAssertTrue(source.url.contains("BV1xx411c7mD"))
        XCTAssertEqual(Sources.bilibiliPage(source.url), 2)
    }

    func testNormalizeBilibiliLive() async throws {
        let source = try await Sources.normalize("https://live.bilibili.com/blanc/21144080?broadcast_type=0")
        XCTAssertEqual(source.platform, kPlatformBilibili)
        XCTAssertEqual(source.kind, kKindLive)
        XCTAssertEqual(source.url, "https://live.bilibili.com/21144080")
        XCTAssertEqual(Sources.bilibiliLiveRid(source.url), "21144080")
    }

    func testNormalizeDouyinModalID() async throws {
        let source = try await Sources.normalize("https://www.douyin.com/discover?modal_id=7123456789012345678")
        XCTAssertEqual(source.platform, kPlatformDouyin)
        XCTAssertEqual(source.kind, kKindVideo)
        XCTAssertEqual(source.url, "https://www.douyin.com/video/7123456789012345678")
    }

    func testNormalizeHuyaAndKuaishou() async throws {
        let huya = try await Sources.normalize("https://www.huya.com/798")
        XCTAssertEqual(huya.platform, kPlatformHuya)
        XCTAssertEqual(huya.kind, kKindLive)
        XCTAssertEqual(Sources.huyaRoomID(huya.url), "798")

        let ks = try await Sources.normalize("https://www.kuaishou.com/short-video/3xwydr9rz3g9zaw?fid=1")
        XCTAssertEqual(ks.platform, kPlatformKuaishou)
        XCTAssertEqual(ks.kind, kKindVideo)
        XCTAssertEqual(Sources.kuaishouPhotoID(ks.url), "3xwydr9rz3g9zaw")
    }

    func testGenericPageFallsBackToOther() async throws {
        let source = try await Sources.normalize("https://example.com/watch?v=1")
        XCTAssertEqual(source.platform, kPlatformOther)
    }
}

final class QualityTests: XCTestCase {
    func testLabels() {
        XCTAssertEqual(qualityLabel(for: 2160), "4K")
        XCTAssertEqual(qualityLabel(for: 1080), "1080P")
        XCTAssertEqual(qualityLabel(for: 720), "720P")
        XCTAssertEqual(QualityTiers.height(of: "1080"), 1080)
        XCTAssertEqual(QualityTiers.height(of: "best"), 0)
        XCTAssertEqual(liveKeyLabel("FULL_HD1"), "原画")
        XCTAssertEqual(liveKeyLabel("qn10000"), "原画")
    }

    func testDisplayQuality() {
        var job = Job(id: "1", url: "https://example.com", title: "t")
        job.qualityID = "1080"
        XCTAssertEqual(job.displayQuality, "1080P")
        job.qualityID = "qn250"
        XCTAssertEqual(job.displayQuality, "超清")
        job.qualityID = "best"
        XCTAssertEqual(job.displayQuality, "最高画质")
    }
}

final class GenericExtractionTests: XCTestCase {
    func testDirectMediaDetection() {
        XCTAssertEqual(GenericApi.directMedia("https://x.com/a/b.mp4")?.protocolName, GenericApi.protocolFile)
        XCTAssertEqual(GenericApi.directMedia("https://x.com/live/index.m3u8?t=1")?.protocolName, GenericApi.protocolHLS)
        XCTAssertNil(GenericApi.directMedia("https://x.com/page.html"))
    }

    func testURLResolution() {
        XCTAssertEqual(
            HlsParser.resolve("https://x.com/a/page.html", "v/1.mp4"),
            "https://x.com/a/v/1.mp4"
        )
    }
}
