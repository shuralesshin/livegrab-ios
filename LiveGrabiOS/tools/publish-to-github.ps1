# 拿到 GitHub token 之后的全自动发布脚本
# 用法：pwsh -File tools/publish-to-github.ps1
param(
    [string]$RepoName = "livegrab-ios",
    [string]$KitPath = "$PSScriptRoot\..\dist\LiveGrabiOS-github",
    [string]$TokenFile = "C:\Users\Administrator\Documents\deepseek-harness\default-workspace\.tmp\ghauth\token.txt"
)

$ErrorActionPreference = "Stop"
$gh = "C:\Program Files\GitHub CLI\gh.exe"
$git = "C:\Program Files\Git\cmd\git.exe"

if (-not (Test-Path $gh)) { throw "找不到 gh.exe" }
if (-not (Test-Path $git)) { throw "找不到 git.exe" }
if (-not (Test-Path $TokenFile)) { throw "还没有 token：$TokenFile" }

$token = (Get-Content $TokenFile -Raw).Trim()
Write-Host "1/6 用 token 登录 gh" -ForegroundColor Cyan
$token | & $gh auth login --hostname github.com --git-protocol https --with-token
& $gh auth status

$owner = (& $gh api user --jq .login).Trim()
Write-Host "   账号：$owner" -ForegroundColor Green

Write-Host "2/6 准备本地仓库" -ForegroundColor Cyan
if (-not (Test-Path $KitPath)) { throw "找不到上传目录：$KitPath" }
Push-Location $KitPath
if (-not (Test-Path ".git")) {
    & $git init | Out-Null
    & $git checkout -b main 2>$null | Out-Null
}
& $git config user.name $owner
& $git config user.email "$owner@users.noreply.github.com"
& $git add -A
& $git commit -m "LiveGrab iOS: SwiftUI 工程 + GitHub Actions 出包" --allow-empty | Out-Null

Write-Host "3/6 创建远端仓库（若已存在则跳过）" -ForegroundColor Cyan
$exists = $false
try { & $gh repo view "$owner/$RepoName" --json name | Out-Null; $exists = $true } catch { $exists = $false }
if (-not $exists) {
    & $gh repo create $RepoName --public --description "流光下载器 iOS（SwiftUI）· GitHub Actions 出未签名 IPA"
    Write-Host "   已创建 $owner/$RepoName" -ForegroundColor Green
} else {
    Write-Host "   仓库已存在，直接推送" -ForegroundColor Yellow
}

Write-Host "4/6 推送" -ForegroundColor Cyan
& $git remote remove origin 2>$null | Out-Null
& $git remote add origin "https://github.com/$owner/$RepoName.git"
& $git push -u origin main --force
Pop-Location

Write-Host "5/6 触发 Actions" -ForegroundColor Cyan
Start-Sleep -Seconds 5
& $gh workflow run "ios-unsigned-ipa.yml" --repo "$owner/$RepoName" --ref main
Start-Sleep -Seconds 10

$runId = ""
for ($i = 0; $i -lt 30; $i++) {
    $list = & $gh run list --repo "$owner/$RepoName" --workflow "ios-unsigned-ipa.yml" --limit 1 --json databaseId,status --jq ".[0].databaseId" 2>$null
    if ($list) { $runId = $list.Trim(); break }
    Start-Sleep -Seconds 5
}
if (-not $runId) { throw "没有拿到 workflow run id，请到 Actions 页面查看" }
Write-Host "   run id: $runId" -ForegroundColor Green

Write-Host "6/6 等待构建并下载 IPA（最多 20 分钟）" -ForegroundColor Cyan
& $gh run watch $runId --repo "$owner/$RepoName" --exit-status
$conclusion = (& $gh run view $runId --repo "$owner/$RepoName" --json conclusion --jq .conclusion).Trim()
Write-Host "   结论：$conclusion" -ForegroundColor $(if ($conclusion -eq "success") { "Green" } else { "Red" })

$outDir = "$PSScriptRoot\..\dist\actions"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
& $gh run download $runId --repo "$owner/$RepoName" --dir $outDir

Write-Host "`n下载内容：" -ForegroundColor Cyan
Get-ChildItem $outDir -Recurse -File | Select-Object FullName, @{n = "MB"; e = { [Math]::Round($_.Length / 1MB, 2) } } | Format-Table -AutoSize

$ipa = Get-ChildItem $outDir -Recurse -Filter "*.ipa" | Select-Object -First 1
if ($ipa) {
    Write-Host "IPA 已就绪：$($ipa.FullName)" -ForegroundColor Green
} else {
    $log = Get-ChildItem $outDir -Recurse -Filter "*.log" | Select-Object -First 1
    if ($log) {
        Write-Host "构建失败，错误行：" -ForegroundColor Red
        Select-String -Path $log.FullName -Pattern "error:" | Select-Object -First 40 | ForEach-Object { $_.Line }
    }
}
