# 流光下载器 · iOS / iPadOS 版

**LiveGrab iOS v1.0.0** — B站 / 抖音 / 虎牙 / 快手 / 任意网页 的下载与直播录制，iPad 优先。

> 与 Android 版（v1.2.0）功能对齐；平台不允许的地方用最接近的方式实现，见「平台差异」。
> **本工程需要在 macOS + Xcode 上构建**（iOS 无法在 Windows 上编译/签名）。

## 设备与装机（先看这个）

- **装机全流程**：[`docs/装机指南.md`](docs/装机指南.md)（三条路线：有 Mac / 只用 Windows（GitHub Actions + Sideloadly）/ 云 Mac）
- **本机已识别设备**：Apple iPad（USB `VID_05AC&PID_12AB`，序列号 `00008030000474842EE0202E`）；iOS 版本需在 iPad 上查看（Windows 未装 Apple 移动设备驱动，读不到 lockdown 信息）
- **一键脚本**：
  - `scripts/build-and-install.sh` — Mac 上编译并直接装到连接的 iPad
  - `scripts/build-unsigned-ipa.sh` — Mac 上产未签名 IPA（给 Windows 侧 Sideloadly 自签用）
- **CI**：`.github/workflows/ios-unsigned-ipa.yml` — 没有 Mac 也能在 GitHub 的 macOS 机器上出未签名 IPA
- **本机可验证的部分**：`python tools/validate.py`（Swift 语法树、plist/工程结构、编码、装机套件、算法镜像）

---

## 一、怎么构建（Mac 上 3 步）

```bash
# 1) 生成 Xcode 工程（首次需要装 xcodegen：brew install xcodegen）
cd LiveGrabiOS
xcodegen generate

# 2) 打开并用你的开发者账号签名
open LiveGrab.xcodeproj
#   Xcode → 选中 LiveGrab target → Signing & Capabilities
#   Team 选你的账号；Bundle Identifier 改成唯一的，例如 com.yourname.livegrab

# 3) 选 iPad 模拟器或真机 → Run
```

命令行构建（模拟器，不需要签名）：

```bash
xcodebuild -project LiveGrab.xcodeproj -scheme LiveGrab \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' build
```

真机（需要在 Xcode 里先配好 Team，或改用自动签名）：

```bash
xcodebuild -project LiveGrab.xcodeproj -scheme LiveGrab \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates build
```

**第一轮建议开「模拟数据」**（见下），不需要 Cookie、不需要联网，就能把整套界面/流程点一遍。

---

## 二、模拟数据模式（数据先跑模拟的）

`设置 → 开发者 → 模拟数据` 打开后：

- 解析任意链接都返回内置示例（B站视频 / 抖音视频 / 虎牙直播 / 任意网页多清晰度 / 直播流）；
- 下载任务用**打包进 App 的 10 秒示例视频**（`Resources/sample.mp4`）走真实的下载→保存流程，进度条、速度、保存阶段都是真的；
- 直播录制任务用模拟分片进度推进，停止后把示例视频复制成成品，行为与真实一致；
- 直播监控会周期性在「离线 / 直播中」之间切换，可以看到自动开录、停止、等待下一次开播；
- 关掉开关即回到真实网络解析。

> 真机接上后：关掉模拟数据 → 设置里粘 Cookie（或导入 Cookie 文件）→ 用真实链接。

---

## 三、平台差异（iOS 做不到的地方及替代）

| Android 版 | iOS 版 | 说明 |
| --- | --- | --- |
| 系统级悬浮球（覆盖其他 App） | **App 内悬浮球** + 画中画式小窗 | iOS 不允许第三方 App 在别的 App 上画悬浮窗 |
| 通知栏里输入链接并解析 | 通知按钮：暂停/继续、停止保存、打开 App | iOS 通知不支持文本输入框（无 RemoteInput 等价物） |
| MP3 编码（内置 LAME） | **M4A（AAC）**，MP3 只作解码 | iOS 没有 MP3 编码器（AudioToolbox 只有 AAC/ALAC），不塞第三方二进制 |
| 保存到任意目录（SAF） | 存到「文件」App 的 `我的 iPhone/iPad → 流光下载器`，或 `文件` 里自选目录 | 通过 `UIDocumentPicker` / App 沙盒目录 |
| 后台长时服务 | `URLSession` 后台传输 + 录制期间 `beginBackgroundTask` | iOS 后台限制更严，长录制需要 App 保持前台或使用后台音频权限 |
| 所有文件访问权限 | 不需要 | 沙盒模型 |

其余（B站/抖音/虎牙/快手/任意网页 解析、HLS 录制、AES-128 解密、监控、多任务队列、Cookie 管理、Cookie 文件导入、日志）全部保留。

---

## 四、目录

```
LiveGrabiOS/
├── project.yml                 # XcodeGen 工程描述（生成 .xcodeproj）
├── Package.swift               # 纯逻辑核心包（可在 macOS 上 swift test）
├── LiveGrab/
│   ├── App/LiveGrabApp.swift   # @main + 根视图（NavigationSplitView，iPad 分栏）
│   ├── Core/
│   │   ├── Models.swift        # 任务/监控/设置/清晰度模型
│   │   ├── Net.swift           # HTTP + 断点续传下载 + 重试
│   │   ├── Hls.swift           # m3u8 解析 + AES-128 解密 + 点播下载
│   │   ├── Platforms.swift     # B站 / 抖音 / 虎牙 / 快手
│   │   ├── Generic.swift       # 任意网页：扫页面 + 嗅探数据接驳
│   │   ├── Engine.swift        # 任务引擎 / 监控引擎 / 封装 / 输出
│   │   └── Mock.swift          # 模拟数据模式
│   └── UI/
│       ├── Components.swift    # 卡片/双进度条/标签/缩略图
│       ├── DownloadView.swift  # 粘贴解析 + 清晰度 + 视频/音频 + 监控开关
│       ├── JobsView.swift      # 任务列表（暂停/停止/打开/分享/重试）
│       ├── MonitorsView.swift  # 直播监控
│       ├── SettingsView.swift  # 保存位置/Cookie/音频/并发/主题/日志/模拟数据
│       ├── HelpView.swift      # 使用说明
│       ├── WebSniffView.swift  # 网页嗅探（WKWebView + JS 钩子）
│       └── FloatingBall.swift  # App 内悬浮球
└── Tests/LiveGrabCoreTests/    # HLS 解析 / AES / 链接识别 / 平台字段
```

---

## 五、Windows 上能验证到什么程度

已在本机完成（见 `docs/验证记录.md`）：

1. **工程结构校验**：`project.yml` / `Info.plist` 可解析、资源与源码路径齐全；
2. **Swift 语法树校验**：全部 `.swift` 用 tree-sitter-swift 解析，无语法错误；
3. **算法镜像验证**：把核心算法（m3u8 解析含 `EXT-X-KEY`/`EXT-X-BYTERANGE`、AES-128 解密、链接识别、虎牙/快手 JSON 字段提取）用同一批真实样例在 Python 里跑通，与 Android 版结果对齐；
4. **示例媒体**：`sample.mp4` 由 ffmpeg 生成并校验（10 秒 / H.264 + AAC），供模拟模式真实走一遍保存流程。

**不能在本机验证**：Swift 编译、链接、UI 运行、签名 —— 需要 macOS + Xcode。
