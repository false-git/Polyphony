#!/usr/bin/env bash
#
# release-ios.sh — Polyphony を iPhone 実機へビルドしてインストールする
#
# Mac ごとに異なる値（端末 UDID、Team ID）は設定ファイルに置く。
# 既定の設定ファイル: ./release-ios.local.conf（.gitignore 済み）
#   ひな形は ./release-ios.conf.example をコピーして作る。
#   別の場所を使うときは RELEASE_IOS_CONFIG=/path/to/conf を指定する。
#
# 使い方:
#   ./release-ios.sh
#       期限が近ければプロファイルを更新して Release ビルド → 実機へインストール
#   FORCE_PROFILE_REFRESH=1 ./release-ios.sh
#       期限に関係なくプロファイルを更新
#   CONFIGURATION=Debug ./release-ios.sh
#       Debug ビルド（通常は Release）
#   LAUNCH=1 ./release-ios.sh
#       インストール後にアプリを起動
#
# 設定の優先順位: 環境変数 > 設定ファイル > スクリプト内の既定値
#
# 前提:
#   - Xcode に Apple ID がサインイン済み
#   - iPhone が USB または同じ Wi-Fi で接続済み、Developer Mode 有効
#   - 初回の codesign でキーチェーンの許可が出たら「常に許可」を選ぶ
#
# 注意:
#   - プロファイルの期限が切れた後に実行した場合は、インストール後に
#     「信頼されていないデベロッパ」が出ることがある。
#     その場合は iPhone の 設定 > 一般 > VPNとデバイス管理 で開発元を信頼する。
#   - 無料 Apple ID の 7 日制限はこのスクリプトではなくならない。
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Polyphony"
SCHEME="PolyphonyIOS"
BUNDLE_ID="net.wizard-limit.polyphony.ios"

# Mac ごとの設定を読み込む（DEVICE_UDID / DEVELOPMENT_TEAM など）
CONFIG_FILE="${RELEASE_IOS_CONFIG:-${ROOT_DIR}/release-ios.local.conf}"

log() {
    printf '%s\n' "$*"
}

fail() {
    log "エラー: $*" >&2
    exit 1
}

if [ ! -f "$CONFIG_FILE" ]; then
    fail "設定ファイルがありません: $CONFIG_FILE
  次のどちらかで用意してください:
    cp \"${ROOT_DIR}/release-ios.conf.example\" \"${ROOT_DIR}/release-ios.local.conf\"
  または RELEASE_IOS_CONFIG=/path/to/conf ./release-ios.sh
  設定ファイルの DEVICE_UDID と DEVELOPMENT_TEAM を自分の値にしてください。"
fi

# 設定ファイル内は ${VAR:-既定値} の形なので、環境変数が優先される。
# shellcheck source=/dev/null
. "$CONFIG_FILE"

[ -n "${DEVICE_UDID:-}" ] || fail "DEVICE_UDID が未設定です: $CONFIG_FILE
  接続中の端末は次で確認できます: xcrun devicectl list devices"
[ -n "${DEVELOPMENT_TEAM:-}" ] || fail "DEVELOPMENT_TEAM が未設定です: $CONFIG_FILE
  値は Xcode の Signing & Capabilities、または
  xcodebuild -showBuildSettings | grep DEVELOPMENT_TEAM で確認できます。"

CONFIGURATION="${CONFIGURATION:-Release}"
DERIVED_DATA="${ROOT_DIR}/.build/iphone"
BUILD_DIR="${DERIVED_DATA}/Build/Products/${CONFIGURATION}-iphoneos"
SOURCE_APP="${BUILD_DIR}/${APP_NAME}.app"
PROFILE_BACKUP_DIR="${ROOT_DIR}/.build/iphone-profile-backups/$(date +%Y%m%d-%H%M%S)"

# 期限の何日前にプロファイルを更新するか
REFRESH_BEFORE_DAYS="${REFRESH_BEFORE_DAYS:-2}"
FORCE_PROFILE_REFRESH="${FORCE_PROFILE_REFRESH:-0}"
# Xcode の Team 選択を保つため、既定では xcodegen を実行しない。
# project.yml を変更したときだけ RUN_XCODEGEN=1 を付ける。
RUN_XCODEGEN="${RUN_XCODEGEN:-0}"

PROFILE_DIRS=(
    "${HOME}/Library/Developer/Xcode/UserData/Provisioning Profiles"
    "${HOME}/Library/MobileDevice/Provisioning Profiles"
)

# プロファイルの UTC 日時をローカル時刻で表示する
format_local() {
    local utc="$1"
    local epoch
    epoch="$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$utc" +%s 2>/dev/null || true)"
    if [ -z "$epoch" ]; then
        printf '%s' "?"
        return
    fi
    date -r "$epoch" "+%Y-%m-%d %H:%M %Z"
}

command -v xcodebuild >/dev/null 2>&1 || fail "xcodebuild が見つかりません。"
command -v xcrun >/dev/null 2>&1 || fail "xcrun が見つかりません。"
if [ ! -d "${ROOT_DIR}/Polyphony.xcodeproj" ] || [ "$RUN_XCODEGEN" = "1" ]; then
    command -v xcodegen >/dev/null 2>&1 || fail "xcodegen が見つかりません。"
fi

log "プロジェクト: $ROOT_DIR"
log "設定: $CONFIG_FILE"
log "構成: $CONFIGURATION"
log "端末: $DEVICE_UDID"
log "Team: $DEVELOPMENT_TEAM"

# 端末が見えているか（USB または同一 Wi-Fi）
#
# 注意: `コマンド | grep -q` は使わないこと。
# grep -q が最初の一致で終了すると書き手が SIGPIPE (141) で落ち、
# set -o pipefail により「見つからない」と誤判定される。
device_visible() {
    local out
    out="$(xcrun devicectl list devices 2>/dev/null || true)"
    case "$out" in
        *"$DEVICE_UDID"*) return 0 ;;
        *) return 1 ;;
    esac
}

# プロファイルが対象アプリを含むか（上と同じ理由でパイプを使わない）
profile_covers_bundle() {
    local xml
    xml="$(security cms -D -i "$1" 2>/dev/null || true)"
    case "$xml" in
        *"$BUNDLE_ID"*) return 0 ;;
        *) return 1 ;;
    esac
}

if ! device_visible; then
    log ""
    log "現在 Mac から見えている端末:"
    xcrun devicectl list devices 2>/dev/null || true
    fail "iPhone ($DEVICE_UDID) が見つかりません。USB 接続、同じ Wi-Fi、ペアリング、Developer Mode を確認してください。"
fi

# 現在のプロファイルの期限を調べる
now="$(date +%s)"
threshold=$((now + REFRESH_BEFORE_DAYS * 24 * 60 * 60))
refresh=0
expired=0
found=0
latest_exp=""
latest_exp_epoch=0

for dir in "${PROFILE_DIRS[@]}"; do
    [ -d "$dir" ] || continue
    for p in "$dir"/*.mobileprovision; do
        [ -e "$p" ] || continue
        if profile_covers_bundle "$p"; then
            found=1
            exp="$(security cms -D -i "$p" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null || true)"
            [ -n "$exp" ] || continue
            exp_epoch="$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$exp" +%s 2>/dev/null || true)"
            [ -n "$exp_epoch" ] || continue

            log "プロファイル: $(basename "$p")"
            log "  期限: $exp (UTC) / $(format_local "$exp")"

            if [ "$exp_epoch" -gt "$latest_exp_epoch" ]; then
                latest_exp_epoch="$exp_epoch"
                latest_exp="$exp"
            fi
            if [ "$exp_epoch" -le "$now" ]; then
                expired=1
            fi
            if [ "$exp_epoch" -le "$threshold" ]; then
                refresh=1
            fi
        fi
    done
done

if [ "$found" -eq 0 ]; then
    refresh=1
fi
if [ "$FORCE_PROFILE_REFRESH" = "1" ]; then
    refresh=1
    log "FORCE_PROFILE_REFRESH=1 のため、プロファイルを更新します。"
fi

if [ "$refresh" -eq 1 ]; then
    mkdir -p "$PROFILE_BACKUP_DIR"
    moved=0
    for dir in "${PROFILE_DIRS[@]}"; do
        [ -d "$dir" ] || continue
        for p in "$dir"/*.mobileprovision; do
            [ -e "$p" ] || continue
            if profile_covers_bundle "$p"; then
                mv "$p" "$PROFILE_BACKUP_DIR/"
                moved=$((moved + 1))
            fi
        done
    done
    if [ "$moved" -gt 0 ]; then
        log "プロファイルをバックアップへ移動: $PROFILE_BACKUP_DIR"
    else
        log "移動対象のプロファイルはありません（新規発行されます）。"
    fi
else
    log "プロファイルはまだ有効です（期限: ${latest_exp:-不明} UTC）。今回は再利用します。"
    log "強制更新するには FORCE_PROFILE_REFRESH=1 を付けてください。"
fi

if [ "$expired" -eq 1 ]; then
    log "注意: 期限切れのプロファイルがありました。"
    log "      インストール後に「信頼されていないデベロッパ」が出たら、"
    log "      iPhone の 設定 > 一般 > VPNとデバイス管理 で開発元を信頼してください。"
fi

cd "$ROOT_DIR"

if [ ! -d "${ROOT_DIR}/Polyphony.xcodeproj" ] || [ "$RUN_XCODEGEN" = "1" ]; then
    log "xcodegen generate"
    xcodegen generate
    log "注意: xcodegen で Xcode 上の Team 選択が空に戻る場合があります。"
fi

log "ビルド: $CONFIGURATION"
log "注意: 初回の codesign でキーチェーンの許可が出たら「常に許可」を選んでください。"
xcodebuild \
    -project "${ROOT_DIR}/Polyphony.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination "id=${DEVICE_UDID}" \
    -derivedDataPath "$DERIVED_DATA" \
    -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
    build

[ -d "$SOURCE_APP" ] || fail "ビルドしたアプリが見つかりません: $SOURCE_APP"

CREATED=""
EXPIRES=""
if [ -f "${SOURCE_APP}/embedded.mobileprovision" ]; then
    CREATED="$(security cms -D -i "${SOURCE_APP}/embedded.mobileprovision" 2>/dev/null | plutil -extract CreationDate raw -o - - 2>/dev/null || true)"
    EXPIRES="$(security cms -D -i "${SOURCE_APP}/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null || true)"
    log "署名プロファイル: 作成 ${CREATED:-不明} / 期限 ${EXPIRES:-不明} (UTC)"
fi

if [ "$refresh" -eq 1 ] && [ -n "$EXPIRES" ]; then
    new_exp_epoch="$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$EXPIRES" +%s 2>/dev/null || true)"
    if [ -n "$new_exp_epoch" ] && [ "$new_exp_epoch" -lt $((now + 6 * 24 * 60 * 60)) ]; then
        log "警告: 新しいプロファイルの期限が7日未満です。"
        log "      Xcode が古いプロファイルを再利用した可能性があります。"
        log "      必要ならプロファイルを Revoke してから再実行してください。"
    fi
fi

log "実機へインストール: $DEVICE_UDID"
xcrun devicectl device install app --device "$DEVICE_UDID" "$SOURCE_APP"

if [ "${LAUNCH:-0}" = "1" ]; then
    log "アプリを起動"
    if ! xcrun devicectl device process launch --device "$DEVICE_UDID" --terminate-existing "$BUNDLE_ID"; then
        log "起動に失敗しました（インストール自体は完了しています）。"
    fi
fi

log "完了: $SOURCE_APP"
if [ -n "$EXPIRES" ]; then
    log "次回の更新目安: プロファイル期限の2日前（期限: $EXPIRES UTC / $(format_local "$EXPIRES")）"
fi
