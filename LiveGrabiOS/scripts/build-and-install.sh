#!/usr/bin/env bash
# 在 macOS 上直接构建并安装到已连接的 iPad（需要 Xcode + 开发者账号 + 已配对设备）
# 用法：
#   export DEVELOPMENT_TEAM=ABCDE12345      # Xcode → Settings → Accounts 里的 Team ID
#   bash scripts/build-and-install.sh                  # 自动找第一台连接中的设备
#   bash scripts/build-and-install.sh <DEVICE_UDID>    # 指定设备
set -euo pipefail

SCRIPT_DIR="$(dirname -- "$0")"
cd -- "$SCRIPT_DIR/.."
ROOT="$(pwd)"
cd "$ROOT"

DEVICE="${1:-}"
TEAM="${DEVELOPMENT_TEAM:-}"
BUNDLE_ID="${BUNDLE_ID:-com.livegrab.ios}"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "缺少 xcodegen，请先执行：brew install xcodegen"
  exit 1
fi

if [ -z "$TEAM" ]; then
  echo "请先设置开发者 Team ID：export DEVELOPMENT_TEAM=ABCDE12345"
  echo "（Xcode → Settings → Accounts 里能看到 Team ID）"
  exit 1
fi

echo "==> 1/3 生成工程"
xcodegen generate

echo "==> 2/3 编译（自动签名，产物在 .build-device/）"
xcodebuild \
  -project "$ROOT/LiveGrab.xcodeproj" \
  -scheme LiveGrab \
  -configuration Debug \
  -sdk iphoneos \
  -derivedDataPath "$ROOT/.build-device" \
  DEVELOPMENT_TEAM="$TEAM" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  -allowProvisioningUpdates \
  build

APP="$ROOT/.build-device/Build/Products/Debug-iphoneos/LiveGrab.app"
if [ ! -d "$APP" ]; then
  echo "没有找到构建产物：$APP"
  exit 1
fi

echo "==> 3/3 安装到设备"
if xcrun devicectl --version >/dev/null 2>&1; then
  if [ -z "$DEVICE" ]; then
    echo "当前连接的设备："
    xcrun devicectl list devices || true
    DEVICE="$(xcrun devicectl list devices 2>/dev/null | grep -Ei 'iPad|iPhone' | head -n1 | awk '{print $3}')"
  fi
  if [ -z "$DEVICE" ]; then
    echo "没有自动识别到设备，请手动传入 UDID：bash scripts/build-and-install.sh <UDID>"
    exit 1
  fi
  echo "安装到：$DEVICE"
  xcrun devicectl device install app --device "$DEVICE" "$APP"
else
  if ! command -v ios-deploy >/dev/null 2>&1; then
    echo "需要 ios-deploy：brew install ios-deploy"
    exit 1
  fi
  if [ -n "$DEVICE" ]; then
    ios-deploy --id "$DEVICE" --bundle "$APP"
  else
    ios-deploy --bundle "$APP"
  fi
fi

echo
echo "安装完成。首次运行前请在 iPad 上：设置 → 通用 → VPN与设备管理 → 信任你的开发者证书。"
