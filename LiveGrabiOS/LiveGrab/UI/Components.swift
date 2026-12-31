import SwiftUI

// MARK: - 格式化

func formatBytes(_ bytes: Int64) -> String {
    if bytes <= 0 { return "0 B" }
    let units = ["B", "KB", "MB", "GB", "TB"]
    var value = Double(bytes)
    var unit = 0
    while value >= 1024 && unit < units.count - 1 {
        value /= 1024
        unit += 1
    }
    return unit == 0 ? "\(bytes) B" : String(format: "%.1f %@", value, units[unit])
}

func formatSpeed(_ bytesPerSecond: Int64) -> String {
    bytesPerSecond > 0 ? formatBytes(bytesPerSecond) + "/s" : "--"
}

func formatRecordTime(_ seconds: Int) -> String {
    let h = seconds / 3600
    let m = (seconds % 3600) / 60
    let s = seconds % 60
    return String(format: "%02d:%02d:%02d", h, m, s)
}

func formatDuration(_ seconds: Double?) -> String {
    guard let seconds, seconds > 0 else { return "--" }
    let total = Int(seconds)
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

func formatTime(_ timestamp: TimeInterval) -> String {
    guard timestamp > 0 else { return "--" }
    let formatter = DateFormatter()
    formatter.dateFormat = "MM-dd HH:mm"
    return formatter.string(from: Date(timeIntervalSince1970: timestamp))
}

// MARK: - 组件

struct SectionCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title).font(.headline)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// 自绘进度条：progress < 0 时显示来回滚动
struct ProgressBar: View {
    var value: Double
    var color: Color = .accentColor
    var height: CGFloat = 8
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                if value < 0 {
                    Capsule()
                        .fill(color.opacity(0.85))
                        .frame(width: geometry.size.width * 0.35)
                        .offset(x: phase * (geometry.size.width * 0.65))
                        .onAppear {
                            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: true)) {
                                phase = 1
                            }
                        }
                } else {
                    Capsule()
                        .fill(color)
                        .frame(width: max(2, geometry.size.width * min(1, max(0, value))))
                }
            }
        }
        .frame(height: height)
    }
}

struct TagChip: View {
    var text: String
    var selected: Bool = false
    var enabled: Bool = true
    var action: (() -> Void)?

    var body: some View {
        Button {
            action?()
        } label: {
            Text(text)
                .font(.footnote)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06),
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1)
                )
                .foregroundStyle(enabled ? (selected ? Color.accentColor : Color.primary) : Color.secondary)
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.5)
    }
}

struct Thumbnail: View {
    var url: String
    var width: CGFloat = 96
    var height: CGFloat = 54

    var body: some View {
        Group {
            if let target = URL(string: url), !url.isEmpty {
                AsyncImage(url: target) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var placeholder: some View {
        ZStack {
            Color.primary.opacity(0.08)
            Image(systemName: "play.rectangle").foregroundStyle(.secondary)
        }
    }
}

struct StatusPill: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }
}

struct EmptyHint: View {
    var text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

// MARK: - 状态色

enum JobPalette {
    static func color(for state: JobState) -> Color {
        switch state {
        case .queued: return .secondary
        case .running: return .blue
        case .processing, .stopping: return .orange
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .gray
        }
    }

    static func text(for job: Job) -> String {
        switch job.state {
        case .queued: return "排队中"
        case .running: return job.phase == Phase.record ? "录制中" : "下载中"
        case .processing, .stopping: return "保存中"
        case .completed: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }
}
