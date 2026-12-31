#!/usr/bin/env bash
# 在 macOS 上生成「未签名 IPA」，用于 Windows 侧用 Sideloadly / AltStore 自签安装。
# 用法：bash scripts/build-unsigned-ipa.sh [输出目录]
set -euo pipefail

SCRIPT_DIR="$(dirname -- "$0")"
cd -- "$SCRIPT_DIR/.."
ROOT="$(pwd)"
OUT_DIR="${1:-$ROOT/dist}"
BUILD_DIR="$ROOT/.build-unsigned"
APP_NAME="LiveGrab"
SCHEME="LiveGrab"

cd "$ROOT"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "缺少 xcodegen，请先执行：brew install xcodegen"
  exit 1
fi

echo "==> 1/4 生成 Xcode 工程"
xcodegen generate

echo "==> 2/4 归档（关闭签名）"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
xcodebuild \
  -project "$ROOT/LiveGrab.xcodeproj" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -archivePath "$BUILD_DIR/$APP_NAME.xcarchive" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  build archive

echo "==> 3/4 打包 Payload"
APP_PATH="$BUILD_DIR/$APP_NAME.xcarchive/Products/Applications/$APP_NAME.app"
if [ ! -d "$APP_PATH" ]; then
  echo "没有找到 $APP_PATH，归档可能失败"
  exit 1
fi
mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP_PATH" "$BUILD_DIR/Payload/"

echo "==> 4/4 生成 IPA"
mkdir -p "$OUT_DIR"
IPA="$OUT_DIR/${APP_NAME}-unsigned.ipa"
rm -f "$IPA"
(cd "$BUILD_DIR" && zip -qry "$IPA" Payload)

echo
echo "完成：$IPA"
echo "体积：$(du -h "$IPA" | cut -f1)"
echo
echo "下一步（Windows）：把 IPA 拷到电脑，用 Sideloadly 或 AltStore 用你的 Apple ID 自签后安装到 iPad。"
echo "注意事项：免费 Apple ID 签名 7 天有效、最多 3 个 App；iPad 需开启「开发者模式」并信任描述文件。"
