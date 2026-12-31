import SwiftUI

struct DownloadView: View {
    @EnvironmentObject private var store: AppStore
    @State private var text = ""
    @State private var result: AnalyzeResult?
    @State private var error = ""
    @State private var notice = ""
    @State private var loading = false
    @State private var selectedQuality = "best"
    @State private var wantVideo = true
    @State private var wantAudio = true
    @State private var audioBitrate = 192
    @State private var monitorRoom = false
    @State private var showSniffer = false
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                mockToggle
                inputCard
                if let result {
                    resultCard(result)
                }
                hintCard
                Spacer(minLength: 24)
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("下载")
        .sheet(isPresented: $showSniffer) {
            WebSniffView(initialURL: text) { media, pageURL, referer, cookie, live in
                let extra = buildSniffExtra(media: media, pageURL: pageURL, referer: referer, cookie: cookie, live: live)
                let job = store.engine.create(
                    JobEngine.JobRequest(
                        url: pageURL.isEmpty ? media : pageURL,
                        title: "网页嗅探",
                        platform: kPlatformOther,
                        kind: live ? kKindLive : kKindVideo,
                        qualityID: "best",
                        wantVideo: true,
                        wantAudio: true,
                        audioBitrate: store.settings.audioBitrate,
                        extra: extra
                    )
                )
                notice = (live ? "已开始录制：" : "已加入下载：") + job.title
                showSniffer = false
            }
        }
    }

    // MARK: 区块

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("流光下载器")
                .font(.largeTitle.bold())
            Text("B站 / 抖音 / 虎牙 / 快手 / 任意网页 · 视频下载与直播录制")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mockToggle: some View {
        HStack {
            Toggle(isOn: Binding(
                get: { store.settings.mockMode },
                set: { value in store.updateSettings { $0.mockMode = value } }
            )) {
                Label("模拟数据（不联网跑通全流程）", systemImage: "testtube.2")
                    .font(.footnote)
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    private var inputCard: some View {
        SectionCard {
            TextField(
                "粘贴链接或整段分享文案；一行一个链接可批量加入（最多 10 条）",
                text: $text,
                axis: .vertical
            )
            .lineLimit(2...4)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focused)
            .onChange(of: text) { _ in
                error = ""
                notice = ""
            }

            HStack {
                // 用系统 PasteButton：由系统完成粘贴动作，不会弹「允许粘贴」
                PasteButton(payloadType: String.self) { strings in
                    guard let value = strings.first, !value.isEmpty else { return }
                    text = value
                    result = nil
                }
                .labelStyle(.titleOnly)
                .buttonStyle(.plain)
                .tint(Color.accentColor)
                Button("清空") {
                    text = ""
                    result = nil
                    error = ""
                    notice = ""
                }
                .disabled(text.isEmpty)
                Spacer()
                Button {
                    showSniffer = true
                } label: {
                    Label("网页嗅探", systemImage: "safari")
                }
            Button {
                Task { await analyze() }
            } label: {
                if loading {
                    ProgressView().controlSize(.small)
                } else {
                        Text(isBatch ? "批量解析" : "解析")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(loading || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !error.isEmpty {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
            if !notice.isEmpty {
                Text(notice).font(.footnote).foregroundStyle(Color.accentColor)
            }
            if store.settings.mockMode {
                Text("当前是「模拟数据」模式：解析与下载都走本地示例，不联网。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func resultCard(_ value: AnalyzeResult) -> some View {
        SectionCard {
            HStack(alignment: .top, spacing: 12) {
                Thumbnail(url: value.thumbnail, width: 120, height: 68)
                VStack(alignment: .leading, spacing: 6) {
                    Text(value.title).font(.headline).lineLimit(2)
                    Text(value.author.isEmpty ? value.platformName : "\(value.platformName) · \(value.author)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        StatusPill(text: value.platformName, color: Color.accentColor)
                        StatusPill(
                            text: value.isLive ? "直播" : "视频",
                            color: value.isLive ? .red : .blue
                        )
                        if let duration = value.duration, duration > 0 {
                            StatusPill(text: formatDuration(duration), color: .secondary)
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("清晰度").font(.subheadline.weight(.semibold))
                FlowLayout(spacing: 8) {
                    ForEach(chips(for: value)) { chip in
                        TagChip(text: chip.label, selected: selectedQuality == chip.id) {
                            selectedQuality = chip.id
                        }
                    }
                }
                Toggle("视频画面", isOn: $wantVideo)
                Toggle("音频声音", isOn: $wantAudio)
                if wantAudio {
                    Text("音频码率").font(.subheadline.weight(.semibold))
                    FlowLayout(spacing: 8) {
                        ForEach([320, 192, 128, 96], id: \.self) { bitrate in
                            TagChip(text: "\(bitrate)k", selected: audioBitrate == bitrate) {
                                audioBitrate = bitrate
                            }
                        }
                    }
                    Text("iOS 端音频输出为 M4A（AAC），系统不提供 MP3 编码。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if value.isLive {
                    Toggle("监控这个直播间（开播自动录、下播自动停）", isOn: $monitorRoom)
                }
                if !value.note.isEmpty {
                    Text(value.note).font(.caption).foregroundStyle(.secondary)
                }
            }

            Button {
                start(value)
            } label: {
                Text(value.isLive ? "开始录制" : "开始下载")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!wantVideo && !wantAudio)

            Text("保存到：文件 App / 我的 iPad / 流光下载器")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var hintCard: some View {
        Text("提示：需要签名或 DRM 的站点（YouTube、爱奇艺等）通用识别拿不到；" +
             "页面里 JS 算出来的地址用「网页嗅探」。")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 动作

    private func analyze() async {
        loading = true
        error = ""
        notice = ""
        if isBatch {
            let links = batchLinks
            var created = 0
            var failed: [String] = []
            for link in links {
                do {
                    let value = try await Analyzer.analyze(link, settings: store.settings)
                    _ = store.engine.create(
                        JobEngine.JobRequest(
                            url: value.url,
                            title: value.title,
                            author: value.author,
                            thumbnail: value.thumbnail,
                            platform: value.platform,
                            kind: value.kind,
                            qualityID: value.defaultQuality,
                            wantVideo: true,
                            wantAudio: true,
                            audioBitrate: store.settings.audioBitrate,
                            extra: "roomID=\(value.roomID)"
                        )
                    )
                    created += 1
                } catch {
                    failed.append(ErrorText.friendly(error.localizedDescription))
                }
            }
            notice = "批量加入 \(created) 个任务" + (failed.isEmpty ? "" : "，\(failed.count) 个失败：\(failed.first ?? "")")
            text = ""
            loading = false
            return
        }
        do {
            let value = try await Analyzer.analyze(text, settings: store.settings)
            result = value
            selectedQuality = value.defaultQuality
            wantVideo = true
            wantAudio = true
            audioBitrate = store.settings.audioBitrate
        } catch {
            Log.shared.error("解析失败 \(text.prefix(140)) :: \(error.localizedDescription)")
            self.error = ErrorText.friendly(error.localizedDescription)
            self.result = nil
        }
        loading = false
    }

    /// 一行一个链接时按批量处理
    private var batchLinks: [String] {
        let lines: [String] = text
            .split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
        let links: [String] = lines.filter { $0.hasPrefix("http") }
        return Array(links.prefix(10))
    }

    private var isBatch: Bool { batchLinks.count > 1 }

    private func start(_ value: AnalyzeResult) {
        let monitor = monitorRoom ? store.monitorEngine.add(
            MonitorEngine.MonitorRequest(
                url: value.url,
                title: value.title,
                thumbnail: value.thumbnail,
                platform: value.platform,
                roomID: value.roomID,
                qualityID: selectedQuality,
                wantVideo: wantVideo,
                wantAudio: wantAudio,
                audioBitrate: audioBitrate
            )
        ) : nil

        let extra = "roomID=\(value.roomID),bvid=\(value.bvid),awemeID=\(value.awemeID),photoID=\(value.photoID)"
        let job = store.engine.create(
            JobEngine.JobRequest(
                url: value.url,
                title: value.title,
                author: value.author,
                thumbnail: value.thumbnail,
                platform: value.platform,
                kind: value.kind,
                qualityID: selectedQuality,
                wantVideo: wantVideo,
                wantAudio: wantAudio,
                audioBitrate: audioBitrate,
                extra: extra,
                monitorID: monitor?.id ?? "",
                auto: false
            )
        )
        notice = "已加入任务：\(job.title)"
        result = nil
        text = ""
        monitorRoom = false
    }

    private func chips(for value: AnalyzeResult) -> [QualityOption] {
        if value.isLive && !value.liveQualities.isEmpty {
            return value.liveQualities.map { QualityOption(id: $0.id, label: $0.label, height: $0.height) }
        }
        if !value.qualities.isEmpty {
            return value.qualities
        }
        return QualityTiers.all
    }

    private func buildSniffExtra(media: String, pageURL: String, referer: String, cookie: String, live: Bool) -> String {
        var parts = [
            "media=" + JobEngine.encode(media),
            "referer=" + JobEngine.encode(referer.isEmpty ? pageURL : referer)
        ]
        if !cookie.isEmpty { parts.append("cookie=" + JobEngine.encode(cookie)) }
        parts.append("live=" + (live ? "1" : "0"))
        return parts.joined(separator: ",")
    }
}

/// 简单的流式布局（iOS 16 没有内置 FlowLayout）
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth + size.width > maxWidth, rowWidth > 0 {
                totalHeight += rowHeight + spacing
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        totalHeight += rowHeight
        return CGSize(width: maxWidth == .infinity ? rowWidth : maxWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
