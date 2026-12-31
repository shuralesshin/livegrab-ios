import SwiftUI

struct MonitorsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                SectionCard("说明") {
                    Text("开播自动录、下播自动停。未开播约 40 秒检查一次，直播中约 18 秒。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if store.monitors.isEmpty {
                    EmptyHint(text: "还没有监控。在「下载」页解析直播间后勾选「监控这个直播间」。")
                }
                ForEach(store.monitors) { monitor in
                    SectionCard {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(monitor.title).font(.headline).lineLimit(2)
                                Text(monitor.platform.isEmpty ? "其他站点" : platformLabel(monitor.platform))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { monitor.enabled },
                                set: { store.monitorEngine.setEnabled(monitor.id, enabled: $0) }
                            ))
                            .labelsHidden()
                        }
                        HStack(spacing: 8) {
                            StatusPill(
                                text: monitor.statusText,
                                color: monitor.status == "recording" ? .green
                                    : (monitor.status == "error" ? .red : .secondary)
                            )
                            Text("最近检查 \(formatTime(monitor.lastCheck))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("移除") { store.monitorEngine.remove(monitor.id) }
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        if !monitor.error.isEmpty {
                            Text(monitor.error).font(.caption2).foregroundStyle(.red)
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("监控")
    }
}
