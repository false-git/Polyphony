# M10 実測メモ：Polyphony

- 計測日：2026-12-16
- 対象：`m10` ブランチ（M10-1〜M10-3 完了時点）
- 環境：macOS 27.2.1（arm64）、Xcode 27.3（27C47）、Swift 6.4.4 / SwiftUI + WKWebView。iOS は `generic/platform=iOS` のビルドのみ。個人パス・ホスト名・共有名は書かない
- ビルド・テスト：
  - macOS: `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build` → `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
  - iOS: `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- 数値：実測値のみを書く。未確認の項目は「未確認」と明記し、実施済みとして扱わない。

## 1. 結果の要約

| 項目 | 結果 |
| --- | --- |
| macOS build | 成功 |
| macOS 単体テスト | 193 件 / 0 失敗（既存 189 ＋ 新規 4） |
| iOS build | 成功 |
| M10-2 で追加した単体テスト | 4 件（`WebViewModelTitleTests`） |
| 原因 | 戻る操作は BFCache 復元で `titleMessage` も `didFinish` も来ない。復元後に `WKWebView.title` の KVO が正しい title で発火していたが、アプリが KVO を監視しておらず値を使っていなかった |
| 25ch.jp の戻る操作 | タブバーのタイトルが戻り先になることをユーザー確認済み（2026-12-16、約 10 回） |
| 戻る → 進む → 戻る | タイトルが追随することをユーザー確認済み（2026-12-16） |
| 25ch.jp 以外の一般サイト | 戻る操作でタイトルが変わることをユーザー確認済み（2026-12-16） |
| 再読み込み・通常のリンク遷移 | タイトルが従来どおり更新されることをユーザー確認済み（2026-12-16） |
| 復元先が元々タイトル空のページ | 未確認（既知の未対応。前のページの表示名が残る） |
| iOS 実機での戻る操作 | 未確認（ビルド成功まで） |

## 2. 原因の実測

### 2.1 計測方法

M10-1 で `WebViewModel` に一時的な診断ログを追加した。`navigation` カテゴリ（`subsystem == "net.wizard-limit.polyphony"`）に debug レベルで、`titleDiag` 接頭辞のイベントを記録した。タイトル本文・URL のパスやクエリは記録せず、ホスト名・タイトルの有無・長さ・変化有無だけを残した。

診断ビルドを起動し、ユーザーが 25ch.jp で戻る操作を再現した。ログは次で取得した。

```sh
log show --style compact --last 10m --info --debug \
  --predicate 'subsystem == "net.wizard-limit.polyphony" AND category == "navigation"'
```

### 2.2 戻る操作のイベント順（2026-12-16 06:50:04）

`type=2` が戻る操作。抜粋（PID・フレーム ID は省略）。

```text
06:50:04.735 decide scheme=https host=25ch.jp frame=main type=2
06:50:04.743 start host=25ch.jp
06:50:04.743 titleDiag event=didStartProvisional host=25ch.jp titlePresent=true titleLen=78 titleChanged=false pageTitlePresent=true pageTitleLen=78 sameAsPageTitle=true
06:50:04.751 titleDiag event=didCommit host=25ch.jp titlePresent=true titleLen=0 titleChanged=true pageTitlePresent=true pageTitleLen=78 sameAsPageTitle=false
06:50:04.751 titleDiag event=kvoTitle host=25ch.jp titlePresent=true titleLen=0 titleChanged=false pageTitlePresent=true pageTitleLen=78 sameAsPageTitle=false
06:50:04.755 titleDiag event=pageshow host=25ch.jp persisted=true titlePresent=true titleLen=0 titleChanged=false pageTitlePresent=true pageTitleLen=78 sameAsPageTitle=false
06:50:04.756 titleDiag event=kvoTitle host=25ch.jp titlePresent=true titleLen=22 titleChanged=true pageTitlePresent=true pageTitleLen=78 sameAsPageTitle=false
06:50:04.757 ignored url cancellation callback=committed host=25ch.jp
```

- `titleLen=78` は戻る前のページのタイトル長、`titleLen=22` は戻り先のページのタイトル長。
- 戻る操作のあとに `titleMessage` / `pageTitleSet` / `didFinish` は記録されなかった（該当時間帯のログに無し）。
- `ignored url cancellation` は M9 で追加した -999 のキャンセル抑止。戻る操作はキャンセル経路を通るため `didFinish` が来ない。

### 2.3 通常遷移との比較

同じ診断ビルドで、通常のリンク遷移は次の順だった。

```text
didCommit → kvoTitle（titleLen=78）→ titleMessage（titleLen=78）→ pageTitleSet → pageshow（persisted=false）→ didFinish
```

- 通常遷移では `titleMessage` が来るため、監視スクリプト経由で `pageTitle` が更新される。
- 戻る操作では `titleMessage` が来ず、`didCommit` 時点の `webView.title` は空（len=0）のため、既存の `updatePageTitleFromNavigation`（空を無視する）では更新されない。
- 復元後の `kvoTitle`（len=22）が戻り先の正しいタイトルを保持している。

### 2.4 切り分け

| 仮説 | 結果 | 根拠 |
| --- | --- | --- |
| 1. ページキャッシュ復元時に監視スクリプトが再通知しない | 確定 | `pageshow` が `persisted=true` で発火し、`titleMessage` は来なかった。BFCache 復元で `atDocumentEnd` のスクリプトが再実行されない |
| 2. 遅れて確定した `WKWebView.title` を拾えない | 確定 | 復元後に KVO が `titleLen=0` → `titleLen=22` と発火していた。本番コードは KVO を監視していないため、この値を捨てていた |
| 3. `onTitleChange` がタブに繋がっていない | 棄却 | `ContentView` / `BrowserSessionStore` の接続と既存テストで確認済み |
| 4. -999 抑止がタイトル更新を壊した | 棄却 | `fail()` はタイトルもナビゲーション順序も変えていない。実測でも原因は KVO 未監視と BFCache 復元時の通知欠落 |

### 2.5 原因

戻る操作で WebKit がページキャッシュ（BFCache）から復元すると、タイトル監視スクリプトは再実行されず `titleMessage` も来ない。さらに -999 のキャンセル経路のため `didFinish` も来ない。一方 WebKit は復元後に `webView.title` を正しい値へ更新して KVO を発火するが、`WebViewModel` が KVO を監視していないため、そのタイトルが `pageTitle` とタブへ反映されなかった。

## 3. 実装

### 3.1 変更内容

- `Polyphony/WebViewModel.swift` で `webView.observe(\.title, options: [.new])` を追加し、`NSKeyValueObservation` をプロパティで保持した。
  - 発火時に `Task { @MainActor in ... }` でメインアクターへ戻し、`updatePageTitleFromWebViewTitle(webView.title)` を呼ぶ。
  - `deinit` で `titleObservation?.invalidate()` する。
- `didCommit` / `didFinish` のタイトル取得も同じ `updatePageTitleFromWebViewTitle(_:)` に統一した。
- `updatePageTitleFromWebViewTitle(_:)` は nil・空・空白のみのタイトルを無視する。実測の 78 → 0 → 22 の遷移で 0 を捨て、22 を採用するため。遷移中の一時的な空で既存の表示名を消さない。
- 空タイトルへの変化は、従来どおり監視スクリプトの `titleMessage`（空文字）で扱う。
- 診断用コードをすべて削除した。`titleDiag` ログ、`polyphonyTitleDiag` ハンドラ、`titleDiagnostic*` プロパティ、一時 KVO 診断、`pageshow` / `popstate` の診断リスナー。
- `pageshow` / `popstate` によるタイトルの再通知は採用しなかった。実測では `pageshow`（`persisted=true`）の時点で `document.title` が空（len=0）で、無条件に再通知すると一瞬「ブラウザ N」へ戻ってから復元後のタイトルへ変わるちらつきになる。空を除外すると実測ケースでは何もせず、KVO で足りている。SPA の `document.title` 変更は既存の `MutationObserver` と KVO が拾う。
- 既知の未対応：復元先のページが元々タイトル空の場合、KVO の空タイトルを無視するため、前のページの表示名が残る。実測は非空タイトルのページへの復元のみで、このケースは未確認。タイミング依存のクリアは入れていない。

### 3.2 既存テストの扱い

- 既存 189 件のアサーション・期待値は変更していない。
- テスト件数を固定しているテストも、今回の変更では更新が必要なかった。
- テストの弱体化は行っていない。

## 4. 単体テストで確認済みの項目

### 4.1 `WebViewModelTitleTests`（4 件）

| 項目 | 確認内容 |
| --- | --- |
| KVO 経由の更新 | 実 WKWebView から `polyphonyTitle` ハンドラを外した状態で `document.title` を変更し、KVO のみで `pageTitle` と `onTitleChange` が更新される |
| 空・nil・空白の無視 | nil / 空 / 空白のみを渡しても `pageTitle` と `onTitleChange` が変わらない。空タイトル → 非空タイトル（復元を模した遷移）で更新される |
| SPA 的な連続変更 | `document.title` の連続変更と `pageshow`（`persisted=true`）でタイトルが壊れず、各変更が通知される |
| trim と重複抑止 | 前後の空白を除去し、同値の再通知では `onTitleChange` を呼ばない |

### 4.2 既存テスト

- 既存 189 件はすべて成功した。
- 新規 4 件と合わせて 193 件、0 失敗。

## 5. 自動確認

### 5.1 macOS

```text
** BUILD SUCCEEDED **
	 Executed 193 tests, with 0 failures (0 unexpected) in 3.169 (3.212) seconds
** TEST SUCCEEDED **
```

### 5.2 iOS

```text
** BUILD SUCCEEDED **
```

- iOS の単体テストターゲットは設けていないため、テスト件数はない。
- iOS はビルド成功までを自動確認とした。

## 6. 手動確認の結果（macOS）

2026-12-16 のユーザー確認を反映する。確認済みと明記していない項目は未確認として扱い、実施済みにしない。

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| 25ch.jp の戻る操作で、タブバーのタイトルが戻り先になる | 確認済み（約 10 回） | ユーザー（2026-12-16） |
| 戻る → 進む → 戻るの繰り返しで、タイトルが追随する | 確認済み | ユーザー（2026-12-16） |
| 25ch.jp 以外の一般サイトでも、戻るでタイトルが変わる | 確認済み | ユーザー（2026-12-16） |
| 再読み込み・通常のリンク遷移で、タイトルが従来どおり更新される | 確認済み | ユーザー（2026-12-16） |
| 復元先が元々タイトル空のページへ戻る | 未確認（前の表示名が残る既知の未対応） | — |
| SPA が `document.title` を変更するページでの手動確認 | 未確認（単体テストのみ） | — |
| iOS 実機での戻る操作 | 未確認（ビルド成功まで） | — |

## 7. AC-55〜57 の状況

| AC | 状態 | 根拠・未確認の理由 |
| --- | --- | --- |
| AC-55（25ch.jp の戻るでタイトルが戻り先になる） | 確認済み | 25ch.jp の戻る操作（約 10 回）、戻る → 進む → 戻るの繰り返し、25ch.jp 以外の一般サイトでの戻るをユーザー確認済み（2026-12-16） |
| AC-56（既存のタイトル挙動の維持） | 一部確認済み | 再読み込み・通常のリンク遷移をユーザー確認済み（2026-12-16）。空・nil・空白の無視、空 → 非空の復元、SPA 的な連続変更、trim と重複抑止は単体テストで確認し、193 件が成功。復元先が元々タイトル空のページの挙動は未確認（既知の未対応） |
| AC-57（iOS・共有ロジックの回帰） | 一部確認済み | iOS build 成功、既存テスト 189 件を含む 193 件が成功。iOS 実機での戻る操作は未確認 |

## 8. 残課題

- 復元先が元々タイトル空のページの場合、KVO の空タイトルを無視するため前のページの表示名が残る。実測していないため、M10 では変更していない。必要なら、復元経路に限って空タイトルをクリアする扱いを別途提案する。
- iOS 実機での戻る操作は未確認。macOS と `WebViewModel` を共有しているため同じ KVO 経路になる見込みだが、実機では確認していない。
- 将来 WebKit がページキャッシュ復元時に `WKWebView.title` の KVO を発火しなくなった場合、タイトルが更新されない可能性がある。その場合は復元時の `pageshow` で非空タイトルだけを再通知する案を再検討する。原因の切り分けは、一時的に `pageshow` と `webView.title` の変化をログに残して行う。
- SPA が `document.title` を変更するページでの手動確認は行っていない。既存の `MutationObserver` と KVO で拾う設計だが、実操作では未確認。

## 9. 実行コマンド

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
```
