# M9 実測メモ：Polyphony

- 計測日：2026-12-15
- 対象：`m9` ブランチ（M9-1〜M9-3 完了時点）
- 環境：macOS 27.2.1（arm64）、Xcode 27.2、Swift 6.4.2 / SwiftUI + WKWebView。iOS は `generic/platform=iOS` のビルドのみ。個人パス・ホスト名・共有名は書かない
- ビルド・テスト：
  - macOS: `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build` → `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
  - iOS: `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- 数値：実測値のみを書く。未確認の項目は「未確認」と明記し、実施済みとして扱わない。

## 1. 結果の要約

| 項目 | 結果 |
| --- | --- |
| macOS build | 成功 |
| macOS 単体テスト | 189 件 / 0 失敗（既存 179 ＋ 新規 10） |
| iOS build | 成功 |
| M9-2 で追加した単体テスト | 10 件（`NavigationErrorPolicyTests` 5、`WebViewModelNavigationFailureTests` 5） |
| 25ch.jp のスレッドから戻る操作 | エラー画面が出ないことをユーザー確認済み（2026-12-15、複数回） |
| 戻る2回＋進む | 問題なし（ユーザー確認、2026-12-15） |
| 実際の失敗（invalid.invalid） | 従来どおりエラー画面が出ることをユーザー確認済み（2026-12-15） |
| 102 の回帰（アカウントタブの外部リンク → ブラウザタブ） | エラー画面が出ないことをユーザー確認済み（2026-12-15） |
| 原因 | 戻る操作で WebKit がキャッシュから読み込む際、開始済みの読み込みを -999 で中断し `didFail` を呼ぶ。アプリがそれを失敗として表示していた |
| 抑止範囲 | 全ホスト・メインフレーム／サブフレーム・`didFail` / `didFailProvisionalNavigation` |
| 読み込み中の戻る操作 | 未確認（タイミングが合わず実施できなかった） |
| 25ch.jp 以外のサイト | 未確認 |
| iOS 実機での戻る操作 | 未確認（ビルド成功まで） |
| 修正後の実ナビゲーションログ | 確認済み（2026-12-15）。`ignored url cancellation callback=committed host=25ch.jp` を確認し、-999 の fail は 0 件 |

## 2. 原因の実測

### 2.1 アプリログ

`subsystem == "net.wizard-limit.polyphony"`, `category == "navigation"` に、同じ形の失敗が 4 回記録されていた。

| 日時 | domain | code | failing host | current host |
| --- | --- | --- | --- | --- |
| 2026-12-13 21:30:24 | NSURLErrorDomain | -999 | 25ch.jp | 25ch.jp |
| 2026-12-14 08:46:31 | NSURLErrorDomain | -999 | 25ch.jp | 25ch.jp |
| 2026-12-14 12:32:22 | NSURLErrorDomain | -999 | 25ch.jp | 25ch.jp |
| 2026-12-14 12:35:45 | NSURLErrorDomain | -999 | 25ch.jp | 25ch.jp |

4 回とも、直前に `WebPageProxy::goBack:` が記録されていた。

### 2.2 WebKit の通知順序

`log show --style compact --info --debug --predicate 'process == "Polyphony"'` から、4 回とも同じ順序を確認した（2026-12-14 12:32:22 の例。PID・フレーム ID は省略）。

```text
WebPageProxy::goBack:
WebPageProxy::didStartProvisionalLoadForFrame: isMainFrame=1
FrameLoader::continueLoadAfterNavigationPolicy: Setting provisional document loader
FrameLoader::transitionToCommitted: Clearing provisional document loader
WebPageProxy::didCommitLoadForFrame: isMainFrame=1
FrameLoader::checkLoadCompleteForThisFrame: Finished frame load with error
    (isTimeout = 0, isCancellation = 1, errorCode = -999)
FrameLoader::continueLoadAfterNavigationPolicy: can't continue loading frame because it will be loaded from cache
WebPageProxy::didFailLoadForFrame: isMainFrame=1, code=-999
[navigation] fail domain=NSURLErrorDomain code=-999 host=25ch.jp current=25ch.jp
```

- 失敗はメインフレーム。
- WebKit 自身が `isCancellation = 1` と記録している。通信の失敗ではない。
- 通知は `didFailProvisionalLoadForFrame` ではなく `didFailLoadForFrame`。アプリ側では `didFail` が呼ばれる。
- キャンセルの理由は「キャッシュから読み込むため、開始済みの読み込みを続行しない」という WebKit 内部の経路。
- 失敗の直前に、別のナビゲーション開始は記録されていない。

### 2.3 25ch.jp 側の切り分け

`webfetch` と `curl` の応答（2026-12-14）で確認した。

- スレッドページに meta refresh はない。HTTP は 200 でリダイレクトなし（`cache-control: no-cache`）。
- インラインスクリプトは、URL の `#res-N` が現在の表示に無いときだけ `location.replace('/thread/...?view=all#res-N')` を実行する。
- Cloudflare の beacon（`spa:2`）は `navigate` の監視と `pushState` の patch のみで、自分から遷移しない。

このため、リダイレクト・meta refresh・計測 beacon が -999 を起こしているのではない。`#res-N` のスクリプトが関与しているかは未確定。

### 2.4 原因

`NSURLErrorDomain` の -999 は `NSURLErrorCancelled` で、クライアント（WebKit）がナビゲーションを意図的に中断したことを示す。戻る操作では、WebKit が履歴項目の読み込みを開始したあと、「キャッシュから読み込む」経路に切り替わり、開始済みの読み込みを -999 で中断する。この中断はメインフレームの `didFail` として通知される。

`WebViewModel.fail()` は `WebKitErrorDomain` 102 だけを無視し、-999 は失敗として扱っていた。そのため `errorMessage` に `error.localizedDescription` が入り、「操作を完了できませんでした。（NSURLErrorDomainエラー-999。）」が表示されていた。`didCommit` / `didFinish` では `errorMessage` をクリアしないため、エラー画面は次のナビゲーション開始まで残っていた。

### 2.5 修正後の実ナビゲーションログ（2026-12-15）

修正版ビルドで、25ch.jp のスレッドから戻る操作を行ったときのログを取得した。`type=2` は戻る操作。

```text
14:03:02.046 decide scheme=https host=25ch.jp frame=main type=2
14:03:02.046 start host=25ch.jp
14:03:02.055 ignored url cancellation callback=committed host=25ch.jp
```

- 修正前は、同じ並びの約 10ms 後に `fail ... code=-999` が出ていた。
- このログ全体（81 行）で、`code=-999` の fail は **0 件**。
- 実際の失敗（-1009 など）は fail として出ることを単体テストで確認済み（§4.2）。

ログの取得には次を使う。

```sh
log show --style compact --last 10m --info --debug \
  --predicate 'subsystem == "net.wizard-limit.polyphony" AND category == "navigation"'
```

## 3. 実装

### 3.1 変更内容

- `Polyphony/NavigationErrorPolicy.swift` を追加した。
  - `WebKitErrorDomain` 102 → `.policy`（自前ポリシーによるキャンセル）
  - `NSURLErrorDomain` -999（`NSURLErrorCancelled`）→ `.url`（WebKit による中断）
  - 上記以外は `nil`（失敗として表示）
  - ドメインとコードの両方で判定する。コードだけでは別ドメインの同じ数値を誤って抑止するため。
- `Polyphony/WebViewModel.swift` の `fail()` を共通経路にした。
  - `didFail` から `callback=committed`、`didFailProvisionalNavigation` から `callback=provisional` を渡す。
  - キャンセル時は `errorMessage` / `failedURL` / `currentURL` を更新しない。
  - キャンセル時は `isLoading = webView.isLoading` に同期する。102 の既存挙動も同じ形にした。
  - 抑止は debug ログ（`ignored <reason> callback=... host=...`）、実際の失敗は error ログ（`fail callback=... domain=... code=... host=... current=...`）。
- 適用範囲は全ホスト・全フレーム・両コールバック。ホスト名による分岐はしない。
- ポップアップ（`PopupWebSession`）は独自のデリゲートでログのみのため、変更していない。
- キャッシュ・BFCache の設定、`didCommit` / `didFinish` でのクリアは変更していない。

### 3.2 既存テストの扱い

- 既存テストのアサーション・期待値は変更していない。
- テスト件数を固定しているテストも、今回の変更では更新が必要なかった。
- テストの弱体化は行っていない。

## 4. 単体テストで確認済みの項目

### 4.1 `NavigationErrorPolicyTests`（5 件）

| 項目 | 確認内容 |
| --- | --- |
| WebKit のポリシーキャンセル | `WebKitErrorDomain` 102 → `.policy` |
| URL のキャンセル | `NSURLErrorDomain` -999 と `URLError(.cancelled)` → `.url` |
| 実際の失敗 | -1001 / -1003 / -1004 / -1009 → `nil`（抑止しない） |
| ドメインの一致 | 別ドメインの 102 / -999 → `nil` |
| 102 以外の WebKit エラー | `WebKitErrorDomain` 101 → `nil` |

### 4.2 `WebViewModelNavigationFailureTests`（5 件）

| 項目 | 確認内容 |
| --- | --- |
| `didFail` の -999 | `errorMessage` と `failedURL` が nil のまま。読み込み中でなければ `isLoading` が false |
| `didFailProvisionalNavigation` の -999 | `errorMessage` と `failedURL` が nil のまま |
| `didFail` の -1009 | 従来どおり `errorMessage` が設定される |
| `didFail` の 102 | `errorMessage` が nil のまま（既存挙動の回帰） |
| 抑止後の実エラー | -999 の抑止後に -1009 が来ると、-1009 は表示される |

### 4.3 既存テスト

- 既存 179 件はすべて成功した。
- 新規 10 件と合わせて 189 件、0 失敗。

## 5. 自動確認

### 5.1 macOS

```text
** BUILD SUCCEEDED **
	 Executed 189 tests, with 0 failures (0 unexpected) in 2.826 (2.863) seconds
** TEST SUCCEEDED **
```

### 5.2 iOS

```text
** BUILD SUCCEEDED **
```

- iOS の単体テストターゲットは設けていないため、テスト件数はない。
- iOS はビルド成功までを自動確認とした。

## 6. 手動確認の結果（macOS）

2026-12-15 のユーザー確認を反映する。確認済みと明記していない項目は未確認として扱い、実施済みにしない。

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| 25ch.jp のスレッドから戻る操作で、-999 のエラー画面が出ない | 確認済み（複数回） | ユーザー（2026-12-15） |
| 戻る2回＋進むで問題がない | 確認済み | ユーザー（2026-12-15） |
| 実際の失敗（`invalid.invalid`）で従来どおりエラー画面が出る | 確認済み | ユーザー（2026-12-15） |
| アカウントタブの外部リンクからブラウザタブが開き、エラー画面が出ない（102 の回帰） | 確認済み | ユーザー（2026-12-15） |
| 読み込み中に戻る操作をしてもエラー画面が出ない | 未確認（タイミングが合わず実施できなかった） | — |
| 25ch.jp 以外のサイトの戻る操作 | 未確認 | — |
| iOS 実機での戻る操作 | 未確認（ビルド成功まで） | — |
| 修正後の実ナビゲーションで `ignored url cancellation callback=committed ...` が記録される | 確認済み（2026-12-15、81 行のログで -999 の fail は 0 件） | ユーザー取得のログ（§2.5） |
| 修正前にエラー画面の背後でページを操作できたか | 未確認 | — |

## 7. AC-52〜54 の状況

| AC | 状態 | 根拠・未確認の理由 |
| --- | --- | --- |
| AC-52（25ch.jp の戻るでエラー画面が出ない） | 確認済み（複数回） | 25ch.jp のスレッドから戻る操作と、戻る2回＋進むをユーザー確認済み（2026-12-15）。読み込み中の戻るは未確認 |
| AC-53（キャンセルの抑止と実エラーの表示） | 一部確認済み | -999 の抑止、invalid.invalid のエラー表示、102 の回帰をユーザー確認済み（2026-12-15）。修正版ビルドの実ナビゲーションで `ignored url cancellation callback=committed host=25ch.jp` が記録され、81 行のログに -999 の fail が無いことも確認した（2026-12-15）。両コールバック・両フレームの扱いは単体テストとコードで確認し、189 件が成功。サブフレームでの実操作は未確認 |
| AC-54（iOS・共有ロジックの回帰） | 一部確認済み | iOS build 成功、既存テスト 179 件を含む 189 件が成功。iOS 実機、25ch.jp 以外のサイト、-999 が将来に実失敗として通知される変化は未確認 |

## 8. 残課題

- 読み込み中に戻る操作をした場合の表示は未確認。次の機会に、スレッドの読み込み中に戻る（連打を含む）を確認する。
- iOS 実機での戻る操作は未確認。macOS と `WebViewModel` を共有しているため同じ判定になる見込みだが、実機では確認していない。
- 25ch.jp 以外のサイトで同じ -999 が起きるかは未確認。抑止はホスト名に依存しない。
- 将来 WebKit が -999 を実際の失敗として通知するようになった場合、エラー画面が出ない可能性がある。失敗ログの `callback=` と `ignored ...` の debug ログで切り分けられるようにした。再発時は、まず `fail ... code=-999` が出ているか、`ignored url cancellation ...` だけかを見る。

## 9. 実行コマンド

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
```
