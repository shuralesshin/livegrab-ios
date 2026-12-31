import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showLog = false
    @State private var logText = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                SectionCard("保存位置") {
                    Text("文件 App → 我的 iPad → 流光下载器")
                        .font(.subheadline)
                    Text("成品会同时出现在系统「文件」里，可以直接分享或用其他 App 打开。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("打开发布目录说明") {
                        Log.shared.info("保存目录：\(OutputStore.documentsDirectory().path)")
                    }
                    .font(.footnote)
                }

                SectionCard("演示与调试") {
                    Toggle("模拟数据（不联网跑通全流程）", isOn: Binding(
                        get: { store.settings.mockMode },
                        set: { value in store.updateSettings { $0.mockMode = value } }
                    ))
                    Text("打开后：解析任意链接返回示例结果，下载用打包进 App 的 10 秒示例视频走真实保存流程。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                SectionCard("默认音质") {
                    Text("音频码率").font(.subheadline.weight(.semibold))
                    FlowLayout(spacing: 8) {
                        ForEach([320, 192, 128, 96], id: \.self) { bitrate in
                            TagChip(text: "\(bitrate)k", selected: store.settings.audioBitrate == bitrate) {
                                store.updateSettings { $0.audioBitrate = bitrate }
                            }
                        }
                    }
                    Text("iOS 只提供 AAC 编码，音频输出为 M4A。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                SectionCard("B站 Cookie") {
                    cookieEditor(
                        text: Binding(get: { store.settings.biliCookie }, set: { value in store.updateSettings { $0.biliCookie = value } }),
                        placeholder: "SESSDATA=…; bili_jct=…"
                    )
                    Text("1080P 高码率 / 2K / 4K 需要登录；只存在本机。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                SectionCard("抖音 Cookie") {
                    cookieEditor(
                        text: Binding(get: { store.settings.douyinCookie }, set: { value in store.updateSettings { $0.douyinCookie = value } }),
                        placeholder: "sessionid=…; sid_tt=…; ttwid=…"
                    )
                }

                SectionCard("虎牙 Cookie（可选）") {
                    cookieEditor(
                        text: Binding(get: { store.settings.huyaCookie }, set: { value in store.updateSettings { $0.huyaCookie = value } }),
                        placeholder: "yyuid=…; udb_uid=…"
                    )
                }

                SectionCard("快手 Cookie（短视频需要）") {
                    cookieEditor(
                        text: Binding(get: { store.settings.kuaishouCookie }, set: { value in store.updateSettings { $0.kuaishouCookie = value } }),
                        placeholder: "kuaishou.server.webday7_st=…; did=…"
                    )
                }

                SectionCard("其他站点 Cookie（可选）") {
                    cookieEditor(
                        text: Binding(get: { store.settings.genericCookie }, set: { value in store.updateSettings { $0.genericCookie = value } }),
                        placeholder: "任意网页的 Cookie，通用识别时会带上"
                    )
                }

                SectionCard("并发任务") {
                    FlowLayout(spacing: 8) {
                        ForEach([1, 2, 3], id: \.self) { value in
                            TagChip(text: "\(value)", selected: store.settings.concurrency == value) {
                                store.updateSettings { $0.concurrency = value }
                            }
                        }
                    }
                    Text("最多同时运行 \(store.settings.concurrency) 个任务，其余排队。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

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
                }

                SectionCard("运行日志") {
                    HStack {
                        Button("查看日志") {
                            logText = Log.shared.snapshot()
                            showLog = true
                        }
                        Button("清空日志") { Log.shared.clear() }
                            .foregroundStyle(.red)
                    }
                    Text("排查问题时把这里的内容发出来即可。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                SectionCard("关于") {
                    Text("流光下载器 iOS v1.0.0").font(.subheadline)
                    Text("所有解析与下载都在本机完成；Cookie 只保存在本机。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("请只下载自己拥有版权、已获授权或平台允许保存的内容。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("设置")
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

    private func cookieEditor(text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(placeholder, text: text, axis: .vertical)
                .lineLimit(2...5)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 12, design: .monospaced))
            HStack {
                Button("保存") { Log.shared.info("已保存 Cookie") }
                Button("清除") { text.wrappedValue = "" }
                    .foregroundStyle(.red)
            }
            .font(.footnote)
        }
    }
}
