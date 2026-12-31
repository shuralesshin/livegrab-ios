import SwiftUI

struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                SectionCard("能做什么") {
                    bullet("视频下载：粘贴 B站 / 抖音 / 虎牙 / 快手 或任意网页链接，选清晰度，下载 MP4（可只留音频）。")
                    bullet("直播录制：粘贴直播间链接，边录边存，下播自动封装成 MP4。")
                    bullet("直播监控：把直播间加入监控，开播自动录、下播自动停。")
                    bullet("网页嗅探：内置浏览器打开页面并播放，截获 JS 算出来的 m3u8 / mp4 / flv。")
                    bullet("悬浮球：应用内右下角小球，随时粘贴链接、看进度、暂停/停止。")
                    bullet("通知：任务完成或失败会发本地通知；录制时保持唤醒。")
                }

                SectionCard("怎么下载一个视频") {
                    step("1", "复制链接", "在 B站 / 抖音 里点「分享 → 复制链接」。")
                    step("2", "粘贴", "回到本 App「下载」页点「粘贴」。一行一个链接可以批量加入（最多 10 条）。")
                    step("3", "解析", "点「解析」，等缩略图和标题出来，选清晰度。")
                    step("4", "开始下载", "点「开始下载」，到「任务」页看进度；完成后可以「播放」「打开」或「分享」。")
                }

                SectionCard("怎么录一场直播") {
                    step("1", "复制直播间链接", "例如 live.bilibili.com/xxxx 或 live.douyin.com/xxxx。")
                    step("2", "粘贴并解析", "确认标题和清晰度。")
                    step("3", "开始录制", "录制过程中可以「暂停 / 继续」。")
                    step("4", "停止并保存", "结束后点「停止并保存」，任务进入保存阶段。")
                    Text("提示：录制中请尽量保持 App 在前台；iOS 后台限制比 Android 严。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                SectionCard("怎么让它自动录") {
                    step("1", "解析直播间链接", "在「下载」页。")
                    step("2", "勾选监控", "勾「监控这个直播间（开播自动录、下播自动停）」，再点「开始录制」。")
                    step("3", "看监控页", "未开播约 40 秒检查一次，直播中约 18 秒。")
                    step("4", "关闭", "不想自动录了就关掉那一行的开关，或直接移除。")
                    Text("手动「停止并保存」之后，这一场不会立刻重录；等这场直播结束才会重新等待下一次开播。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                SectionCard("文件保存在哪") {
                    bullet("默认：文件 App → 我的 iPad → 流光下载器")
                    bullet("也可以在「设置 → 保存位置 → 选择文件夹」换成任意目录（系统文件夹授权，重启后仍有效）。")
                    bullet("任务卡片的「播放」用内置播放器预览，「分享」可以直接发到微信 / QQ 等。")
                    bullet("切换保存目录不会自动搬移旧文件。")
                }

                SectionCard("网页嗅探怎么用") {
                    step("1", "点「网页嗅探」", "在「下载」页输入框下方。")
                    step("2", "打开页面并播放", "在内置浏览器里点到视频开始播。")
                    step("3", "选地址", "底部会列出截获到的 m3u8 / mp4 / flv，点「下载 / 录制」。")
                    Text("截获不到的情况：blob: + WebSocket 私有协议、DRM 加密（Widevine）、播放列表二次加密。这些不属于常规抓包能拿到的范围。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                SectionCard("常见问题") {
                    faq("解析失败怎么办？", "先确认链接能在浏览器打开；短链需要联网展开。若提示风控，到「设置」粘贴对应平台的 Cookie 再试。")
                    faq("B站只有 720P？", "未登录时 B站 只给低清。粘贴登录后的 Cookie（SESSDATA）后重新解析即可看到 1080P。")
                    faq("选了 4K 却是 1080P？", "很多视频本身没有 4K 源，或需要大会员。任务卡片会标注实际拿到的分辨率。")
                    faq("直播中断了？", "网络抖动会导致拉流断开，App 会自动重试；彻底失败会标红，可以点「重试」。")
                    faq("悬浮球不见了？", "到「设置 → 悬浮球」打开开关。")
                    faq("后台被杀怎么办？", "iOS 对后台很严格：录制时尽量保持前台，并允许通知；免费签名 7 天到期后需要重新签名。")
                    faq("为什么没有 MP3？", "iOS 系统只提供 AAC 编码器，音频输出为 M4A；需要 MP3 请用 Android 版。")
                }

                SectionCard("使用边界") {
                    Text("本工具只做本机下载与录制，不上传任何内容，也不提供任何破解能力。")
                        .font(.footnote)
                    Text("请只下载自己拥有版权、已获授权或平台明确允许离线保存的内容。不要用于二次分发、搬运或商业用途。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("使用帮助")
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Color.accentColor)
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
        .padding(.vertical, 2)
    }

    private func faq(_ question: String, _ answer: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Q：\(question)").font(.footnote.weight(.semibold))
            Text("A：\(answer)").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }
}
