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

verify_signature() {
    local app="$1"
    local label="$2"
    local info
    local info_plist
    local sealed_resources
    local cdhash

    codesign --verify --strict "$app" >/dev/null 2>&1 \
        || fail "${label}の署名検証に失敗しました: $app"
    info="$(codesign -dvvv "$app" 2>&1)" \
        || fail "${label}の署名情報を取得できません: $app"

    grep -qx 'Identifier=net.wizard-limit.polyphony' <<< "$info" \
        || fail "${label}の Identifier が net.wizard-limit.polyphony ではありません: $app"
    info_plist="$(grep -E '^Info\.plist entries=[0-9]+' <<< "$info" | head -n 1 || true)"
    [ -n "$info_plist" ] \
        || fail "${label}の Info.plist が署名に封入されていません（not bound）: $app"
    sealed_resources="$(grep -E '^Sealed Resources version=[0-9]+' <<< "$info" | head -n 1 || true)"
    [ -n "$sealed_resources" ] \
        || fail "${label}の Sealed Resources がありません: $app"
    cdhash="$(grep -E '^CDHash=[0-9a-f]+' <<< "$info" | head -n 1 || true)"
    [ -n "$cdhash" ] \
        || fail "${label}の CDHash がありません: $app"
    grep -qx 'Signature=adhoc' <<< "$info" \
        || fail "${label}の署名が ad-hoc ではありません: $app"
    if grep -q 'linker-signed' <<< "$info"; then
        fail "${label}が linker-signed のみです: $app"
    fi

    log "署名検証（${label}）: Identifier=net.wizard-limit.polyphony / ${info_plist} / ${sealed_resources} / ${cdhash} / Signature=adhoc"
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

verify_signature "$SOURCE_APP" "ビルド成果物"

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
verify_signature "$TARGET_APP" "配置後"

log "ad-hoc 署名済み / Universal 2 で配置しました。"
