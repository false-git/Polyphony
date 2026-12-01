#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Polyphony"
APP_BUNDLE="${APP_NAME}.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
DERIVED_DATA="${ROOT_DIR}/.build/release"
BUILD_DIR="${DERIVED_DATA}/Build/Products/Release"
SOURCE_APP="${BUILD_DIR}/${APP_BUNDLE}"
TARGET_APP="${INSTALL_DIR}/${APP_BUNDLE}"

BACKUP_APP=""
TARGET_CREATED=0

log() {
    printf '%s\n' "$*"
}

fail() {
    log "エラー: $*" >&2
    exit 1
}

cleanup() {
    local status=$?

    if [ "$status" -ne 0 ]; then
        if [ "$TARGET_CREATED" -eq 1 ]; then
            rm -rf "$TARGET_APP"
        fi
        if [ -n "$BACKUP_APP" ] && [ -d "$BACKUP_APP" ]; then
            mv "$BACKUP_APP" "$TARGET_APP"
            log "ロールバックしました: $TARGET_APP"
        fi
        log "リリースに失敗しました。derivedData を削除します。"
    else
        if [ -n "$BACKUP_APP" ] && [ -d "$BACKUP_APP" ]; then
            rm -rf "$BACKUP_APP"
        fi
        log "完了: $TARGET_APP"
    fi

    rm -rf "$DERIVED_DATA"
}
trap cleanup EXIT

if pgrep -f "/${APP_NAME}.app/Contents/MacOS/${APP_NAME}" >/dev/null 2>&1; then
    fail "${APP_NAME} が起動中です。終了してから再実行してください。"
fi

command -v xcodegen >/dev/null 2>&1 || fail "xcodegen が見つかりません。"
command -v xcodebuild >/dev/null 2>&1 || fail "xcodebuild が見つかりません。"
command -v lipo >/dev/null 2>&1 || fail "lipo が見つかりません。"

log "プロジェクト: $ROOT_DIR"
log "インストール先: $INSTALL_DIR"
log "derivedData: $DERIVED_DATA"

cd "$ROOT_DIR"
log "xcodegen generate"
xcodegen generate

log "Release / Universal 2 (arm64 + x86_64) をビルド"
xcodebuild \
    -project "${ROOT_DIR}/Polyphony.xcodeproj" \
    -scheme Polyphony \
    -configuration Release \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGN_IDENTITY="" \
    DEVELOPMENT_TEAM="" \
    build

[ -d "$SOURCE_APP" ] || fail "ビルドしたアプリが見つかりません: $SOURCE_APP"
[ -f "$SOURCE_APP/Contents/Resources/AppIcon.icns" ] || fail "AppIcon.icns がありません。"

ARCHS_OUT="$(lipo -archs "$SOURCE_APP/Contents/MacOS/${APP_NAME}")"
case " $ARCHS_OUT " in
    *" arm64 "*) ;;
    *) fail "arm64 が含まれていません: $ARCHS_OUT" ;;
esac
case " $ARCHS_OUT " in
    *" x86_64 "*) ;;
    *) fail "x86_64 が含まれていません: $ARCHS_OUT" ;;
esac
log "アーキテクチャ: $ARCHS_OUT"

mkdir -p "$INSTALL_DIR" || fail "インストール先を作成できません: $INSTALL_DIR"

if [ -d "$TARGET_APP" ]; then
    BACKUP_APP="${INSTALL_DIR}/.${APP_NAME}.backup.$(date +%Y%m%d%H%M%S).$$"
    [ ! -e "$BACKUP_APP" ] || fail "退避先が既に存在します: $BACKUP_APP"
    log "既存アプリを退避: $BACKUP_APP"
    mv "$TARGET_APP" "$BACKUP_APP"
fi

TARGET_CREATED=1
log "アプリを配置: $TARGET_APP"
ditto "$SOURCE_APP" "$TARGET_APP"

# 配置後の最低限の整合性確認
[ -f "$TARGET_APP/Contents/Resources/AppIcon.icns" ] || fail "配置後に AppIcon.icns がありません。"
lipo -archs "$TARGET_APP/Contents/MacOS/${APP_NAME}" >/dev/null || fail "配置後の実行ファイルを確認できません。"

log "署名なし / Universal 2 で配置しました。"
