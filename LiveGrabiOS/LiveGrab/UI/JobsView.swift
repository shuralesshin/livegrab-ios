import SwiftUI
import UIKit
import AVKit

struct JobsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var previewController: UIDocumentInteractionController?
    @State private var playerItem: PlayerItem?

    private var sortedJobs: [Job] {
        store.jobs.sorted {
            if $0.state.isActive != $1.state.isActive { return $0.state.isActive }
            return $0.createdAt > $1.createdAt
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text("进行中 \(store.jobs.filter { $0.state.isActive }.count) · 已完成 \(store.jobs.filter { $0.state == .completed }.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("清空已完成") { store.clearFinished() }
                        .font(.footnote)
                        .disabled(store.jobs.allSatisfy { !$0.state.isFinished })
                }
                if sortedJobs.isEmpty {
                    EmptyHint(text: "还没有任务，去「下载」页粘贴一个链接吧")
                }
                ForEach(sortedJobs) { job in
                    jobCard(job)
                }
            }
            .padding(20)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("任务")
        .sheet(isPresented: $showShare) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
        .sheet(item: $playerItem) { item in
            NavigationStack {
                VideoPlayer(player: AVPlayer(url: item.url))
                    .ignoresSafeArea()
                    .navigationTitle("预览")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { playerItem = nil }
                        }
                    }
            }
        }
    }

    private func jobCard(_ job: Job) -> some View {
        SectionCard {
            HStack(alignment: .top, spacing: 12) {
                Thumbnail(url: job.thumbnail, width: 80, height: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text(job.title).font(.headline).lineLimit(1)
                    Text("\(job.platformName) · \(job.displayQuality) · \(job.isLive ? "直播" : "视频")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusPill(text: JobPalette.text(for: job), color: JobPalette.color(for: job.state))
            }

            ProgressBar(value: job.progress, color: .accentColor, height: 8)

            if job.saveProgress >= 0 || job.phase == Phase.saving {
                HStack(spacing: 8) {
                    ProgressBar(value: job.saveProgress, color: .green, height: 6)
                    Text(job.saveProgress >= 0 ? "保存 \(Int(job.saveProgress * 100))%" : "保存中…")
                        .font(.caption2)
                        .foregroundStyle(.green)
                        .frame(width: 76, alignment: .trailing)
                }
            }

            HStack(spacing: 12) {
                Text("\(formatBytes(job.bytesDone)) / \(job.bytesTotal > 0 ? formatBytes(job.bytesTotal) : "--")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if job.state == .running && !job.isLive && job.speed > 0 {
                    Text(formatSpeed(job.speed)).font(.caption).foregroundStyle(.secondary)
                }
                if job.isLive && (job.recordSeconds > 0 || job.state.isActive) {
                    Text("已录 \(formatRecordTime(job.recordSeconds))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !job.resolutionNote.isEmpty {
                Text(job.resolutionNote).font(.caption2).foregroundStyle(.secondary)
            }
            if !job.error.isEmpty {
                Text(job.error).font(.caption2).foregroundStyle(.red)
            }

            HStack(spacing: 14) {
                if job.isLive && job.state.isActive {
                    Button(job.paused ? "继续" : "暂停") { _ = store.engine.togglePause(job.id) }
                    Button("停止并保存") { store.engine.stop(job.id) }
                        .foregroundStyle(.red)
                }
                if !job.isLive && (job.state == .running || job.state == .queued) {
                    Button("取消") { store.engine.cancel(job.id) }
                        .foregroundStyle(.red)
                }
                if job.state == .completed, !job.outputURL.isEmpty {
                    Button("播放") {
                        let url = URL(fileURLWithPath: job.outputURL)
                        if FileManager.default.fileExists(atPath: url.path) { playerItem = PlayerItem(url: url) }
                    }
                    Button("打开") { open(job) }
                    Button("分享") {
                        let url = URL(fileURLWithPath: job.outputURL)
                        if FileManager.default.fileExists(atPath: url.path) {
                            shareURL = url
                            showShare = true
                        }
                    }
                }
                if job.state == .failed || job.state == .cancelled {
                    Button("重试") { store.engine.retry(job.id) }
                }
                if job.state == .queued {
                    Button {
                        store.engine.move(job.id, up: true)
                    } label: { Image(systemName: "arrow.up") }
                    Button {
                        store.engine.move(job.id, up: false)
                    } label: { Image(systemName: "arrow.down") }
                }
                Spacer()
                Button("删除") { store.engine.remove(job.id) }
                    .foregroundStyle(.red)
            }
            .font(.footnote)
        }
    }

    private func open(_ job: Job) {
        let url = URL(fileURLWithPath: job.outputURL)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let controller = UIDocumentInteractionController(url: url)
        previewController = controller
        controller.presentPreview(animated: true)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct PlayerItem: Identifiable {
    let id = UUID()
    let url: URL
}
