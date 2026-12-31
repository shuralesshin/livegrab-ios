import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showLog = false
    @State private var logText = ""
    @State private var pickerTarget: PickerTarget = .none
    @State private var hint = ""
    @State private var tempSaveTreeName = ""

    private enum PickerTarget { case none, folder, cookieFile }

    private var showFolderPicker: Binding<Bool> {
        Binding(
            get: { pickerTarget == .folder },
            set: { if !$0 { pickerTarget = .none } }
        )
    }

    private var showCookiePicker: Binding<Bool> {
        Binding(
            get: { pickerTarget == .cookieFile },
            set: { if !$0 { pickerTarget = .none } }
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                saveLocationCard
                permissionCard
                bubbleCard
                qualityCard
                audioCard
                cookieImportCard
                cookieCards
                concurrencyCard
                appearanceCard
                behaviorCard
                logCard
                aboutCard
            }
            .padding(20)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("设置")
        .fileImporter(
            isPresented: showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleFolderPick(result)
        }
        .fileImporter(
            isPresented: showCookiePicker,
            allowedContentTypes: [.plainText, .text, .data],
            allowsMultipleSelection: false
        ) { result in
            handleCookieFile(result)
        }
        .sheet(isPresented: $showLog) {
            NavigationStack {
                ScrollView {
                    Text(logText.isEmpty ? "（还没有日志）" : logText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .navigationTitle("运行日志")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("关闭") { showLog = false }
                    }
                }
            }
        }
    }

    // MARK: 保存位置

    private var saveLocationCard: some View {
        SectionCard("保存位置") {
            Text(store.settings.saveFolderName.isEmpty
                 ? "文件 App → 我的 iPad → 流光下载器"
                 : "自定义文件夹：\(store.settings.saveFolderName)")
                .font(.subheadline)
            HStack {
                Button("选择文件夹") { pickerTarget = .folder }
                Button("恢复默认") {
                    store.updateSettings {
                        $0.saveFolderBookmark = ""
                        $0.saveFolderName = ""
                    }
                    hint = "已恢复为 App 的「文件」目录"
                }
                .foregroundStyle(.red)
            }
            .font(.footnote)
            if !hint.isEmpty {
                Text(hint).font(.caption2).foregroundStyle(Color.accentColor)
            }
            Text("成品会出现在你选的文件夹里，也可以从「任务」页直接分享出去。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 权限

    private var permissionCard: some View {
        SectionCard("权限") {
            row("通知权限", PermsSnapshot.notificationsGranted ? "已授权" : "未授权")
            HStack {
                Button("申请通知权限") { LocalNotify.requestPermission() }
                Button("打开系统设置") { openSystemSettings() }
            }
            .font(.footnote)
            Divider()
            Text("iOS 采用沙盒模型：没有「所有文件访问权限」，写入位置通过上面的「选择文件夹」授权，或保存到 App 自己的「文件」目录。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 悬浮球

    private var bubbleCard: some View {
        SectionCard("悬浮球") {
            Toggle("显示悬浮球", isOn: Binding(
                get: { store.settings.bubbleEnabled },
                set: { value in store.updateSettings { $0.bubbleEnabled = value } }
            ))
            Text("iOS 不允许覆盖其他 App，这是应用内的快捷入口：右下角小球，点开是粘贴 + 解析 + 任务控制。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 清晰度

    private var qualityCard: some View {
        SectionCard("默认清晰度") {
            FlowLayout(spacing: 8) {
                ForEach(QualityTiers.all) { tier in
                    TagChip(text: tier.label, selected: store.settings.defaultQuality == tier.id) {
                        store.updateSettings { $0.defaultQuality = tier.id }
                    }
                }
            }
            Text("新任务默认用这一档；解析页可以临时改。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 音频

    private var audioCard: some View {
        SectionCard("音频") {
            FlowLayout(spacing: 8) {
                ForEach([320, 192, 128, 96], id: \.self) { bitrate in
                    TagChip(text: "\(bitrate)k", selected: store.settings.audioBitrate == bitrate) {
                        store.updateSettings { $0.audioBitrate = bitrate }
                    }
                }
            }
            Text("音频格式").font(.subheadline.weight(.semibold)).padding(.top, 4)
            FlowLayout(spacing: 8) {
                TagChip(text: "M4A（AAC）", selected: true) { }
                TagChip(text: "MP3（iOS 不支持）", selected: false, enabled: false) { }
            }
            Text("iOS 系统只提供 AAC 编码器，没有 MP3 编码；想要 MP3 请用 Android 版。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Cookie 导入

    private var cookieImportCard: some View {
        SectionCard("导入 Cookie 文件") {
            Text("选一个文本文件，每行写 `平台=Cookie`，可一次导入五个平台：bilibili= / douyin= / huya= / kuaishou= / generic=。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("选择文件并导入") { pickerTarget = .cookieFile }
                .font(.footnote)
        }
    }

    // MARK: 各平台 Cookie

    private var cookieCards: some View {
        Group {
            cookieCard("B站 Cookie", placeholder: "SESSDATA=…; bili_jct=…",
                       text: Binding(get: { store.settings.biliCookie },
                                     set: { v in store.updateSettings { $0.biliCookie = v } }))
            cookieCard("抖音 Cookie", placeholder: "sessionid=…; sid_tt=…; ttwid=…",
                       text: Binding(get: { store.settings.douyinCookie },
                                     set: { v in store.updateSettings { $0.douyinCookie = v } }))
            cookieCard("虎牙 Cookie（可选）", placeholder: "yyuid=…; udb_uid=…",
                       text: Binding(get: { store.settings.huyaCookie },
                                     set: { v in store.updateSettings { $0.huyaCookie = v } }))
            cookieCard("快手 Cookie（短视频需要）", placeholder: "kuaishou.server.webday7_st=…; did=…",
                       text: Binding(get: { store.settings.kuaishouCookie },
                                     set: { v in store.updateSettings { $0.kuaishouCookie = v } }))
            cookieCard("其他站点 Cookie（可选）", placeholder: "任意网页的 Cookie，通用识别与嗅探时会带上",
                       text: Binding(get: { store.settings.genericCookie },
                                     set: { v in store.updateSettings { $0.genericCookie = v } }))
        }
    }

    private func cookieCard(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        SectionCard(title) {
            TextEditor(text: text)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 84, maxHeight: 140)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 13)
                            .allowsHitTesting(false)
                    }
                }
            HStack {
                Button("保存") { Log.shared.info("已保存 \(title)") }
                Button("清除") { text.wrappedValue = "" }
                    .foregroundStyle(.red)
            }
            .font(.footnote)
        }
    }

    // MARK: 并发

    private var concurrencyCard: some View {
        SectionCard("并发任务") {
            FlowLayout(spacing: 8) {
                ForEach([1, 2, 3], id: \.self) { value in
                    TagChip(text: "\(value)", selected: store.settings.concurrency == value) {
                        store.updateSettings { $0.concurrency = value }
                        store.engine.pump()
                    }
                }
            }
            Text("最多同时运行 \(store.settings.concurrency) 个任务，其余排队。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 外观

    private var appearanceCard: some View {
        SectionCard("外观") {
            FlowLayout(spacing: 8) {
                TagChip(text: "跟随系统", selected: store.settings.theme == "auto") {
                    store.updateSettings { $0.theme = "auto" }
                }
                TagChip(text: "浅色", selected: store.settings.theme == "light") {
                    store.updateSettings { $0.theme = "light" }
                }
                TagChip(text: "深色", selected: store.settings.theme == "dark") {
                    store.updateSettings { $0.theme = "dark" }
                }
            }
            Text("深色是本 App 的主色调，暗光下更省电。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 行为

    private var behaviorCard: some View {
        SectionCard("行为") {
            Toggle("保持唤醒（录制/下载时不息屏）", isOn: Binding(
                get: { store.settings.keepAwake },
                set: { value in
                    store.updateSettings { $0.keepAwake = value }
                    store.engine.pump()
                }
            ))
            Toggle("任务结束时通知我", isOn: Binding(
                get: { store.settings.notifyOnFinish },
                set: { value in
                    store.updateSettings { $0.notifyOnFinish = value }
                    if value { LocalNotify.requestPermission() }
                }
            ))
            Toggle("模拟数据（不联网也能跑通全流程）", isOn: Binding(
                get: { store.settings.mockMode },
                set: { value in store.updateSettings { $0.mockMode = value } }
            ))
        }
    }

    // MARK: 日志 / 关于

    private var logCard: some View {
        SectionCard("运行日志") {
            HStack {
                Button("查看日志") {
                    logText = Log.shared.snapshot()
                    showLog = true
                }
                Button("清空日志") { Log.shared.clear() }
                    .foregroundStyle(.red)
            }
            .font(.footnote)
        }
    }

    private var aboutCard: some View {
        SectionCard("关于") {
            row("版本", "1.1.0")
            row("隐私", "只在本机处理，Cookie 只存本机")
            Text("请只下载 / 录制自己拥有版权、已获授权或平台允许保存的内容。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 工具

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func handleFolderPick(_ result: Result<[URL], Error>) {
        pickerTarget = .none
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let saved = OutputStore.rememberFolder(url)
            store.updateSettings {
                $0.saveFolderBookmark = saved.bookmark
                $0.saveFolderName = saved.name
            }
            hint = "已切换到：\(saved.name)"
            Log.shared.info("保存目录切换为 \(url.path)")
        case .failure(let error):
            hint = "选择文件夹失败：\(error.localizedDescription)"
        }
    }

    private func handleCookieFile(_ result: Result<[URL], Error>) {
        pickerTarget = .none
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                hint = "读取文件失败，请确认是 UTF-8 文本"
                return
            }
            let mapping = CookieFileImporter.parse(text)
            let settingsValues = mapping
            Task { @MainActor in
                let applied = CookieFileImporter.apply(settingsValues, to: store)
                hint = applied.isEmpty
                    ? "没有识别到可导入的行（格式：平台=Cookie）"
                    : "已导入：\(applied.joined(separator: "、"))"
            }
        case .failure(let error):
            hint = "选择文件失败：\(error.localizedDescription)"
        }
    }
}

/// 解析 `平台=Cookie` 文本并写入设置
public enum CookieFileImporter {
    /// 纯解析：不触碰 UI，任何线程都能调用
    public static func parse(_ text: String) -> [String: String] {
        var mapping: [String: String] = [:]
        for rawLine in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let separator = line.firstIndex(of: "=") else { continue }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            if value.isEmpty { continue }
            if ["bilibili", "douyin", "huya", "kuaishou", "generic"].contains(key) {
                mapping[key] = value
            }
        }
        return mapping
    }

    @MainActor
    public static func apply(_ mapping: [String: String], to store: AppStore) -> [String] {
        var applied: [String] = []
        store.updateSettings { settings in
            if let v = mapping["bilibili"] { settings.biliCookie = v; applied.append("B站") }
            if let v = mapping["douyin"] { settings.douyinCookie = v; applied.append("抖音") }
            if let v = mapping["huya"] { settings.huyaCookie = v; applied.append("虎牙") }
            if let v = mapping["kuaishou"] { settings.kuaishouCookie = v; applied.append("快手") }
            if let v = mapping["generic"] { settings.genericCookie = v; applied.append("其他") }
        }
        return applied
    }
}

/// 权限快照（通知）
public enum PermsSnapshot {
    public static var notificationsGranted: Bool {
        var granted = false
        let semaphore = DispatchSemaphore(value: 0)
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            granted = settings.authorizationStatus == .authorized
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 1.0)
        return granted
    }
}
