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
                    Log.shared.info("App 启动 v1.0.0（iOS）")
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
                    Text("v1.0.0 · 只在本地运行")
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
            FloatingBall { showBubble.toggle() }
                .padding(20)
        }
        .sheet(isPresented: $showBubble) {
            QuickPanel()
                .presentationDetents([.medium])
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
