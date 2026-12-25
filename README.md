# Polyphony

Muse（muse.ai）の複数アカウントを、1 つの macOS アプリ内で分離して使い分けるためのローカルアプリです。

非公式ツールです — Polyphony は Meta とは無関係の、個人による非公式ツールです。「Muse」の名称は、対応するサービスを指すためにのみ使用しています。

Polyphony is an unofficial tool by an individual, not affiliated with or endorsed by Meta. "Muse" is used only to refer to the service it works with.

- macOS 27 以降
- Swift 6 / SwiftUI + WKWebView
- Bundle ID: `net.wizard-limit.polyphony`
- 配布・Developer ID 署名・公証は行わないローカル利用前提（ローカルリリースは ad-hoc 署名）
- ライセンス: ISC License（`LICENSE` を参照）
- 旧版とは Bundle ID が異なるため、旧アプリのログイン・設定は引き継がれません

## ブラウザタブ

タブバー右端の「＋」は Muse アカウントを追加します（5 件で無効）。ブラウザタブはロケーションバー右端の「＋」から追加できます。ブラウザタブは Cookie・localStorage をタブ間で共有し、Muse アカウントの分離とは独立しています。アカウントの 5 件上限には数えません。

ロケーションバーに URL を入力して Enter で移動します。スキームを省略すると `https://` が補完されます。戻る・進む・再読み込みと、タブごとの最終 URL の復元に対応しています。タブの「×」で閉じられます。保存済みのブラウザタブが無い場合は、起動時に 1 枚用意されます。ブラウザタブは常に 1 枚以上あり、最後の 1 枚を閉じた場合は空のブラウザタブが 1 枚作成されて選択されます。

ブラウザタブのタブ名は Web ページのタイトルになります。タイトルが空のときは「ブラウザ N」、長い場合は末尾が省略されます。ブラウザタブの `textarea` と `contenteditable`（Telegram Web のメッセージ欄など）でも「Enterで改行」スイッチが使え、Ctrl+Enter で送信します。ログイン・認証系の入力欄とロケーションバーの Enter には影響しません。

アカウントタブで Muse の許可ドメイン外の http/https リンクをクリックすると、OS の既定ブラウザではなく、新しいブラウザタブで開きます。

ブラウザタブのページ状態が固まった場合は、タブを右クリックして「タブを再読み込み（WebView 再生成）」を選ぶか、アプリを再起動してください。Telegram Web の QR が表示されない場合も、この操作で復旧することがあります。外部ブラウザへは自動で飛ばしません。

## iOS 版

同じリポジトリに iPhone / iPad 用の `PolyphonyIOS` ターゲットがあります。macOS 版のアカウント分離・ブラウザタブ・URL ポリシーを共通ロジックとして使います。

```sh
xcodebuild -project Polyphony.xcodeproj \
  -scheme PolyphonyIOS \
  -destination 'generic/platform=iOS' \
  -derivedDataPath .build/ios \
  CODE_SIGNING_ALLOWED=NO build
```

実機へのインストール手順は [`docs/INSTALL-IOS.md`](docs/INSTALL-IOS.md)、設計は [`docs/PLAN-IOS.md`](docs/PLAN-IOS.md) を参照してください。iOS では Muse のエージェント動画を全画面にせず、インラインで再生する設定にしています。狭い画面では「Enterで改行」の文字を隠し、スイッチだけを表示します。

## ビルドとテスト

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
```

## ローカルリリース

`release.sh` は次の処理を行います。

1. `xcodegen generate`
2. Release を Universal 2（arm64 + x86_64）でビルド（`project.yml` の `CODE_SIGN_IDENTITY: "-"` による ad-hoc 署名）
3. `AppIcon.icns` の同梱と両アーキテクチャを確認
4. ビルド成果物の署名を検証（Identifier、Info.plist 封入、Sealed Resources、CDHash、ad-hoc 署名、linker-signed のみでないこと）
5. `INSTALL_DIR`（既定 `/Applications`）へ配置
6. 既存の `Polyphony.app` がある場合は退避してから置換
7. 配置後の署名を再検証
8. 失敗時は新しい配置を削除し、退避したアプリを戻す
9. `.build/release` を終了時に削除

署名は ad-hoc 署名（`codesign` の `-`）のみ行います。Developer ID 署名・公証・Hardened Runtime・App Sandbox・entitlements は行いません。署名が確認できない場合や不整合がある場合、`release.sh` は配置を完了させずに失敗します。

```sh
# 既定の /Applications へ
./release.sh

# 書き込み可能な別ディレクトリへ
INSTALL_DIR=/tmp/polyphony-release ./release.sh
```

- 実行前に Polyphony を終了してください。起動中はスクリプトが停止します。
- インストール先に書き込めない場合は、`INSTALL_DIR` に書き込み可能なディレクトリを指定してください。
- 既存のアカウントデータ（UserDefaults / WebKit のデータストア）はアプリバンドル外にあり、リリースの置換では削除されません。

## アイコンが表示されない場合

`.build` 配下はビルド用の隠しディレクトリです。LaunchServices がビルド中のアプリを登録・更新せず、Finder / Dock が汎用アイコンを表示することがあります。実際、`.build` のアプリでは汎用アイコン、通常のディレクトリへコピーしたアプリでは AppIcon が表示されることを確認しています。

アイコン確認は `release.sh` で配置したアプリ、または通常のディレクトリへコピーしたアプリで行ってください。

それでも古いアイコンが残る場合は、次を順に実行します。

```sh
# アプリを LaunchServices に再登録
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /path/to/Polyphony.app

# Finder / Dock のアイコンキャッシュを更新
killall Dock
```

Dock が再起動します。改善しない場合は macOS を再起動してください。`sudo` は不要です。

## データ

アカウント一覧と選択状態は UserDefaults、Cookie・localStorage などはアカウント UUID ごとの WebKit データストアに保存されます。外部同期は行いません。

## ライセンス

ISC License。詳細は `LICENSE` を参照してください。
