import SwiftUI

struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                SectionCard("能做什么") {
                    bullet("B站 / 抖音 / 虎牙 / 快手 的视频下载与直播录制")
                    bullet("任意网页：扫描页面里的 mp4 / m3u8 / flv 直链，m3u8 自动展开多清晰度")
                    bullet("网页嗅探：App 内置浏览器打开页面并播放，从网络请求里截获真实地址（JS 播放器也支持）")
                    bullet("HLS AES-128 解密、按字节范围取片、真实 Referer/Cookie 透传")
                    bullet("直播监控：开播自动录、下播自动停")
                }

                SectionCard("三步开始") {
                    step("1", "粘贴链接", "B站 / 抖音 / 虎牙 / 快手 的链接，或任意网页地址，或 m3u8/mp4 直链。")
                    step("2", "选清晰度与音视频", "视频+音频 = 带声音的 MP4；只勾音频 = M4A；只勾视频 = 无声 MP4。")
                    step("3", "后台保存", "成品在「文件」App → 我的 iPad → 流光下载器。")
                }

                SectionCard("直播怎么录") {
                    Text("直播链接解析后按钮变成「开始录制」。录到你点「停止并保存」，或直播间自己关掉时自动停止并封装。")
                        .font(.footnote)
                    Text("B站 / 虎牙 的 HLS 分片是 MPEG-TS，iOS 的 AVFoundation 不认 TS，遇到这种情况会把原始 .ts 原样保存（VLC 能播），并在任务里注明。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                SectionCard("iOS 与 Android 版的差异") {
                    bullet("没有系统级悬浮球：iOS 不允许覆盖其他 App，这里用 App 内悬浮球 + 快捷面板")
                    bullet("通知里不能输入链接（系统不支持），只能暂停/继续/停止")
                    bullet("音频只能输出 M4A（AAC），没有 MP3 编码")
                    bullet("保存位置固定在 App 的「文件」目录里，可分享到其他 App")
                }

                SectionCard("常见问题") {
                    bullet("解析失败：多半是风控或需要登录，去设置里粘对应平台的 Cookie")
                    bullet("B站只有 720P：1080P 高码率/2K/4K 需要登录 Cookie")
                    bullet("网页识别不到：地址是 JS 算的，用「网页嗅探」，在页面里点一下播放")
                    bullet("嗅探到 blob: 但没有地址：那是 MSE/WebSocket 私有协议或 DRM，抓不到")
                }

                SectionCard("使用边界") {
                    Text("请只下载 / 录制自己拥有版权、已获授权或平台允许保存的内容；不要传播侵权内容，不要绕过付费、权限或访问控制。")
                        .font(.footnote)
                }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("说明")
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Color.accentColor)
            Text(text).font(.footnote)
        }
    }

    private func step(_ index: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(index)
                .font(.caption.bold())
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
