# M6 実装プラン：アカウントタブのポップアップ対応

- 対象 SPEC：`docs/SPEC.md` v0.29（§2 スコープ、§4.3 ログイン方式、§4.7 ナビゲーションと外部リンク、§10 受け入れ条件、§12 iOS 版）
- 前提：M4-5 / iOS 版 実装完了。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen。macOS の build / test と iOS のビルドが通る状態
- 作成日：2026-12-10
- 状態：**M6-1〜M6-3 実装済み（M6 完了。実機確認の一部は未確認）**
- 作業ブランチ：`m6`（`main` から作成。このプランは M6-1 のコミットに含める）
- 参考：なし。外部実装は参照しない

> このマイルストーンは M6-1（ポリシー・共通セッション・macOS 表示）、M6-2（iOS 表示・ライフサイクル）、M6-3（SPEC・回帰・手動確認）の 3 段階で構成する。各段階の終了時にビルド・テスト・コミットを行い、次の段階へは進まない。

## 1. 背景と原因

### 1.1 現象

macOS 版の Muse アカウントタブでコネクタを接続しようとすると、次のエラーが表示される。

> リンクページを開けませんでした。ポップアップを許可してから、もう一度実行してください。

この文言は Polyphony の文字列ではなく、Muse Web アプリの i18n 文字列である。Polyphony にはポップアップを許可する設定がないため、この案内に従って設定を変えても解決しない。コネクタの種類は不明（その他）だが、原因はコネクタ固有ではなく、Muse のコネクタ接続 UI が共通して使う `window.open` の扱いにある。

### 1.2 原因

1. Polyphony は `WKUIDelegate.webView(_:createWebViewWith:for:windowFeatures:)` を実装しているが、**すべての分岐で `nil` を返している**（`Polyphony/WebViewModel.swift:696-728`）。
   - ブラウザモードは `webView.load` したうえで `nil` を返す（`WebViewModel.swift:709-714`）。
   - アカウントモードは `about:blank` を `URLPolicy.isAllowed` で再判定するため、同じ WebView への読み込みすら行われず、最後に `nil` を返す（`WebViewModel.swift:716-727`）。
2. `URLPolicy.isAllowed` は `http`/`https` のみを許可する（`Polyphony/URLPolicy.swift:25-33`、`:75-80`）。`URLPolicy.accountIntent` は `about:blank` を `.allow` にする（`URLPolicy.swift:45-47`）が、`createWebViewWith` はその判定結果ではなく `isAllowed` で再判定している。
3. Muse のコネクタ接続 UI は、クリック時に `window.open("about:blank", "_blank")` を実行し、戻り値のハンドル `n` を保持する。`n.opener = null` にした後、リンク取得要求の完了時に `null == n` なら `popup_blocked` として上記のエラーを表示する（2026-12-10 時点で確認した Muse 配信 JS の挙動）。
4. `createWebViewWith` が `nil` を返すと WebKit は新しいウィンドウを提供せず、JS の `window.open` は `null` を返す。したがって、Muse のリンク取得が成功しても、ハンドルが `null` のためエラー表示になる。Muse 側のバックエンドやログインセッションの失敗ではない。
5. 同じ WebView への `load` や、ブラウザタブ・OS 既定ブラウザへの委譲では、`window.open` の戻り値を非 `null` にできない。Muse はハンドルの `closed` を監視し、`callbackWindow` として保持するため、別タブ・別ブラウザでは接続完了を検知できない。

### 1.3 データストアの前提

- アカウントタブは `WKWebsiteDataStore(forIdentifier:)` を使う（`Polyphony/AccountSessionStore.swift:19`）。
- ブラウザタブは `WKWebsiteDataStore.default()` を共有する（`Polyphony/BrowserSessionStore.swift:17`）。
- コネクタ接続の OAuth をブラウザタブで行うと、アカウント側の Cookie・localStorage と共有されない。ポップアップはアカウントのデータストアを引き継ぐ必要がある。

### 1.4 なぜ今回の範囲で直すのか

`docs/SPEC.md:151` は「ポップアップ等の要求が判明した場合は、回避実装をせず仕様変更として扱う」としている。今回は原因が特定できたため、仕様変更としてアカウントタブのポップアップ対応を追加する。ブラウザタブのポップアップは、任意サイトの `window.open` をどこまで許すかという別の設計が必要になるため、今回のスコープ外とする。

## 2. ゴール

M6-1〜M6-3 の終了時点で、次が言える状態にする。

- macOS 版の Muse アカウントタブで、コネクタ接続時にアプリ内のポップアップウィンドウが開き、「ポップアップを許可してください」エラーが表示されない。
- iOS 版でも同じ操作でアプリ内のモーダルポップアップが開く。
- ポップアップは親アカウントと同じデータストアを使い、OAuth の Cookie・localStorage を親と共有する。別アカウントとは共有しない。
- ポップアップ内の認証が完了すると、Muse が `window.close()` またはページ遷移で接続完了を検知し、ポップアップが閉じる。
- ユーザーが閉じた場合も、Muse の `window.open` ハンドルの `closed` が成立し、孤児ウィンドウが残らない。
- ポップアップ内の遷移は、初期 `about:blank` と https を許可し、危険なスキームと http メインフレームを拒否する。現在のホストをタイトルまたはサブタイトルに表示する。
- 既存のアカウント分離、ログイン、ブラウザタブ、最終 URL 保存、Enter 改行、Markdown コピー、HTML ダウンロードが壊れない。
- ブラウザタブの `window.open` の挙動は変更しない。

## 3. スコープ

### 3.1 やること

- アカウントタブの新しいウィンドウ要求（`window.open` / `target=_blank`）のうち、`about:blank` と、スクリプト由来の `window.open` による https をアプリ内ポップアップとして開く。
- `WKUIDelegate.createWebViewWith` で、WebKit が渡す `configuration` から子 `WKWebView` を生成して返す。
- 親アカウントのデータストアを引き継ぎ、親の Muse 用ユーザースクリプトを子に注入しない。
- ポップアップ専用のナビゲーションポリシー（スキーム・ホスト・サブフレーム・blob）。
- macOS の別ウィンドウ表示（サイズ、位置、フォーカス、タイトル、ホスト表示、閉じる）。
- iOS のモーダル表示（ページシート、ナビゲーションバー、タイトル、ホスト表示、閉じる、スワイプ）。
- `window.close()` / `webViewDidClose` / ユーザー操作 / アカウント削除 / メインウィンドウ終了 / アプリ終了時の後始末。
- 複数ポップアップ、ポップアップからのポップアップ、深さ上限。
- ポップアップ表示中のタブ切替・アカウント切替の扱い。
- ポップアップのライフサイクルログ（ホスト名まで。クエリ・フラグメントは出さない）。
- `docs/SPEC.md` の仕様変更と受け入れ条件の追加。
- 単体テストと手動確認項目の整備。

### 3.2 やらないこと

- **ブラウザタブのポップアップ対応**。ブラウザタブは任意サイトを開くため、`window.open` を新しいウィンドウにするか同一タブにするか、ダウンロードや権限をどう扱うかという別の設計が必要になる。現状の「http/https は同じタブで開く」を維持する。ブラウザタブの `window.open` は引き続き `null` を返し得るが、今回のコネクタ接続はアカウントタブの経路なので対象外とする。
- OS 既定ブラウザ（Safari 等）への委譲。
- `ASWebAuthenticationSession` への置き換え。
- ポップアップの永続化・再起動後の復元。
- ポップアップのアドレスバー、戻る・進む、ブックマーク、履歴、ダウンロード管理 UI。
- JavaScript の alert / confirm / prompt、Basic 認証、クライアント証明書、カメラ・マイク・位置情報などの権限要求への独自対応。必要になった場合は別途仕様変更とする。
- Muse のログイン方式、アカウント分離、最終 URL 保存、ブラウザタブの既存挙動の変更。
- テレメトリ・解析 SDK・クラッシュ送信の追加。

## 4. 設計

### 4.1 全体像

- `WebViewModel` の `createWebViewWith` で、アカウントモードかつポップアップ対象の要求時に `PopupWebSession` を生成する。`about:blank` はナビゲーション種別を問わず対象とし、https はスクリプト由来（`navigationType == .other`）を対象とする。
- `PopupWebSession` が子 `WKWebView`、ナビゲーションデリゲート、UI デリゲート、子ポップアップの一覧、閉じる処理を持つ。
- 表示はプラットフォーム別のプレゼンタに委譲する。
  - macOS：`MacPopupPresenter` が `NSWindow` を作る。
  - iOS：`IOSPopupPresenter` が `UINavigationController` + `PopupViewController` をページシートで出す。
- `WebViewModel` は既存の `onOpenInBrowserTab` と同様に、`onPopupPresent` / `onPopupDismiss` のクロージャを持つ。`AccountSessionStore` が全アカウントセッションへ伝播する。
- 子 `WKWebView` は `createWebViewWith` の戻り値として同期的に返す。WebKit が初期リクエストを読み込むため、アプリ側で同じリクエストを再度 `load` しない。
- 追加する共有ファイル：
  - `Polyphony/PopupNavigationPolicy.swift`
  - `Polyphony/PopupWebSession.swift`
- 追加する macOS 専用ファイル：
  - `Polyphony/MacPopupPresenter.swift`
- 追加する iOS 専用ファイル：
  - `PolyphonyIOS/IOSPopupPresenter.swift`
  - `PolyphonyIOS/PopupViewController.swift`
- `project.yml` の iOS ターゲット `excludes` に `MacPopupPresenter.swift` を追加する。共有ファイルは `Polyphony` 配下に置くことで両ターゲットに含める。

### 4.2 ポップアップを生成する条件

アカウントモードの `createWebViewWith` で、次の場合にポップアップを生成する。

- 要求 URL が `about:blank`（URL が `nil` の場合は `about:blank` とみなす）。ナビゲーション種別は問わない。
- `navigationType == .other`（スクリプトの `window.open`）で、URL が `https`。ホストは問わない。
- `onPopupPresent` が設定されている（プレゼンタ未設定時に不可視の WebView を返さないため）。

`window.open` と `target=_blank` リンクは、`WKNavigationAction.navigationType` で区別する。`window.open` は `.other`、リンククリックは `.linkActivated`、フォーム送信は `.formSubmitted` になる想定だが、実装時にログで確認する。

| 要求 | 挙動 |
| --- | --- |
| `about:blank` | アプリ内ポップアップを生成して返す |
| `.other` の https（ホスト不問） | アプリ内ポップアップを生成して返す |
| `.linkActivated` / `.formSubmitted` の許可ドメイン http/https | 従来どおり同じ WebView に読み込む（`WebViewModel.swift:716-721`） |
| `.linkActivated` / `.formSubmitted` の許可ドメイン外 http/https | 従来どおり新しいブラウザタブで開く（`WebViewModel.swift:722-723`） |
| その他のスキーム | 従来どおり開かない |

- `.other` の http はポップアップにしない。ポップアップのメインフレームは https のみ許可するため、既存の許可ドメイン判定（同じ WebView / ブラウザタブ）に委ねる。
- 判定は `PopupNavigationPolicy.shouldOpenPopup(url:navigationType:hasPresenter:)` のような純粋関数に切り出し、単体テストできるようにする。
- `createWebViewWith` は判定と生成を internal な `makePopupIfNeeded(url:navigationType:)` に委譲し、`WKNavigationAction` を組み立てずに単体テストできるようにする。
- `onPopupPresent` が未設定の場合は、従来どおり `nil` を返し、`popup_presenter_missing` をログに残す。
- ブラウザモードは変更しない。
- `target=_blank` リンクは従来の挙動を維持する。Muse のコネクタ接続は `window.open` を使うため対象になる。将来 `target=_blank` を使うコネクタが見つかった場合は、対象を広げるかを別途判断する（§11）。

### 4.3 データストアと configuration の扱い

WebKit が `createWebViewWith` に渡す `configuration` は、親 `WKWebView` の `configuration` のコピーである。親の `websiteDataStore`（アカウント UUID のストア）をそのまま指すため、**新しい `WKWebViewConfiguration` を作らない**。`websiteDataStore` を `.default()` や新しい `WKWebsiteDataStore(forIdentifier:)` に差し替えない。

子 `WKWebView` の生成手順は次のとおり。

1. 渡された `configuration` を受け取る。
2. `configuration.userContentController` だけを新しい空の `WKUserContentController` に差し替える。
3. `WKWebView(frame: .zero, configuration: configuration)` を生成する。
4. `navigationDelegate` / `uiDelegate` に `PopupWebSession` を設定する。
5. 生成した WebView をプレゼンタに渡し、`createWebViewWith` の戻り値として返す。

`userContentController` を差し替える理由：

- 親のコントローラには Muse 用の Enter 改行、title 監視、動画 poster、Markdown コピー、HTML プレビューのスクリプトが入っている。これらを OAuth ページに注入すると、ログイン入力の挙動を変えたり、親の `pageTitle` をポップアップのタイトルで上書きしたりする。
- 親の title メッセージハンドラは親 `WebViewModel` を弱参照しているため、子の title 通知が親の状態を更新してしまう。
- 子ではタイトルを `WKWebView.title` の監視とナビゲーション完了で取得する。ユーザースクリプトは注入しない。

データストアの同一性は、単体テストで「手動で作った configuration にアカウントストアを設定し、`PopupWebSession` 生成後の `webView.configuration.websiteDataStore.identifier` がアカウント UUID と一致すること」を確認する。`WKWebsiteDataStore.identifier` は macOS 14 / iOS 17 以降で利用できる。実画面では、ポップアップでログインした状態が同じアカウントタブに反映されることを手動確認する。

### 4.4 ポップアップ内のナビゲーションポリシー

`PopupNavigationPolicy` を追加し、`WebViewModel` の `accountIntent` とは分けて判定する。ポップアップは OAuth のリダイレクトを追うため、アカウントタブ本体より広いホストを許可する。

| 遷移 | メインフレーム | サブフレーム |
| --- | --- | --- |
| `about:blank` | 許可 | 許可 |
| `https` | 任意のホストを許可 | 許可 |
| `http` | 拒否 | 許可 |
| `blob:` | 拒否 | 元 URL が `http`/`https` なら許可 |
| `javascript:` / `data:` / `file:` / 独自スキーム | 拒否 | 拒否 |

- ポップアップのメインフレームを https に限定し、http へのダウングレードを防ぐ。
- ホストを許可リストに限定しない理由：コネクタの種類が不明で、OAuth プロバイダとリダイレクト先も多様なため。`agent.meta.ai` のように現在の `URLPolicy` の許可サフィックス（`muse.ai`、`facebook.com`、`instagram.com`、`meta.com`）に含まれないホストも、コネクタ接続では正当に使われ得る。
- セキュリティ上のリスク：任意の https ページをアプリ内ウィンドウに表示できるため、フィッシングページが開かれる可能性がある。対策として、ポップアップのタイトルまたはサブタイトルに現在のホストを表示し、ユーザーが遷移先を確認できるようにする。アドレスバーの編集や認証情報の自動入力は行わない。http メインフレームと危険なスキームは拒否する。
- ポップアップ内の `target=_blank` も同じポリシーで判定し、子ポップアップを作る（§4.7）。
- `shouldPerformDownload` が true の遷移はキャンセルし、ホストだけをログに残す。ポップアップ内のダウンロードは非スコープ。
- ポップアップのナビゲーションで親の `onURLChange` を呼ばない。最終 URL 保存の対象にしない。

### 4.5 macOS の表示

- **別ウィンドウ**を使う（シートではない）。OAuth は親画面と独立して操作でき、複数・ネストのポップアップも扱いやすいため。
- `MacPopupPresenter` が `NSWindow` を生成し、`contentView` に子 `WKWebView` を置く。
- スタイル：`.titled`、`.closable`、`.resizable`、`.miniaturizable`。`isReleasedWhenClosed = false`。
- サイズ：`WKWindowFeatures` の `width` / `height` があれば使い、360〜1200 × 480〜1000 にクランプする。なければ 480×720。`x` / `y` は無視し、親ウィンドウの中央を基準に配置する。その後、そのウィンドウがある画面の `NSScreen.visibleFrame`（メニューバー・Dock を除く）に収まるよう原点を補正し、可視領域より大きい場合は可視領域のサイズまで縮める（最小 360×480 を維持）。親ウィンドウが取れない場合は可視領域の中央に置き、同じ補正を通す。
- 親ウィンドウは `parent.webView.window` を使う。取得できない場合は `NSApp.keyWindow` → `NSApp.mainWindow` の順にフォールバックする。
- フォーカス：`makeKeyAndOrderFront(nil)` でキーウィンドウにし、必要なら `NSApp.activate()` でアプリを前面にする。ユーザー操作が起点なのでフォーカス移動は許容する。
- タイトル：ページ title を `window.title` に、ホストを `window.subtitle` に入れる。title が空ならホスト、ホストもなければ「接続」を表示する。
- 閉じる：タイトルバーの ×、Esc（`NSWindow` の `cancelOperation`）、ページの `window.close()`。`NSWindowDelegate.windowWillClose` で `PopupWebSession.close(reason: .user)` を呼ぶ。
- 表示中は親ウィンドウを操作できる。ポップアップは独立したウィンドウとして前面に出す。
- 複数ポップアップは `[UUID: NSWindow]` で保持し、それぞれ独立して表示する。ポップアップからのポップアップは、親ポップアップの中央に子ウィンドウを出す。
- メインウィンドウが閉じられたら、すべてのポップアップを閉じる。アプリ終了時も残さない。

### 4.6 iOS の表示

- `IOSPopupPresenter` が、アクティブな `UIWindowScene` のキーウィンドウから最上位の `UIViewController` を探し、そこからモーダルを出す。既にポップアップが表示されている場合は、その最上位から子を出すことでネストする。
- `UINavigationController(rootViewController: PopupViewController)` を `modalPresentationStyle = .pageSheet` で表示する。iPad では中央のシート、iPhone ではページシートになる。
- `sheetPresentationController?.prefersGrabberVisible = true`。スワイプで閉じられるようにし、`UIAdaptivePresentationControllerDelegate.presentationControllerDidDismiss` で `PopupWebSession.close(reason: .user)` を呼ぶ。
- `PopupViewController` は子 `WKWebView` を全面に置き、ナビゲーションバーに次を表示する。
  - タイトル：ページ title。空なら「接続」。
  - prompt（タイトルの上）：現在のホスト。ホストがない場合は空。
  - 左バーボタン：「閉じる」。`PopupWebSession.close(reason: .user)` を呼ぶ。
- タイトル・ホストはナビゲーション完了と `title` の監視で更新する。
- フォーカスはモーダル表示により自動的に移る。サイズはページシートの既定に任せる。
- ポップアップ表示中はタブ切替・アカウント切替ができない（モーダルが前面を塞ぐ）。これは今回の仕様とし、ユーザーが閉じた後に操作を再開する。アプリがバックグラウンドになってもポップアップは保持し、復帰後に続きを操作できる。
- シーンが破棄された場合は、そのシーンのポップアップを閉じる。

### 4.7 閉じる・後始末

`PopupWebSession.close(reason:)` を冪等にする。閉じる理由は `.pageClosed`、`.user`、`.parentClosed`、`.accountDeleted`、`.appTerminating` など。

1. 既に閉じていれば何もしない。
2. 子ポップアップを先に閉じる。
3. `webView.stopLoading()` を呼ぶ。
4. `navigationDelegate` / `uiDelegate` を `nil` にする。
5. 親ビューから `removeFromSuperview()` する。
6. プレゼンタに dismiss を依頼し、ウィンドウ / モーダルを閉じる。
7. 親 `WebViewModel` のポップアップ一覧から自身を除く。
8. クロージャや delegate の参照を外し、`WKWebView` への強い参照を残さない。

- **`window.close()`**：`WKUIDelegate.webViewDidClose` が呼ばれる。`PopupWebSession` は `.pageClosed` として UI を閉じ、後始末する。WebKit が既にページを閉じているため、`n.closed` は成立する。
- **ユーザーが閉じる**（×、Esc、スワイプ、「閉じる」）：アプリ起点の閉じる操作では、まず `window.close()` を best-effort で評価し、ページ側のウィンドウを閉じる。評価できない場合や応答がない場合も、stopLoading・delegate 解除・ビュー解放まで完了させる。`n.closed` が成立することを手動確認し、成立しない場合は `window.close()` の評価タイミングを調整する。
- **親アカウントの削除**：`AccountSessionStore.removeSession(for:)` の前に `model.closeAllPopups(reason: .accountDeleted)` を呼び、データストア削除より先にポップアップを閉じる。
- **メインウィンドウの終了**：macOS のメインウィンドウが閉じられたら、`MacPopupPresenter.closeAll()` を呼ぶ。SwiftUI の `onDisappear` に加え、`NSWindow.willCloseNotification` でメインウィンドウを検知する。
- **アプリ終了**：ポップアップは永続化しない。`willTerminate` では保存処理を優先し、ポップアップは OS の終了処理に任せる。必要なら `closeAll` を呼んでもよいが、終了を遅らせない。
- ポップアップの最終 URL は保存しない。再起動後に復元しない。

### 4.8 複数・ネスト・切替・終了

- 複数ポップアップ：親 `WebViewModel` が `[UUID: PopupWebSession]` で保持する。macOS は複数ウィンドウ、iOS は最上位からのモーダルで、それぞれ独立して閉じられる。
- ポップアップからのポップアップ：`PopupWebSession` も `WKUIDelegate.createWebViewWith` を実装し、`about:blank` または https の要求に対して子セッションを生成する。`depth` を 1 ずつ増やし、**上限 3** を超えたら生成せず `popup_depth_exceeded` をログに残す。上限時は `nil` を返す。
- 親ポップアップを閉じると、子孫ポップアップも再帰的に閉じる。
- macOS でアカウントタブを切り替えても、ポップアップは閉じない。ポップアップは発生元アカウントのデータストアを使い続ける。アカウントを削除したら、そのアカウントのポップアップを閉じる。
- iOS はモーダルが前面を塞ぐため、ポップアップ表示中のタブ切替・アカウント切替はできない。閉じた後に再開する。
- ブラウザタブの切替はポップアップに影響しない。
- アプリ終了・シーン破棄でポップアップは残さない。

### 4.9 ログ

`Logger(subsystem: "net.wizard-limit.polyphony", category: "popup")` を追加する。

- 記録する：open / close（理由）、ブロックしたスキーム、ホスト、深さ、プレゼンタ未設定、上限超過。
- 記録しない：クエリ・フラグメントを含む URL、Cookie、認証コード、メールアドレス、電話番号、ページ内容。
- ホスト名は `privacy: .public` でよいが、URL 全体は出さない（`docs/SPEC.md:383` の方針に合わせる）。

## 5. 仕様変更（docs/SPEC.md）

実装と同時に次を更新する。実装後の SPEC は v0.30 とする。

1. **§2.1 やること**：アカウントタブのコネクタ接続などの新しいウィンドウ要求を、アプリ内ポップアップで開くことを追加する。
2. **§2.2 やらないこと**：ブラウザタブのポップアップ対応、OS 既定ブラウザへの委譲、ポップアップの永続化・復元を明記する。
3. **§4.1 機能一覧**：F-26「アカウントタブのポップアップ」を追加する。概要は「`about:blank` とスクリプトの `window.open` による https を、アプリ内の子 WebView で開き、OAuth を完了できる。アカウントのデータストアを引き継ぐ」。
4. **§4.3 ログイン方式（151 行目）**：現行の「ポップアップ等は回避実装せず仕様変更として扱う」を、「ログインやコネクタ接続でポップアップが必要な場合は、アプリ内の子 WKWebView で開く（§4.13）。独自スキームや外部ブラウザ要求は引き続き仕様変更として扱う」に変更する。
5. **§4.7 ナビゲーションと外部リンク（191 行目）**：現行の「新しいウィンドウ要求は許可ドメイン外の http/https をブラウザタブで開く」を、次のように変更する。
   - `about:blank` はアプリ内ポップアップ。
   - スクリプトの `window.open`（`navigationType == .other`）による https は、ホストを問わずアプリ内ポップアップ。
   - `target=_blank` リンク（`.linkActivated`）の許可ドメインの http/https は従来どおり同じ WebView。
   - `target=_blank` リンクの許可ドメイン外の http/https は従来どおり新しいブラウザタブ。
   - ポップアップ内は https のメインフレームを任意ホストで許可し、http メインフレームと危険なスキームを拒否する。
6. **§4.13 アカウントタブのポップアップ（新設）**：§4.2〜§4.8 の内容を仕様として記載する。
   - 生成条件（`about:blank`、スクリプトの `window.open`、`navigationType` の区別）、`configuration` とデータストアの引き継ぎ、親スクリプトを注入しないこと。
   - ナビゲーションポリシー（https 任意ホスト、http メインフレーム拒否、サブフレーム、blob、危険スキーム）。
   - macOS の別ウィンドウ、iOS のページシート、タイトルとホスト表示。
   - `window.close()` / ユーザー操作 / アカウント削除 / メインウィンドウ終了 / アプリ終了時の後始末。
   - 複数・ネスト（上限 3）、タブ切替・アカウント切替の扱い。
   - 永続化しないこと、ログの方針、セキュリティ上の注意。
7. **§5.1 メインウィンドウ / §5.5 メニュー**：macOS の Esc と閉じるボタン、iOS の「閉じる」とスワイプを追記する。必要ならポップアップのキーボード操作を追加する。
8. **§6.2 出力とログ**：ポップアップの open / close / block をホスト名まで記録することを追記する。
9. **§10 受け入れ条件**：AC-40〜AC-45 を追加する（§7）。
10. **§12 iOS 版**：アカウントタブのポップアップをページシートで表示することを追記する。
11. **§13 変更履歴**：v0.30 の行を追加する。日付は実装日とする。

## 6. 実装単位

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M6-1 | ポリシー・共通セッション・macOS 表示 | `PopupNavigationPolicy`、`PopupWebSession`、`WebViewModel` の統合、`MacPopupPresenter` を実装する。macOS の build / test が通り、ポリシーとセッションの単体テストが成功する。Muse の実コネクタでの表示確認はユーザー確認待ち。`M6-1: アカウントタブのポップアップ基盤とmacOS表示` でコミットする |
| M6-2 | iOS 表示・ライフサイクル | `IOSPopupPresenter` と `PopupViewController` を実装し、閉じる・複数・ネスト・アカウント削除・メインウィンドウ終了を仕上げる。macOS の build / test と iOS のビルドが通り、ライフサイクルの単体テストが成功する。iOS 実機の操作確認はユーザー確認待ち。`M6-2: iOSポップアップ表示とライフサイクル` でコミットする |
| M6-3 | SPEC 確定・回帰・手動確認 | §5 の SPEC 更新、AC-40〜AC-45 の整理、既存テストの回帰確認、手動確認チェックリストの実施と記録を行う。macOS の build / test と iOS のビルドが通り、未確認項目を報告に明記する。`M6-3: ポップアップ対応の仕様と回帰確認` でコミットする |

進め方：

1. ポリシーとセッションの骨格、単体テスト
2. `WebViewModel` の `createWebViewWith` 統合、macOS プレゼンタ
3. macOS の表示・閉じる・タイトル・ホスト表示
4. iOS プレゼンタとモーダル、スワイプ・閉じる
5. 複数・ネスト・アカウント削除・メインウィンドウ終了
6. SPEC 更新、回帰テスト、手動確認
7. build / test、差分確認、コミット

## 7. 受け入れ条件

- **AC-40** macOS の Muse アカウントタブでコネクタ接続を実行すると、アプリ内のポップアップウィンドウが開き、「リンクページを開けませんでした。ポップアップを許可してから、もう一度実行してください。」が表示されない。ポップアップで認証を完了するとコネクタが接続され、ポップアップが閉じる。実コネクタでの確認はユーザー確認待ち。
- **AC-41** iOS の Muse アカウントタブで同じ操作をすると、ページシートのポップアップが開き、認証完了後に閉じる。実機での確認はユーザー確認待ち。
- **AC-42** ポップアップは親アカウントと同じデータストアを使い、Cookie・localStorage を親と共有する。別アカウントのポップアップとは共有しない。親の Muse 用ユーザースクリプト（Enter 改行、title 監視、動画 poster、Markdown コピー、HTML プレビュー）はポップアップに注入されない。
- **AC-43** ポップアップの初期 `about:blank` が許可され、メインフレームは https を任意ホストで許可する。http メインフレーム、`javascript:`、`data:`、`file:`、独自スキームは拒否される。現在のホストが macOS のサブタイトルまたは iOS の prompt に表示される。
- **AC-44** `window.close()`、macOS の × / Esc、iOS の「閉じる」/ スワイプでポップアップを閉じられる。閉じた後、Muse の `window.open` ハンドルの `closed` が成立し、孤児ウィンドウが残らない。アカウント削除、メインウィンドウ終了、アプリ終了でもポップアップが残らない。
- **AC-45** 複数ポップアップとポップアップからのポップアップが動作し、深さ上限を超えた場合は開かない。macOS でポップアップ表示中にタブ・アカウントを切り替えてもポップアップは維持され、発生元アカウントのデータストアを使う。ブラウザタブの `window.open` の挙動は変わらず、既存テストがすべて成功する。

## 8. テスト

### 8.1 単体テスト

- `PopupNavigationPolicyTests`
  - トリガー：`about:blank` は種別を問わず許可、`.other` の https はホストを問わず許可、`.other` の http は不許可、`.linkActivated` の許可ドメイン / 外部は不許可、プレゼンタなしは不許可、ブラウザモードは不許可、危険なスキームは不許可。
  - 初期：`about:blank` 許可、https 許可、http メインフレーム拒否、危険スキーム拒否。
  - メインフレーム：任意ホストの https 許可、http 拒否。
  - サブフレーム：http/https 許可、危険スキーム拒否。
  - blob：元 URL が http/https のサブフレームのみ許可、メインフレームは拒否。
  - 深さ上限：上限以下は許可、超過は拒否。
- `PopupWebSessionTests`
  - 渡された configuration のデータストアを引き継ぎ、`webView.configuration.websiteDataStore.identifier` がアカウント UUID と一致すること。
  - `userContentController.userScripts` が空であること（親スクリプトを注入しない）。
  - `close()` が冪等で、delegate を外し、子を閉じ、`onClose` を 1 回だけ呼ぶこと。
  - `webViewDidClose` が `.pageClosed` として閉じること。
  - ネストした `createWebViewWith` が子セッションを返し、上限超過で `nil` を返すこと。
  - title / host のフォールバック。
- `PopupWindowPlacementTests`
  - 可視領域に収まる場合は親ウィンドウ中央。
  - 下・上にはみ出す場合は可視領域内へ原点を補正。
  - メニューバー・Dock のインセットを尊重。
  - 可視領域より大きい場合はサイズを縮め、最小 360×480 を維持。
  - 親ウィンドウがない場合は可視領域の中央。
- `WebViewModelPopupTests`
  - `makePopupIfNeeded` が、アカウントモード + プレゼンタあり + `about:blank` で非 `nil` の WebView を返し、プレゼンタを呼び、親の一覧に登録すること。
  - アカウントモード + プレゼンタあり + `.other` の https（任意ホスト）で非 `nil` を返すこと。
  - アカウントモード + プレゼンタなしで `nil` を返すこと。
  - ブラウザモードでは `nil` を返し、ポップアップを作らないこと。
  - `.linkActivated` の許可ドメイン / 外部は `makePopupIfNeeded` が `nil` を返し、既存の同 WebView / ブラウザタブ分岐に委ねること。
- `AccountSessionStoreTests`（追加）
  - プレゼンタの設定が既存・新規セッションへ伝播すること。
  - `removeSession` がポップアップを閉じること。
- 既存テスト（`URLPolicyTests`、`BrowserTabOpenerTests`、`MuseTextInputScriptTests` 等）がすべて通ること。

### 8.2 ビルド

- macOS：
  - `xcodegen generate && xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
- iOS：
  - `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`

### 8.3 手動確認（ユーザー確認待ち）

Muse のログインと実コネクタ操作が必要なため、自動では再現できない。次をユーザーに確認してもらう。

1. macOS：Muse アカウントタブでコネクタ接続を実行し、ポップアップが開くこと。エラーが表示されないこと。
2. macOS：ポップアップで認証を完了し、コネクタが接続され、ポップアップが閉じること。
3. macOS：認証の途中で × / Esc で閉じ、もう一度接続できること。孤児ウィンドウが残らないこと。
4. macOS：ポップアップ表示中に別タブへ切り替えてもポップアップが残り、戻って続きを操作できること。
5. macOS：ポップアップ表示中にアカウントを削除すると、ポップアップが閉じること。
6. macOS：ポップアップ表示中にアプリを終了し、再起動後にポップアップが残っていないこと。
7. iOS：同じ接続操作でページシートが開き、認証完了後に閉じること。
8. iOS：スワイプ / 「閉じる」で閉じ、再度接続できること。バックグラウンド → 復帰でポップアップが維持されること。
9. ブラウザタブで `window.open` を使うページの挙動が従来どおりであること。
10. ログに URL 全体・クエリ・Cookie・認証情報が出ていないこと。

## 9. リスクと対応

| リスク | 影響 | 対応 |
| --- | --- | --- |
| ポップアップ内で任意の https を許可するため、フィッシングページを表示できる | ユーザーが偽のログイン画面に入力する可能性 | ホストをタイトル / サブタイトル / prompt に表示する。http メインフレームと危険なスキームを拒否する。認証情報の自動入力・保存をしない。仕様にリスクを明記する |
| データストアが親と共有されず、OAuth 後にログイン状態が反映されない | コネクタ接続が完了しない | 渡された `configuration` をそのまま使い、`websiteDataStore` を差し替えない。単体テストと手動確認で Cookie / localStorage の共有を確認する |
| アプリ起点の close で `window.open` ハンドルの `closed` が成立しない | Muse が完了を検知できず、待機したままになる | `window.close()` の評価と WebView の解放を組み合わせる。手動確認で `closed` の成立を確認し、必要なら close のタイミングを調整する |
| 親のユーザースクリプトを子に注入すると、OAuth の入力や title が壊れる | ログイン失敗・親タブの title 上書き | 子の `userContentController` を空にする。単体テストで `userScripts` が空であることを確認する |
| 複数・ネストのポップアップでウィンドウや参照が残る | メモリ増加・孤児ウィンドウ | 親が `[UUID: PopupWebSession]` で保持し、close で再帰的に子を閉じる。深さ上限 3。close を冪等にする |
| ポップアップ表示中にアカウントを削除すると、データストア削除と競合する | 削除失敗・クラッシュ | データストア削除の前に `closeAllPopups` を呼ぶ |
| iOS のモーダルがタブ切替を塞ぐ | 操作できない時間ができる | 今回の仕様として明記する。閉じた後に再開する。スワイプで閉じられるようにする |
| ブラウザタブの `window.open` は引き続き `null` を返す | 一部サイトのポップアップが動かない | 今回の非スコープとして明記する。必要なら別マイルストーンで対応する |
| `navigationType` の判定が WebKit のバージョンで変わる | ポップアップにならない、または意図しない要求がポップアップになる | `newWindow` ログで種別を確認し、純粋関数の単体テストで固定する。Muse の実コネクタで確認する |
| `window.open` がユーザー操作なしで呼ばれると WebKit がブロックする | 将来のコネクタで失敗する | `javaScriptCanOpenWindowsAutomatically` は true にしない（セキュリティ優先）。Muse のクリック操作を起点とする。必要なら別途判断する |
| macOS のメインウィンドウを閉じてもアプリが終了せず、ポップアップだけ残る | 孤児ウィンドウ | メインウィンドウの `willCloseNotification` で `closeAll` を呼ぶ |

## 10. 代替案

- **macOS をシートにする**：実装は簡単だが、親画面をブロックし、複数・ネストのポップアップやウィンドウ操作に向かない。OAuth は独立ウィンドウの方が自然なので採用しない。
- **iOS を fullScreen にする**：画面は広いが、スワイプで閉じる標準操作がなく、閉じる導線を独自に作る必要がある。ページシートを採用する。
- **ブラウザタブで OAuth を行う**：`window.open` のハンドルを渡せず、データストアも異なるため、今回のエラーは直らない。
- **OS 既定ブラウザで開く**：ハンドルを渡せず、アプリへの戻り導線もない。
- **`ASWebAuthenticationSession`**：アプリ側から開始する別セッションで、Muse が保持する `WindowProxy` を置き換えられない。コールバック用スキームの登録も必要で、今回のフローに合わない。
- **JS シムで `window.open` を差し替える**：`WindowProxy` を偽造できない。親ウィンドウを返すとアカウントタブ自体がリンク先へ遷移し、OAuth 後にアプリ画面が失われる。
- **許可ホストを列挙する**：コネクタの種類が不明で、OAuth のリダイレクト先も多様なため、未知のコネクタが失敗する。任意 https + ホスト表示を採用する。

## 11. ユーザー判断が必要な点

1. **ポップアップ内のホスト制限**
   - 選択肢：任意の https を許可（推奨）／既知の OAuth プロバイダとコネクタ先だけを許可。
   - 推奨理由：コネクタの種類が不明で、`agent.meta.ai` など現在の許可サフィックス外のホストも使われ得る。任意 https にし、ホストを画面に表示してリスクを下げる。
2. **macOS の表示方法**
   - 選択肢：別ウィンドウ（推奨）／シート。
   - 推奨理由：OAuth を親と独立して操作でき、複数・ネストのポップアップも扱いやすい。
3. **iOS の表示方法**
   - 選択肢：ページシート（推奨）／フルスクリーン。
   - 推奨理由：標準のスワイプで閉じられ、iPad でもシートとして収まる。OAuth の途中で誤って閉じるリスクは、閉じた後に再試行できることで許容する。
4. **ポップアップのネスト上限**
   - 選択肢：3 段（推奨）／1 段／無制限。
   - 推奨理由：OAuth のポップアップが別ウィンドウを開くことはあるが、無制限は孤児ウィンドウとリソース消費のリスクが大きい。3 段で実用上十分と判断する。
5. **スクリプトの `window.open` で https を直接開く場合もポップアップにするか**
   - 選択肢：対象にする（推奨）／`about:blank` のみにする。
   - 推奨理由：コネクタの種類が不明で、将来または未知のコネクタが `window.open(link_url)` を直接使うと、`about:blank` のみの対応では同じエラーになる。`navigationType == .other` のスクリプト由来だけを対象にし、`target=_blank` リンクの既存挙動は維持することで回帰を抑える。

## 12. 報告時に確認する項目

- プランの完了条件のうち満たしたもの／未確認のもの
- macOS の build / test の結果とテスト件数
- iOS のビルド結果
- AC-40〜AC-45 のうち、コード・単体テストで確認できたものと、Muse の実コネクタ・実機操作が必要なためユーザー確認待ちのもの
- ポップアップのデータストア共有、`window.close()` / ユーザー close 後の `closed` 成立、孤児ウィンドウの有無
- ブラウザタブの `window.open` と既存機能の回帰確認
- コミットハッシュ
