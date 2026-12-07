#!/bin/bash
# ==============================================================================
# RunnerApp 封存／上架腳本（改寫自 DayWord/scripts/release.sh）
# 用法：
#   ./scripts/release.sh --archive-only [--skip-tests]   # 測試 → Release 封存到 build/archives，不上傳
#   ./scripts/release.sh --upload [--skip-tests]         # 測試 → 封存 → 上傳 App Store Connect
#                                                        #（需手動輸入 UPLOAD 確認；未經 arlong 同意不要跑）
# 不帶旗標會顯示說明並結束，避免誤上傳。
# --archive-only 絕不呼叫 -exportArchive、altool、notarytool。
# 版本號由 project.yml 控制；腳本不改版號（要改請先手動改 project.yml 再 xcodegen generate）。
# 所有建置輸出（DerivedData、封存）都放在 ios/build。
# ==============================================================================

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCHEME="RunnerApp"
PROJECT_YML="$PROJECT_DIR/project.yml"
EXPORT_OPTIONS="$PROJECT_DIR/scripts/ExportOptions.plist"
BUILD_DIR="$PROJECT_DIR/build"
ARCHIVE_DIR="$BUILD_DIR/archives"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
ARCHIVE_PATH="$ARCHIVE_DIR/RunnerApp_$TIMESTAMP.xcarchive"
SKIP_TESTS=false
ARCHIVE_ONLY=false
UPLOAD=false

# 只有 --upload 才會用到：App Store Connect API key，一律從環境變數提供（ASC_KEY_ID、ASC_ISSUER_ID，選填 ASC_KEY_PATH），不寫死在版控裡
ASC_KEY_ID="${ASC_KEY_ID:-}"
ASC_ISSUER_ID="${ASC_ISSUER_ID:-}"
ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"

log()  { echo "> $*"; }
ok()   { echo "OK $*"; }
fail() { echo "X $*" >&2; exit 1; }

for arg in "$@"; do
  case $arg in
    --skip-tests)   SKIP_TESTS=true ;;
    --archive-only) ARCHIVE_ONLY=true ;;
    --upload)       UPLOAD=true ;;
    *) fail "未知參數：$arg" ;;
  esac
done

if [ "$ARCHIVE_ONLY" = true ] && [ "$UPLOAD" = true ]; then fail "--archive-only 與 --upload 不能同時使用"; fi
if [ "$ARCHIVE_ONLY" = false ] && [ "$UPLOAD" = false ]; then
  sed -n '2,12p' "$0"; exit 2
fi

cd "$PROJECT_DIR"
command -v xcodegen >/dev/null 2>&1 || fail "找不到 xcodegen，請先安裝：brew install xcodegen"
[ -f "$PROJECT_YML" ] || fail "找不到 project.yml"

read_version() { grep -m1 'MARKETING_VERSION:' "$PROJECT_YML" | sed -E 's/.*: *"?([^"]+)"?.*/\1/' | tr -d '[:space:]'; }
read_build()   { grep -m1 'CURRENT_PROJECT_VERSION:' "$PROJECT_YML" | sed -E 's/.*: *"?([^"]+)"?.*/\1/' | tr -d '[:space:]'; }
log "版本：$(read_version) ($(read_build))"

if [ "$UPLOAD" = true ]; then
  [ -f "$EXPORT_OPTIONS" ] || fail "找不到 $EXPORT_OPTIONS"
  [ -n "$ASC_KEY_ID" ] && [ -n "$ASC_ISSUER_ID" ] || fail "--upload 需要環境變數 ASC_KEY_ID 與 ASC_ISSUER_ID（App Store Connect API key），未設定"
  [ -f "$ASC_KEY_PATH" ] || fail "找不到 ASC API key：${ASC_KEY_PATH}"
  echo "即將把 RunnerApp $(read_version) ($(read_build)) 上傳到 App Store Connect。"
  read -r -p "輸入 UPLOAD 確認（其他任何輸入都會中止）：" CONFIRM
  [ "$CONFIRM" = "UPLOAD" ] || fail "已中止，未上傳"
fi

# 測試交給 make test（Makefile 自動挑模擬器、輸出在 build/）
if [ "$SKIP_TESTS" = false ]; then
  log "執行單元測試..."
  make --no-print-directory test || fail "單元測試失敗，已中止"
  ok "測試通過"
else
  log "（跳過測試）"
  xcodegen generate >/dev/null || fail "xcodegen 失敗"
fi

mkdir -p "$ARCHIVE_DIR"
log "封存中（Release）..."
xcodebuild archive \
  -project RunnerApp.xcodeproj \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  -derivedDataPath "$BUILD_DIR" \
  INFOPLIST_KEY_ITSAppUsesNonExemptEncryption=NO \
  -quiet \
  || fail "封存失敗"
ok "封存完成：$ARCHIVE_PATH"

if [ "$ARCHIVE_ONLY" = true ]; then
  echo "（--archive-only：未上傳）"
  exit 0
fi

log "上傳到 App Store Connect..."
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist "$EXPORT_OPTIONS" \
  -exportPath "$ARCHIVE_DIR/export_$TIMESTAMP" \
  -authenticationKeyPath "$ASC_KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  -allowProvisioningUpdates \
  || fail "上傳失敗"
ok "上傳完成：$(read_version) ($(read_build))，到 https://appstoreconnect.apple.com 挑 build"
