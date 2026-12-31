# B 路线操作清单：GitHub Actions 出未签名 IPA → Windows 用 Sideloadly 装到 iPad

设备：**iPad（第 9 代）/ iPadOS 26.5 / 256GB**
构建机：GitHub Actions 的 `macos-26` 跑器（自带 Xcode 26，匹配 iPadOS 26）
签名：你自己的 Apple ID（免费账号即可，7 天有效）

---

## 第 0 步：准备（5 分钟，一次就好）

- [ ] GitHub 账号（没有就注册一个）
- [ ] Apple ID（就是登录 iCloud 那个，免费即可）
- [ ] iPad：数据线 + **信任这台电脑**
- [ ] iPad：**设置 → 隐私与安全性 → 开发者模式 → 打开**（iOS 16+ 必须，打开后会要求重启一次）
- [ ] Windows：下载安装 **Sideloadly**（https://sideloadly.io，安装包自带 Apple 驱动）

---

## 第 1 步：把工程推到 GitHub（3 分钟）

用网页上传最省事：

1. GitHub 右上角 **+ → New repository**
   - Repository name：`livegrab-ios`
   - 可见性选 **Public**（公开仓库的 Actions 分钟数免费）
   - 不要勾 "Add a README"
2. 进入仓库 → **Add file → Upload files**
3. 把 `LiveGrabiOS-github/` 里的 **全部内容**（`.github` 文件夹、`LiveGrabiOS` 文件夹、README.md）拖进去
   - ⚠️ `.github` 是隐藏目录，Windows 资源管理器里要先打开"显示隐藏项目"
   - ⚠️ 目录结构必须是：仓库根目录下有 `.github/workflows/` 和 `LiveGrabiOS/`
4. Commit changes

> 有 Git 也可以：
> ```bash
> cd LiveGrabiOS-github
> git init && git add -A && git commit -m "LiveGrab iOS"
> git branch -M main
> git remote add origin https://github.com/<你的用户名>/livegrab-ios.git
> git push -u origin main
> ```

---

## 第 2 步：跑 Actions（10–20 分钟，其中你会闲着）

1. 仓库页面 → **Actions** 标签 → 左侧选 **Build unsigned IPA**
2. 右边 **Run workflow** → 分支选 `main` → **Run workflow**
3. 刷新页面，点进这次运行，看四个阶段：
   - `Install XcodeGen` / `Generate project` / `Archive (unsigned)` / `Package IPA`
4. 绿勾后，页面底部 **Artifacts** 里下载：
   - **LiveGrab-unsigned** → 解压得到 `LiveGrab-unsigned.ipa`
   - **LiveGrab-buildlog**（编译日志，排错时给我）

**如果红了**：下载 `LiveGrab-buildlog`，把里面前 200 行（或搜 `error:` 的行）发我，我改代码。

---

## 第 3 步：用 Sideloadly 安装（3 分钟）

1. iPad 用数据线连 Windows，解锁屏幕，点"信任"
2. 打开 Sideloadly：
   - **IPA**：拖入 `LiveGrab-unsigned.ipa`
   - **Apple ID**：填你的 Apple ID（只用于换取免费开发证书，密码给 Apple 的验证服务器；开了双重认证就填 App 专用密码）
   - （可选）**Bundle ID** 改成唯一值，例如 `com.你的名字.livegrab`，避免和别人的冲突
3. 点 **Start**，等进度条走完（首次会下载开发者镜像，1–3 分钟）
4. 看到 `Done.` 即安装成功

---

## 第 4 步：在 iPad 上信任并打开（1 分钟）

1. iPad：**设置 → 通用 → VPN与设备管理 → 开发者 App → 你的 Apple ID → 信任**
2. 回到主屏幕，打开「**流光下载器**」
3. 首次可能提示"未受信任的开发者"——回第 1 步信任后再打开

---

## 第 5 步：第一轮验收（模拟数据，5 分钟，不联网）

打开 App → 左侧栏底部打开 **模拟数据**，然后：

- [ ] 「下载」页粘任意链接 → 解析 → 出现「【模拟】示例视频 · 10 秒」
- [ ] 点「开始下载」→ 进度条走完 → 任务变「已完成」
- [ ] 「任务」页点「打开」→ 能播放打包的 10 秒示例视频
- [ ] 粘一个含 `live` 的链接 → 解析成直播 → 开始录制 → 停止并保存 → 生成 mp4
- [ ] 「监控」页加一个直播间，观察状态在「直播中等待 / 录制中」切换

真实数据：关掉「模拟数据」→ 设置里粘 B站 Cookie（`SESSDATA=…`）→ 解析 BV 链接（应显示「已使用登录 Cookie，最高可解析 1080P」）→ 下载 → 在「文件」App → 我的 iPad → 流光下载器 里检查成品。

---

## 常见问题

| 现象 | 处理 |
| --- | --- |
| Actions 报 `xcodegen: command not found` | workflow 里已装；若自定义过步骤，确认有 `brew install xcodegen` |
| Actions 报 `No such module` / `cannot find in scope` | 把 buildlog 里的 `error:` 行发我，我加缺失的 import 或修类型 |
| Actions 报 `Signing for "LiveGrab" requires a development team` | 说明 `CODE_SIGNING_ALLOWED=NO` 没生效，检查 workflow 是否被改过 |
| Sideloadly：`Could not find Developer Disk Image` | 升级 Sideloadly 到最新版（它要支持 iPadOS 26）；或先让 iPad 联网一次 |
| Sideloadly：`Please enable Developer Mode` | iPad 设置 → 隐私与安全性 → 开发者模式 → 打开并重启 |
| Sideloadly：`Unable to verify` / 证书错误 | Apple ID 密码错误，或双重认证下要用 App 专用密码 |
| 装好后 7 天打不开 | 免费签名过期，用 Sideloadly 重新签一次（AltStore 可自动续签） |
| 最多 3 个自签 App | 免费账号限制；删掉不用的自签 App 即可 |
| App 打开闪退 | 一般是没有信任证书；或 Bundle ID 与描述文件不匹配，Sideloadly 里换一个 Bundle ID 重装 |

---

## 我这边能继续做的事

- 你把 **LiveGrab-buildlog** 发我 → 我按 `error:` 逐条修代码（这是目前唯一的未知项：Swift 类型检查还没跑过）
- 修好后你再点一次 Run workflow 即可，不需要 Mac
- 需要我加"自动出包 + 自动上传到 TestFlight"的话，也可以配（需要你的 Apple 开发者账号 99 美元/年 + App Store Connect API Key）
