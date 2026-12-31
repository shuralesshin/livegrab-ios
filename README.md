# livegrab-ios

流光下载器 · iOS / iPadOS 版（SwiftUI）。这个仓库只为 **GitHub Actions 出未签名 IPA** 而准备，用 Windows 也能给 iPad 装自签 App。

## 怎么用

1. 本仓库 → **Actions → Build unsigned IPA → Run workflow**（macOS 26 跑器，自带 Xcode 26）
2. 跑完在 Artifacts 下载 LiveGrab-unsigned（解压得 .ipa）与 LiveGrab-buildlog（编译日志）
3. Windows 上用 **Sideloadly** 拖入 IPA + 填 Apple ID → Start
4. iPad：设置 → 隐私与安全性 → 开发者模式（打开并重启）→ 设置 → 通用 → VPN与设备管理 → 信任证书
5. 打开 App → 左侧栏底部打开「模拟数据」→ 按 docs/B路线-操作清单.md 做第一轮验收

## 目录

- LiveGrabiOS/ 工程源码（project.yml + XcodeGen 生成的工程 + 测试 + 脚本）
- .github/workflows/ios-unsigned-ipa.yml 出包流程
- LiveGrabiOS/docs/B路线-操作清单.md 逐步操作清单（含排错）
- LiveGrabiOS/docs/装机指南.md 三条装机路线对比

## 说明

- 免费 Apple ID 签名 7 天有效、最多 3 个自签 App；付费开发者账号（99 美元/年）可 1 年。
- 这是未签名包：Sideloadly 会用你的 Apple ID 重新签名并写入设备 UDID 的授权文件。
- 只用于下载你有权保存的内容。
