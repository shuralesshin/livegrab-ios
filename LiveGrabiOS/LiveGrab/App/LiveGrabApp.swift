import SwiftUI

@main
struct LiveGrabApp: App {
    @StateObject private var store: AppStore

    init() {
        _store = StateObject(wrappedValue: AppStore())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(store.engine)
                .environmentObject(store.monitorEngine)
                .preferredColorScheme(colorScheme)
                .onAppear {
                    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
                    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
                    Log.shared.info("App 启动 v\(version)(\(build))（iOS）")
                    store.monitorEngine.startAll()
                    store.engine.pump()
                }
        }
    }

    private var colorScheme: ColorScheme? {
        switch store.settings.theme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case download = "下载"
    case jobs = "任务"
    case monitors = "监控"
    case settings = "设置"
    case help = "说明"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .download: return "arrow.down.circle"
        case .jobs: return "list.bullet.rectangle"
        case .monitors: return "dot.radiowaves.left.and.right"
        case .settings: return "gearshape"
        case .help: return "info.circle"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selection: AppSection? = .download
    @State private var showBubble = false
    @State private var showGuide = false

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.icon).tag(section)
            }
            .navigationTitle("流光下载器")
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: Binding(
                        get: { store.settings.mockMode },
                        set: { value in store.updateSettings { $0.mockMode = value } }
                    )) {
                        Label("模拟数据", systemImage: "testtube.2")
                            .font(.footnote)
                    }
                    Text("v1.1.5 · 只在本地运行")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        } detail: {
            switch selection ?? .download {
            case .download:
                DownloadView()
            case .jobs:
                JobsView()
            case .monitors:
                MonitorsView()
            case .settings:
                SettingsView()
            case .help:
                HelpView()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if store.settings.bubbleEnabled {
                FloatingBall { showBubble.toggle() }
                    .padding(20)
            }
        }
        .sheet(isPresented: $showBubble) {
            QuickPanel()
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $showGuide) {
            GuideSheet {
                showGuide = false
                store.updateSettings { $0.guideSeen = true }
            }
        }
        .onAppear {
            LocalNotify.requestPermission()
            if !store.settings.guideSeen { showGuide = true }
        }
    }
}

/// 首次启动引导
struct GuideSheet: View {
    var onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("欢迎使用流光下载器")
                        .font(.largeTitle.bold())
                    Text("把喜欢的视频和直播，安静地留在自己的 iPad 上。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    step("1", "粘贴链接", "B站 / 抖音 / 虎牙 / 快手，或任意网页；一行一个可以批量。")
                    step("2", "解析并选清晰度", "视频+音频 = 带声音 MP4；只勾音频 = M4A。")
                    step("3", "去「任务」看进度", "完成后可以「播放」「打开」或「分享」。")
                    step("4", "直播间就点「开始录制」", "录到直播结束，或你点「停止并保存」。")

                    Divider()
                    Text("想先熟悉界面？到「设置」打开「模拟数据」，不联网也能把整套流程点一遍。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
            }
            .navigationTitle("开始")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始使用") { onClose() }
                }
            }
        }
    }

    private func step(_ index: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(index)
                .font(.headline)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// App 内的悬浮球（iOS 不允许覆盖其他 App，这里做成应用内快捷入口）
struct QuickPanel: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var message = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("粘贴链接") {
                    TextField("B站 / 抖音 / 虎牙 / 快手 / 任意网页", text: $text, axis: .vertical)
                        .lineLimit(2...4)
                }
                Section {
                    Button("解析并开始下载") {
                        Task {
                            do {
                                let result = try await Analyzer.analyze(text, settings: store.settings)
                                let job = store.engine.create(
                                    JobEngine.JobRequest(
                                        url: result.url,
                                        title: result.title,
                                        author: result.author,
                                        thumbnail: result.thumbnail,
                                        platform: result.platform,
                                        kind: result.kind,
                                        qualityID: result.defaultQuality,
                                        wantVideo: true,
                                        wantAudio: true,
                                        audioBitrate: store.settings.audioBitrate,
                                        extra: ""
                                    )
                                )
                                message = "已加入任务：\(job.title)"
                                text = ""
                            } catch {
                                message = error.localizedDescription
                            }
                        }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    if !message.isEmpty {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("当前任务") {
                    let active = store.jobs.filter { $0.state.isActive }
                    if active.isEmpty {
                        Text("没有进行中的任务").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(active) { job in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(job.title).font(.subheadline).lineLimit(1)
                                ProgressBar(value: job.progress, height: 6)
                                HStack {
                                    Text(job.isLive ? "录制 \(job.recordSeconds)s" : "\(Int(max(0, job.progress) * 100))%")
                                        .font(.caption2)
                                    Spacer()
                                    if job.isLive {
                                        Button(job.paused ? "继续" : "暂停") { _ = store.engine.togglePause(job.id) }
                                            .font(.caption)
                                        Button("停止并保存") { store.engine.stop(job.id) }
                                            .font(.caption)
                                    } else {
                                        Button("取消") { store.engine.cancel(job.id) }
                                            .font(.caption)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("快捷面板")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
