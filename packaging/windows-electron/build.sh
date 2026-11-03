#!/usr/bin/env bash
# 由 Web 产物打一个 Windows 便携版（免安装）zip。
# 依赖：flutter、curl、unzip、zip，可选的 node + resedit（用于替换 exe 图标）。
# 用法：bash packaging/windows-electron/build.sh [版本号]
set -euo pipefail

VERSION="${1:-1.0.0}"
ELECTRON_VERSION="${ELECTRON_VERSION:-31.7.7}"
MIRROR="${ELECTRON_MIRROR:-https://cdn.npmmirror.com/binaries/electron}"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$ROOT/.windows-build"
OUT="$ROOT/dist"
STAGE="$WORK/folio-office"

echo "== 1/4 构建 Web 产物"
(cd "$ROOT" && flutter build web --release)

echo "== 2/4 下载 Electron $ELECTRON_VERSION (win32-x64)"
mkdir -p "$WORK"
ZIP="$WORK/electron-win32-x64.zip"
[ -f "$ZIP" ] || curl -L --fail -o "$ZIP" \
  "$MIRROR/v$ELECTRON_VERSION/electron-v$ELECTRON_VERSION-win32-x64.zip"

echo "== 3/4 组装目录"
rm -rf "$STAGE"
mkdir -p "$STAGE"
unzip -q "$ZIP" -d "$STAGE"
rm -f "$STAGE/resources/default_app.asar"

APP="$STAGE/resources/app"
mkdir -p "$APP/assets"
cp "$ROOT/build/web" -r "$APP/web"
cp "$ROOT/packaging/windows-electron/main.js" "$APP/main.js"
cp "$ROOT/packaging/windows-electron/app-package.json" "$APP/package.json"
cp "$ROOT/packaging/windows-electron/assets/icon.png" "$APP/assets/icon.png"

mv "$STAGE/electron.exe" "$STAGE/Folio Office.exe"

# 只保留用得到的语言包，其余删掉以减小体积
(cd "$STAGE/locales" && ls | grep -vE '^(zh-CN|zh-TW|en-US)\.pak$' | xargs -r rm -f)

# 可选：替换 exe 的图标与版本资源（纯 JS 改写 PE 资源，不需要 Windows）
if [ -d "$ROOT/packaging/windows-electron/node_modules/resedit" ] && [ -f "$ROOT/packaging/windows-electron/assets/icon.ico" ]; then
  echo "== 替换 exe 图标"
  (cd "$ROOT/packaging/windows-electron" && node patch-exe.mjs \
    "$STAGE/Folio Office.exe" "$STAGE/Folio Office.exe" assets/icon.ico)
fi

echo "== 4/4 打包 zip"
mkdir -p "$OUT"
OUTZIP="$OUT/folio-office-windows-x64-$VERSION.zip"
rm -f "$OUTZIP"
(cd "$WORK" && zip -qr -6 "$OUTZIP" folio-office)
echo "完成：$OUTZIP"
