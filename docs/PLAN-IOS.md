# iOS 実装プラン：PolyphonyIOS（M5）

- 対象 SPEC：`docs/SPEC.md` v0.24（§12 iOS 版、§10 AC-29〜AC-36）
- 前提：macOS 版 M4-5 完了。Xcode 27、iOS 27 SDK、Swift 6 言語モード、XcodeGen
- 作成日：2026-12-01
- 状態：**M5.3 実装完了**（iOS/macOS の起動時警告を解消。実機の Muse 動画確認はユーザー確認待ち）
- 作業ブランチ：`ios`（`main` から作成。push・main マージは指示があるまで行わない）
- 参考：なし。外部実装は参照しない

## 1. ゴール

macOS 版のアカウント分離・ブラウザタブ・URL ポリシー・保存処理を共通ロジックとして再利用し、iPhone / iPad 向けの最小 UI を持つ `PolyphonyIOS` を同一リポジトリに追加する。macOS ターゲットの挙動は変更しない。

## 2. スコープ

### 2.1 やること

- `project.yml` に iOS ターゲット `PolyphonyIOS` を追加
- iOS 用 UI（横スクロールタブバー、ロケーションバー、WebView 表示、アカウント追加シート）
- 共通ロジックの iOS ターゲットへの再利用
- iOS 用 AppIcon（既存画像から生成、1024 marketing を含む）
- iOS のインライン動画再生ポリシー（Muse のエージェント表示対策）
- 狭い画面で「Enterで改行」の文字ラベルを隠し、スイッチだけにするレスポンシブ表示
- 起動・タブ切替・ブラウザタブ追加時の SwiftUI `Publishing changes` 警告の解消
- macOS テストの維持と iOS ビルド確認
- `docs/SPEC.md` / `docs/PLAN-IOS.md` / `docs/INSTALL-IOS.md` の整備

### 2.2 やらないこと

- iOS 用の独自データモデル・独自保存形式
- iPad の Split View / Slide Over 専用 UI
- iOS 実機向けの署名・配布・App Store 提出
- iOS 用 UI テストターゲット
- macOS 版の UI・挙動の変更
- アカウント削除 UI（iOS の最小構成では追加・名前変更のみ）

## 3. 構成

### 3.1 iOS ターゲット

- target: `PolyphonyIOS`
- type: application
- platform: iOS
- deployment target: 27.0
- Bundle ID: `net.wizard-limit.polyphony.ios`
- Product Name: `Polyphony`
- `TARGETED_DEVICE_FAMILY`: `1,2`
- `CODE_SIGN_STYLE`: Automatic
- `DEVELOPMENT_TEAM`: 空
- scheme: `PolyphonyIOS`

macOS ターゲット `Polyphony` と `PolyphonyTests` の設定・ソースは変更しない。

### 3.2 共通ロジック

iOS ターゲットに含めるもの:

- `AccountStore` / `AccountSessionStore` / `AccountMaintenance` / `AccountUICoordinator`
- `BrowserTabStore` / `BrowserSessionStore` / `BrowserTabOpener`
- `BrowserURL` / `BrowserLastURLStore` / `LastURLStore` / `URLPolicy`
- `EnterNewlineSetting` / `TabSelectionStore`
- `WebViewModel` / `MuseTextInputScript`
- `AccountEditorSheet`（`AccountEditorRequest` 型の共有のため）

iOS から除外するもの:

- AppKit 依存: `WindowFrameAccessor` / `WindowFrameClamping`
- macOS 専用 UI: `ContentView` / `AccountTabBar` / `AccountCommands` / `AccountWebView` / `BrowserLocationBar` / `BrowserWebView` / `WebControlBar` / `PolyphonyApp` / `WebView`
- macOS 用 `Assets.xcassets`（iOS 用 AppIcon と分離）

共通ロジックは Foundation / Combine / WebKit / SwiftUI / os のみを使う。AppKit 依存は iOS ターゲットに含めない。

### 3.3 iOS UI

- `PolyphonyIOS/PolyphonyIOSApp.swift`: `@main` と `WindowGroup`
- `IOSContentView.swift`: 2 ペインではなく、上部タブバー + コンテンツの 1 画面
- `IOSTabBar.swift`:
  - 横スクロールのタブバー
  - Muse アカウントタブとブラウザタブ
  - タブバー右端の + は Muse アカウント追加（5 件時は無効）
  - ブラウザタブの ×、ページ title、末尾省略
- `IOSWebViews.swift`:
  - `IOSAccountWebView`: 戻る・進む・再読み込み・ホーム
  - `IOSBrowserWebView`: ロケーションバー（戻る・進む・再読み込み・URL 入力・ブラウザタブ追加 +）
  - `IOSWebView`: `UIViewRepresentable` で共通 `WKWebView` を表示
  - エラー表示と再読み込み
- `IOSAccountEditorView.swift`:
  - アカウント追加・名前変更の iOS 用フォーム
- `Enterで改行` トグル:
  - `IOSContentView` で `EnterNewlineSetting` をアカウント・ブラウザ両方のセッションへ反映
  - 送信はサイトの送信ボタンでよい。Ctrl+Enter は必須ではない
  - ログイン・認証系の入力欄とロケーションバーは対象外

### 3.4 データ・分離

- Muse アカウントは従来どおり `WKWebsiteDataStore(forIdentifier:)` で分離
- ブラウザタブは `WKWebsiteDataStore.default()` を共有
- ブラウザタブはアカウント 5 件上限に数えない
- 外部リンクはアプリ内の新規ブラウザタブで開く
- `blob:` のサブフレームポリシーは macOS と同じ
- ブラウザタブは常に最低 1 枚。最後の 1 枚を閉じたら空タブを 1 枚作成して選択
- iOS と macOS のデータは Bundle ID が異なるため共有しない

### 3.5 iPad

- 同じ SwiftUI 画面を広げて使う
- タブバーは横スクロール、WebView とロケーションバーは利用可能な幅に追従
- Split View 等の専用 UI は作らない

### 3.6 メディア再生（M5.1）

- iOS の `WKWebViewConfiguration` で、iOS のときだけ次を設定する。
  - `allowsInlineMediaPlayback = true`
  - `mediaTypesRequiringUserActionForPlayback = []`
- 目的は、Muse のエージェント動画が送信後に全画面プレイヤーへ切り替わり、スワイプで閉じる挙動を防ぐこと。
- macOS の `WKWebViewConfiguration` は変更しない。
- `isElementFullscreenEnabled` は今回は iOS でも true のままにする。インライン再生で直らない場合の次の候補として、iOS のみ false にする案を残す（今回は適用しない）。
- 検証は iOS シミュレータで起動・スクリーンショットまで行う。実 Muse ログイン後のエージェント動画はユーザー確認待ち。

### 3.7 タブバーの幅対応（M5.2）

- `IOSTabBar` の横幅を測定し、`EnterNewlineLabelPolicy.shouldShowEnterNewlineLabel(width:)` でラベル表示を決める。
- しきい値は 560pt。560pt 未満（iPhone 縦向き程度）では「Enterで改行」の文字を隠し、トグルスイッチだけを残す。560pt 以上（iPad、iPhone 横向きなど）ではラベルを表示する。
- スイッチの `accessibilityLabel` は「Enterで改行」のまま維持する。文字ラベルは `accessibilityHidden(true)` にして VoiceOver の重複読み上げを避ける。
- 幅の測定は `.onGeometryChange` を使い、`@State` の更新は幅が 0.5pt 以上変化したときだけ行う。タブ領域は `ScrollView` が残り幅を使う。
- 判定は純粋関数として共有コードに置き、macOS テストから検証できるようにする。

### 3.8 アイコン

- 既存の 1024×1024 AppIcon から iOS 用の 20 / 29 / 40 / 60 / 76 / 83.5 / 1024 px を生成
- `PolyphonyIOS/Assets.xcassets/AppIcon.appiconset` に iPhone / iPad / ios-marketing を設定
- ソース画像は既存の macOS AppIcon を再利用し、新しい画像素材は追加しない

### 3.9 SwiftUI更新警告の解消（M5.3）

- 発生箇所:
  - `IOSContentView.setup()` が `onAppear` 中に `BrowserTabStore` / `TabSelectionStore` / `AccountStore` を同期更新していた。
  - `IOSWebView.makeUIView` がビュー更新中に `WebViewModel.loadInitialPageIfNeeded()` を呼び、`@Published` の `currentURL` 等を更新していた。
  - macOS でも `ContentView` の onAppear と `WebView.makeNSView` に同種の経路があった。
- 対策:
  - `Task { @MainActor in await Task.yield(); ... }` で次の main actor ターンへ遅延する。
  - iOS の `setupState()` と初期ページ読み込みを遅延。
  - macOS の `scheduleSetup()` と `WebView.makeNSView` の初期読み込みも同様に遅延。
  - ビューの構造・表示・保存処理は変えない。
- `session(for:)` の body 内呼び出しは、遅延後は警告源にならなかったため変更しない。
- 検証:
  - iOS Simulator で `log stream` を流し、起動時 0 件、タブ切替 0 件、ブラウザタブ追加 0 件を確認。
  - macOS Debug 起動でも 0 件を確認。
  - macOS テスト全件、iOS ビルド・シミュレータ起動を確認。

## 4. 検証

- macOS:
  - `xcodegen generate`
  - macOS build
  - `xcodebuild ... test` が全件成功
- iOS:
  - `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" -derivedDataPath .build/ios CODE_SIGNING_ALLOWED=NO build`
  - iOS Simulator（iPhone 18 Pro、UDID `C3D4E3C1-8BC8-4247-A43E-32BD9EBB32F0`）向けにビルド
  - `simctl install` / `launch` / `screenshot` で起動と主要画面を確認
  - iPhone 18 Pro（縦向き、狭い幅）でスイッチのみ、iPad Pro 13-inch（広い幅）でラベル表示をスクリーンショット確認
  - `log stream` で起動時・タブ切替時・ブラウザタブ追加時の SwiftUI 警告が 0 件であることを確認
- iOS 用 UI テストターゲットは作らず、共通ロジックは macOS の単体テストで担保する

## 5. 受け入れ条件

SPEC §10 の AC-29〜AC-34 に対応する。

- **AC-29** `PolyphonyIOS` が generic/platform=iOS でビルドできる
- **AC-30** アカウント分離、default ストア共有、5 件上限、外部リンク、blob ポリシーが macOS と共通
- **AC-31** iOS UI にタブバー、アカウント追加 +、ブラウザタブ追加 +、×、title、最低 1 枚、ロケーションバー、Enterで改行トグルがある
- **AC-32** iPad で同じ画面を広げて使え、1024 marketing を含む iOS AppIcon がある
- **AC-33** iOS ターゲット追加後も macOS の全テストが成功する
- **AC-34** iOS の WKWebView がインライン動画再生を許可し、Muse のエージェント動画が全画面プレイヤーに切り替わらない設定になっている。macOS の設定は変わらない
- **AC-35** iOS のタブバー幅が 560pt 未満では「Enterで改行」の文字を隠してスイッチだけを表示し、560pt 以上ではラベルを表示する。accessibilityLabel は常に「Enterで改行」
- **AC-36** iOS/macOS の起動時、タブ切替時、ブラウザタブ追加時に SwiftUI の `Publishing changes from within view updates` 警告が出ない

## 6. リスクと未確認

| リスク | 対応 |
| --- | --- |
| iOS UI はコンパイル確認のみで、実機・シミュレータの操作確認ができていない | ユーザー確認待ち。Xcode の Team 設定後に実機で確認する |
| シミュレータランタイムが環境に無い | 無理に導入せず、generic iOS build と macOS テストで確認する |
| 無料 Apple ID の 7 日制限 | `docs/INSTALL-IOS.md` に再インストール手順を記載 |
| iPad の画面崩れ | 固定幅を避け、横スクロールと可変幅で構成。実機確認待ち |
| iOS の WebKit 挙動差 | 共通の WebViewModel / URLPolicy を使い、macOS テストでロジックを担保。実機確認待ち |
| インライン再生で Muse の全画面表示が直らない | 次の候補として iOS のみ `isElementFullscreenEnabled = false` を検討。今回は適用しない |
| iOS の自動再生を許可する影響 | Muse のエージェント表示対策として iOS のみ設定。macOS は変更しない |
| 幅の測定による再レイアウト | `.onGeometryChange` で幅の変化が 0.5pt を超えたときだけ `@State` を更新し、しきい値の純粋関数で表示を決める |
| SwiftUI の更新中 Publishing 警告 | 初期設定と初期ページ読み込みを次の main actor ターンへ遅延。macOS も同じ経路を修正 |

## 7. 報告時に確認する項目

- macOS のテスト件数と結果
- iOS のビルド結果とターゲット設定
- iOS AppIcon の同梱
- 実機・シミュレータで未確認の項目
- コミットハッシュ
