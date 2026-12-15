# M10 実装プラン：戻る操作でブラウザタブのタイトルが更新されない問題

- 対象 SPEC：`docs/SPEC.md` v0.34（M10-3 で更新）
- 前提：M9 完了（`main` = `88e1f77`）。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen
- 作成日：2026-12-16
- 状態：**完了（M10-1〜M10-3）**（2026-12-16。M10-3 はユーザー確認を受けて実施）
- 作業ブランチ：`m10`（`main` = `88e1f77` から作成）
- 関連資料：`docs/MEASURE-M10.md`、`docs/PLAN-M9.md`、`docs/MEASURE-M9.md`

> このマイルストーンは M10-1（診断と原因の確定）、M10-2（修正実装とテスト）、M10-3（SPEC・回帰・手動確認）の 3 段階で構成する。各段階の終了時にビルド・テスト・コミットを行い、次の段階へは進まない。本草案はコード変更・コミットを含まない。

## 1. 背景と原因

### 1.1 現象

macOS 版 Polyphony の通常のブラウザタブ（Muse アカウントタブではない）で、スレッドページから別ページへ移動したあと「戻る」を押すと、ページは戻るが、タブバーのタイトルが前のページのタイトルのまま残る（ユーザー報告、2026-12-16）。再読み込みや別ページへの移動で直るかは未確認。iOS での再現も未確認。

### 1.2 コードで確認したタイトル更新経路

`Polyphony/WebViewModel.swift` を読んで確認した事実：

- `@Published private(set) var pageTitle: String?` を更新する入口は `updatePageTitle(_:)` のみ。
- `updatePageTitle(_:)` の呼び出し元は次の 2 つ。
  1. `userContentController(_:didReceive:)`（`titleObserverScript` が `polyphonyTitle` に post した値）。
  2. `updatePageTitleFromNavigation()`。`didCommit` と `didFinish` から呼ばれ、`webView.title` が nil / 空白なら何もしない。
- `updatePageTitle(_:)` は正規化後の値が現在の `pageTitle` と同じなら `onTitleChange` を呼ばない。
- `WebViewModel` に `WKWebView.title` の KVO 監視は無い（`PopupWebSession` には `observe(\.title)` がある）。
- `titleObserverScript` は `atDocumentEnd`・メインフレームのみ注入。先頭で `window.__polyphonyTitleObserverInstalled` が真なら即 return する。インストール時は `document.title` を 1 回 post し、`document.head || document.documentElement` に `MutationObserver` を付ける。`pageshow` / `popstate` の購読は無い。
- `onTitleChange` の接続は `ContentView` → `BrowserSessionStore.setTitleChangeHandler` → 各 `BrowserSession.model` の `setTitleChangeHandler` → `BrowserTabStore.updateTitle`。既存の `BrowserSessionStoreTests.testTitleChangeHandlerReceivesInitialAndChangedTitle` は成功している。接続漏れではない。

### 1.3 既存ログ（navigation カテゴリ）から言えること

`docs/MEASURE-M9.md` §2.5 の 2026-12-15 の戻る操作ログ：

```text
decide scheme=https host=25ch.jp frame=main type=2
start host=25ch.jp
ignored url cancellation callback=committed host=25ch.jp
```

M9 の原因調査時の WebKit ログ（同 §2.2）では、戻る操作で `didStartProvisionalLoadForFrame` → `didCommitLoadForFrame` → `Finished frame load with error (-999)` → `can't continue loading frame because it will be loaded from cache` → `didFailLoadForFrame (-999)` の順だった。

読み取れること：

- 戻る操作で WebKit が「キャッシュから読み込む」経路を通ることは実測済み。
- -999 の抑止（M9）は `fail()` の中でログを出して戻るだけで、`updatePageTitle` を呼ばない。`didCommit` / `didFinish` や WebKit の通知順序を変えていない。したがって **M9 の -999 抑止がタイトル不更新の原因ではない**（M9 以前から画面がエラー表示に覆われて見えなかった可能性はある）。
- navigation ログにはタイトル値、`didFinish` の有無、`polyphonyTitle` の受信、`webView.title` の変化が記録されていない。**既存ログだけでは原因を確定できない。**

### 1.4 原因（実測で確定、2026-12-16 06:50:04）

診断ビルドで 25ch.jp の戻る操作（`decide ... type=2`）を記録した結果、次の順序だった（抜粋）。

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

参考：通常遷移では `didCommit` → `kvoTitle`（len=78）→ `titleMessage`（len=78）→ `pageTitleSet` → `pageshow`（`persisted=false`）→ `didFinish` の順で、`titleMessage` 経由で `pageTitle` が更新されていた。戻る操作の後には `didFinish` / `titleMessage` / `pageTitleSet` は記録されなかった。

読み取れること（確定）：

1. **ページキャッシュ（BFCache）復元で、タイトル監視スクリプトの再実行・`titleMessage` が来ない**：`pageshow` は `persisted=true` で発火したが、`titleMessage` は来ていない。仮説 1 を支持し、トリガーとして確定。
2. **復元後に `WKWebView.title` の KVO が正しいタイトルで発火しているが、捨てられている**：`kvoTitle` が `titleLen=0` → `titleLen=22` と変化し、22 が戻り先のタイトルにあたる。本番コードは KVO を監視していないため、この値が `pageTitle` に反映されない。仮説 2 を支持し、欠落経路として確定。
3. **`didFinish` が来ない**：-999 のキャンセル経路のため `didFinish` のフォールバックも動かない。`didCommit` 時点の `webView.title` は len=0（空）で、`updatePageTitleFromNavigation` は空を無視するため更新しない。
4. **`pageshow` 時点で `webView.title` は空（len=0）**：`pageshow` で `document.title || ""` を無条件に再通知すると、一瞬「ブラウザ N」にクリアしてから KVO の len=22 で戻る可能性がある。

確定した原因：**戻る操作で BFCache から復元されると監視スクリプトが再通知せず、`didFinish` も来ない。一方 WebKit は復元後に `webView.title` を正しい値へ更新して KVO を発火するが、`WebViewModel` が KVO を監視していないため、そのタイトルが `pageTitle` とタブに反映されない。**

棄却：

- **`onTitleChange` がブラウザタブに繋がっていない**：`ContentView` と `BrowserSessionStore` の接続、および既存テストで確認済み。棄却。
- **-999 抑止で `didCommit` / `didFinish` が想定順序で来なくなった**：`fail()` はタイトルもナビゲーション順序も変えていない。実測でも原因は KVO 未監視と BFCache 復元時の通知欠落。棄却。
- **25ch.jp 固有の分岐がアプリ側にある**：ホスト名による分岐は無い。原因は BFCache 復元と `WKWebView.title` の更新タイミングに依存する一般的な機構で、特定サイト固有ではないと考える。ただし再現確認は 25ch.jp のみ。

### 1.5 未確定点

- 復元先が元々タイトル空のページだった場合、KVO が空のまま発火し `titleMessage` も来ないため、前のタイトルが残る可能性がある（実測は非空タイトルのページへの復元のみ。空タイトルページでの復元は未確認）。
- 25ch.jp 以外の一般サイト、iOS 実機で同じ現象が起きるか（原因はサイト非依存の機構と考えるが実測は 25ch.jp の macOS のみ）。
- 戻る操作後に WebKit が将来 `didFinish` や `titleMessage` を別の順序で通知するようになった場合の重複・順序（同値ガードで吸収できる見込みだが実測なし）。

## 2. ゴール

M10-3 の終了時点で、次が言える状態にする。

- ブラウザタブで「ページ A → ページ B → 戻る」を行ったとき、タブバーのタイトルがページ A のタイトルになる。
- 25ch.jp でスレッド → 別ページ → 戻るを複数回行ってもタイトルが追随する（実操作はユーザー確認待ち）。
- 通常の読み込み、SPA の `document.title` 変更、新しいページへの移動、進む操作、タイトルが空のページの既存挙動を壊さない。
- 既存テスト 189 件を書き換えずに成功し、新規テストが成功する。
- 原因と修正内容を SPEC v0.34 に反映し、`docs/MEASURE-M10.md` に実測を残す。

## 3. スコープ

### 3.1 やること

- M10-1：一時的な診断ログ（または同等の観測手段）で、戻る操作時のタイトル遷移を記録し原因を確定する。
- M10-2：確定した原因に応じて、`WebViewModel` のタイトル更新を修正し、単体・モデル経由のテストを追加する。必要なら `titleObserverScript` をテスト可能な形に切り出す。
- M10-3：SPEC 更新、回帰確認、iOS ビルド、手動確認の依頼、`docs/MEASURE-M10.md` 作成。

### 3.2 やらないこと

- BFCache の無効化、キャッシュのクリア、`WKWebView` 設定の変更。
- 25ch.jp などホスト名による特別扱い。
- タブバーの見た目・省略表示・保存形式の変更。
- ポップアップ（`PopupWebSession`）のタイトル監視の変更（既に KVO 監視あり）。
- 恒久的なタイトル診断ログ（M10-1 の一時ログは確認後に削除する）。
- タイトル変更を伴わない既存の URL 保存・履歴挙動の変更。

## 4. 再現手順と原因の記録（M10-1）

M10-1 ではコードの恒久修正はせず、診断ログの追加（一時）と原因の記録だけを行う。診断ログの追加は M10-1 のコミットに含め、M10-2 で削除する。

### 4.1 再現手順（macOS）

1. Polyphony を起動し、ブラウザタブを選ぶ。
2. 25ch.jp など複数ページを持つサイトを開く（例：トップページ）。
3. 別ページ（例：スレッド）へ移動し、読み込み完了とタイトル表示を待つ。
4. 戻る（ツールバー、⌘[、または戻るジェスチャ）を 1 回行う。
5. ページが戻ったことと、タブバーのタイトルが前のページのまま残ることを確認する。
6. 必要に応じて進む・戻るを繰り返し、再読み込みで直るかも確認する。

### 4.2 診断ログの追加案（実装は承認後）

`navigation` カテゴリに一時的に次のイベントを追加する（raw のタイトル本文は恒久ログに残さない方針。診断では長さと一致有無、必要なら `.private` の値を使う）。

- `didStartProvisional`：既存の `start` に加え `isLoading`、現在の `pageTitle` の有無・長さ。
- `didCommit`：`event=commit`、`webView.title` の有無・長さ・現在の `pageTitle` と一致するか、`webView.url` の host。
- `didFinish`：`event=finish`、同上。呼ばれない場合は「記録が無い」こと自体を確認する。
- `polyphonyTitle` 受信：`event=titleMessage`、受信値の有無・長さ・`updatePageTitle` で変化したか。
- 一時的な `webView.observe(\.title, options: [.new])`：`event=kvoTitle`、有無・長さ・`pageTitle` と一致するか（診断のみ。モデル更新に使うかは M10-2 で判断）。
- `titleObserverScript` に一時的な `pageshow` / `popstate` リスナーを入れ、発火時に `event=pageshow` / `event=popstate` 相当を post するか、または既存の post 経路に診断フラグを付けて記録する（復元か通常表示かの切り分け用。`event.persisted` も記録候補）。

ログ取得：

```sh
log show --style compact --last 10m --info --debug \
  --predicate 'subsystem == "net.wizard-limit.polyphony" AND category == "navigation"'
```

### 4.3 M10-1 の記録結果（2026-12-16 完了）

2026-12-16 06:50:04 のユーザー再現ログ（`navigation` カテゴリ、debug、`titleDiag` 接頭辞）で次を確認した。

- 戻る操作（`type=2`）は `pageshow` の `persisted=true`（BFCache 復元）で、`titleMessage` は来ない。
- `didCommit` 時点の `webView.title` は len=0（空）。その後 `kvoTitle` が len=0 → len=22 と変化し、戻り先の正しいタイトルを保持している。本番コードは KVO を監視していないため、この値は捨てられていた。
- `didFinish` / `titleMessage` / `pageTitleSet` は記録されず、`didCommit` の空タイトルは無視されるため `pageTitle` は前ページの len=78 のまま残った。
- 通常遷移では `kvoTitle` → `titleMessage` → `pageTitleSet` → `pageshow(persisted=false)` → `didFinish` の順で、`titleMessage` 経由で更新されていた。
- 詳細と確定原因は §1.4 に記録した。

M10-1 の成果物は `docs/PLAN-M10.md` と一時診断ログ。診断ログは M10-2 で削除する。原因の確定を `M10-1: 戻る操作のタイトル不更新の原因特定` でコミットする。

## 5. 設計（修正方針の候補）

### 5.1 案 A：`webView.observe(\.title)` の KVO 監視を追加

`WebViewModel` の init で `PopupWebSession` と同様に `webView.observe(\.title, options: [.new])` を保持し、発火時に `webView.title` を `updatePageTitle` へ渡す（`@MainActor` へホップ）。保持した `NSKeyValueObservation` は破棄時に invalidate する。

長所：

- `didFinish` 後に遅れて確定したタイトルや、キャッシュ復元で WebKit が title を更新した時点を拾える。
- 既存の `PopupWebSession` と同じ仕組みで、モデル内で完結する。
- `titleObserverScript` はそのままでよく、タイトル変更テストも既存経路に追加できる。

短所・副作用：

- ナビゲーション中に `title` が nil / 空へ一時的に変わる場合、`updatePageTitle` にそのまま渡すとタブが一時的に「ブラウザ N」へちらつく可能性がある。空を無視するかクリアとして扱うかは要検討（§1.5 の空タイトル問題）。
- KVO と `polyphonyTitle` / `didFinish` の二重通知が起きるが、`updatePageTitle` の同値ガードで `onTitleChange` は抑制される。
- タイトルを頻繁に変える SPA では、`MutationObserver` と KVO の両方が発火し得る。同値ガードで表示更新は 1 回に抑えられるが、ログ量と JS メッセージ量は増えない（DOM 変更ごとの post は従来どおり）。
- 監視の後始末（invalidate）を忘れると KVO クラッシュ・リークの原因になる。`WebViewModel` の破棄経路を確認する必要がある。
- 既存テストへの影響は小さい見込み（`pageTitle` が同値なら通知しない）。

### 5.2 案 B：`titleObserverScript` に `pageshow` / `popstate` の再通知を追加

スクリプトの初回インストール時に `window.addEventListener('pageshow', notify)` と `window.addEventListener('popstate', notify)` を追加し、ページキャッシュ復元や SPA の履歴移動直後に `document.title` を post する。`__polyphonyTitleObserverInstalled` の早期 return より前にリスナーを登録しないと、復元時に登録済みの旧ページでは効かない点に注意（初回インストール時に登録されるため、復元時は登録済みのリスナーが動く）。

長所：

- キャッシュ復元直後に、DOM の `document.title` を直接通知できる。`webView.title` の更新タイミングに依存しない。
- スクリプトの責務として自然で、埋め込み先サイトの JS には影響しない（読み取り専用のリスナー追加）。
- `pageshow` は通常表示でも発火するが、同値ガードで重複通知は無視される。

短所・副作用：

- `titleObserverScript` は現状 `private static let` で、文字列のテストは既存の `MuseTextInputScript` のように別ファイルへ切り出す必要がある（または WKWebView 経由の結合テストになる）。
- ページが `pageshow` を止める/上書きするサイトでは効かない可能性がある（一般的には `addEventListener` で共存できる）。
- `popstate` 発火時点でサイトがタイトルをまだ更新していない場合は、その直後の `MutationObserver` が拾う。逆にタイトル更新後に発火した場合は即通知できる。
- ページ側の既存リスナーとの競合は無い見込み。ページキャッシュ復元でスクリプトが再実行されない場合は、初回登録済みのリスナーに依存する。

### 5.3 案 C：`didFinish` でタイトルが変わらない場合の再取得タイミングを追加

`didFinish` 後に遅延して `webView.title` や `evaluateJavaScript("document.title")` を再取得する（例：短い遅延を置いて 1〜2 回）。

長所：

- 変更が小さく、既存の `didFinish` 経路に足せる。

短所：

- 遅延時間が固定値になり、読み込み速度・サイトのタイトル更新タイミングに依存する。遅すぎる／早すぎる問題が残る。
- BFCache 復元で `didFinish` が呼ばれない場合や、`webView.title` が遅れて変わる場合は取りこぼす可能性がある。
- `evaluateJavaScript` をタイミングごとに追加すると、ページ側 JS との干渉や不要な実行が増える。
- 根本原因（通知経路の欠落）を塞ぐものではないため、単独採用は推奨しない。

### 5.4 比較と推奨

| 案 | キャッシュ復元直後 | 遅延タイトル | 実装コスト | 副作用のリスク | テストしやすさ |
| --- | --- | --- | --- | --- | --- |
| A KVO | WebKit が title を更新すれば拾える（要確認） | 強い | 中 | 空タイトルのちらつき、後始末 | モデル経由 |
| B pageshow/popstate | 直接効く | やや弱い（DOM 更新は MutationObserver） | 小〜中 | スクリプトの切り出し、イベント依存 | JS 注入テスト可 |
| C didFinish 遅延 | 弱い（didFinish 依存） | タイミング依存 | 小 | 固定待ち・競合 | タイミング依存で不安定 |

**推奨（M10-1 の結果で確定）：案 B を主軸に、案 A を併用する。** 理由：

1. 仮説 1（ページキャッシュ復元でスクリプトが再通知しない）には案 B が直接対応する。
2. 仮説 2（遅れて確定する `webView.title`）には案 A が対応し、`didFinish` 以降の変化を取りこぼさない。
3. どちらも同値ガードを通るため、二重通知による表示更新は起きない。
4. 案 C はタイミング依存で再発しやすいため、単独では採用しない。M10-1 で A も B も発火しない特殊な経路が判明した場合のみ、C を一時的なフォールバックとして検討する。

M10-1 の結果、仮説が片方だけと確定した場合は、対応する案だけを実装してよい（例：`pageshow` は来るが KVO が来ない／来るが title が古いまま、など）。その場合も決定内容をこの節に追記する。

M10-1 の実測（§1.4）を踏まえた M10-2 の確定方針は §5.7 に記録する。

### 5.5 タイトルが空のときの扱い（§5.7 で確定）

- 現行：スクリプトの `document.title || ''` は `updatePageTitle` で nil になり、タブは「ブラウザ N」へ戻る。`updatePageTitleFromNavigation` は空を無視する。
- 案 A で KVO の空 title をそのまま `updatePageTitle` に渡すと、ページ遷移中の一時的な nil でタブが「ブラウザ N」へちらつく可能性がある。
- 推奨：KVO 経由では空/nil を無視する（`updatePageTitleFromNavigation` と同じ扱い）。空タイトルへの変化はスクリプトの post に任せる。戻る先が空タイトルのページの場合の扱いは §5.7 に明記する。

### 5.6 テスト案

- **純粋関数**：タイトル正規化（trim・空なら nil）を `TitlePolicy` のような純粋関数へ切り出す場合、`"  x  "` → `"x"`、空/空白/nil → nil、同値判定を単体テストできる。既存の `BrowserTabStore` / `PopupWebSession` と重複するため、切り出す範囲は M10-2 で決める。
- **スクリプト（WKWebView 注入テスト、macOS）**：`titleObserverScript` を internal な `TitleObserverScript.source` 等へ切り出した場合、テスト用 `WKScriptMessageHandler` を付けた `WKWebView` に注入し、次を確認する。
  - 通常読み込みで `document.title` が post される。
  - `pageshow` を dispatch すると、タイトル変更なしでも現在の `document.title` が post される。
  - `popstate` を dispatch すると同様に post される。
  - `document.title` 変更を `MutationObserver` が拾う既存挙動が維持される。
- **モデル経由（macOS）**：
  - 既存の `BrowserSessionStoreTests.testTitleChangeHandlerReceivesInitialAndChangedTitle` がそのまま成功する。
  - 2 ページを順に読み込み（例：`loadHTMLString` でタイトル A → タイトル B）、`goBack()` 後に `pageTitle` と `titles` が A になることを待つ回帰テスト（WKWebView の履歴・キャッシュ挙動に依存するため、タイムアウト付きで不安定ならモデルの `updatePageTitle` 経路テストへ分ける）。
  - KVO 経路のテスト：`webView.title` の変化を直接注入できないため、`didFinish` 後に JS で `document.title` を変える経路（既存のスクリプト経路と重なる）ではなく、可能ならテスト用のフックを設けずに結合テストで確認する。フックが必要な場合は本番コードにテスト専用分岐を増やさない方法を検討する。
  - 既存の `WebViewModelNavigationFailureTests` 5 件と `BrowserSessionStoreTests` を含む 189 件が回帰しない。
- **iOS**：共有する `WebViewModel` の変更のため、`PolyphonyIOS` のビルド成功を確認する。iOS 実機の戻る操作はユーザー確認待ち。

### 5.7 M10-2 の決定（2026-12-16、M10-1 実測を反映）

1. **案 A（KVO 監視）を採用する（必須）**  
   `WebViewModel` の init で `webView.observe(\.title, options: [.new])` を保持し、発火時に `webView.title` を `updatePageTitleFromWebViewTitle(_:)` へ渡す。実測で復元後に KVO が正しいタイトル（len=22）で発火していることを確認済み。`NSKeyValueObservation` はプロパティで保持し、`deinit` で `invalidate()` する。テストから同じ入口を呼べるよう `updatePageTitleFromWebViewTitle(_:)` は internal にする。
2. **案 B（`pageshow` / `popstate` の再通知）は採用しない**  
   実測では `pageshow`（`persisted=true`）時点のタイトルが len=0（空）で、その直後に KVO が正しい len=22 を発火する。`pageshow` で `document.title || ""` を無条件に再通知すると、一瞬「ブラウザ N」にクリアしてから戻るちらつきが起きる。空を条件付きで除外すれば実測ケースでは何もせず、KVO で足りている。SPA の `document.title` 変更は既存の `MutationObserver` と KVO が拾う。将来 KVO が発火しない復元経路が見つかった場合に、非空のみ再通知する形を別途検討する。
3. **案 C（`didFinish` 後の遅延再取得）は採用しない**  
   実測で戻る操作（-999 のキャンセル経路）では `didFinish` 自体が来ないため。固定遅延のタイミング依存も避ける。
4. **空/nil タイトルの扱い**  
   KVO と `didCommit` / `didFinish` の共通入口 `updatePageTitleFromWebViewTitle(_:)` は nil / 空 / 空白のみを無視する（実測の 78 → 0 → 22 の遷移で 0 を捨て、22 を採用するため）。通常読み込みでページのタイトルが空になった場合は、従来どおりスクリプトの `titleMessage`（空文字）が `updatePageTitle(nil)` を呼び、タブは「ブラウザ N」になる。  
   一方、**復元先が元々タイトル空のページだった場合**は、BFCache 復元で `titleMessage` が来ず KVO も空で無視されるため、前のページのタイトルが残る（既知の未対応ケース）。このケースは M10-1 で実測しておらず、タイミング依存のクリアを入れずに M10-2 では変更しない。M10-3 の手動確認で必要なら別途対応を提案する。
5. **診断コードの削除**  
   `titleDiag` ログ、`polyphonyTitleDiag` ハンドラ、`titleDiagnostic*` プロパティ、一時 KVO 診断、`pageshow` / `popstate` 診断リスナーをすべて削除する。
6. **テスト**  
   実 WKWebView から `polyphonyTitle` ハンドラを外した状態で `document.title` を変更し、KVO のみで `pageTitle` と `onTitleChange` が更新されることを確認する。空/nil/空白の無視、復元を模した空タイトル → 非空タイトルの遷移、SPA 的な連続変更と `pageshow`、trim と同値の重複抑止を追加する。既存 189 件は書き換えない。

## 6. 実装単位

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M10-1 | 診断ログの追加と原因の確定 | §4 の診断ログを一時追加し、ユーザーに再現してもらい、戻る操作時のタイトル遷移を記録する。原因と仮説の確定/棄却を §1.4 / §4.3 に記録する。恒久修正は含めない。`M10-1: 戻る操作のタイトル不更新の原因特定` でコミットする（診断ログは M10-2 で削除） |
| M10-2 | 修正実装とテスト | M10-1 の結果に基づき、案 A（`webView.observe(\.title)` の KVO 監視）を実装する。診断ログをすべて削除する。新規テストを追加し、macOS の build / test が成功する。`M10-2: 戻る操作でブラウザタブのタイトルを更新する` でコミットする |
| M10-3 | SPEC・回帰・手動確認 | SPEC を v0.34（該当節・F-23 関連・受け入れ条件を追加）に更新し、`docs/MEASURE-M10.md` を作成する。macOS の build / test、iOS のビルド、手動確認の依頼を行う。`M10-3: 戻る操作のタイトル更新の仕様と回帰確認` でコミットする |

各段階の確認方法：

- M10-1：一時診断ログを入れたビルドでユーザーに再現してもらい、ログと画面のタイトルを記録する。コード修正はしない。
- M10-2：macOS の build / test。実アプリでの再現確認はユーザーに依頼する。
- M10-3：macOS の build / test、iOS のビルド、手動確認（戻る・進む・戻る2回・空タイトル・SPA・再読み込み）。

## 7. 受け入れ条件（SPEC v0.34 に反映済み）

- **AC-55** macOS のブラウザタブで、25ch.jp のページ A → ページ B → 戻るを行ったとき、タブバーのタイトルがページ A の title になる。ユーザー確認済み（2026-12-16、約 10 回）。戻る → 進む → 戻るの追随と、25ch.jp 以外の一般サイトでの戻るも確認済み。
- **AC-56** 進む、再読み込み、通常のリンク遷移、SPA の `document.title` 変更、タイトルが空のページ（「ブラウザ N」表示）の既存挙動が維持される。再読み込み・通常のリンク遷移はユーザー確認済み（2026-12-16）。空・nil・空白の無視、SPA 的な連続変更は単体テストで確認し、既存 189 件と新規 4 件の計 193 件が成功。復元先が元々タイトル空のページは未確認（既知の未対応）。
- **AC-57** iOS のビルドが成功し、共有する `WebViewModel` の変更で既存のポップアップ・ダウンロード・タブ復元の挙動が変わらない。iOS 実機確認はユーザー確認待ち。

## 8. 検証

### 8.1 手動確認（結果は §8.4）

1. 25ch.jp のトップ → スレッド → 戻るを 10 回行い、毎回タブバーのタイトルが戻り先のものになること。
2. スレッド → 別ページ → 戻る → 進む → 戻るで、タイトルが各ページに追随すること。
3. タイトルを変える SPA（またはローカルで `document.title` を定期変更するページ）で、タイトルが追随すること。
4. タイトルが空のページへ戻ったとき、「ブラウザ N」になるか前のタイトルが残るか、期待どおりか確認する。
5. 再読み込み、ページ内リンク（`#...`）、戻るジェスチャ、⌘[ の各操作でタイトルが正しいこと。
6. 25ch.jp 以外の一般サイト（別ホストの 2 ページ）でも同様に確認する。
7. iOS で可能なら同じ戻る操作を確認する。

### 8.2 自動確認

- macOS：
  - `xcodegen generate`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
- iOS：
  - `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- テスト：§5.6 の純粋関数・スクリプト・モデル経由の新規テストと、既存 189 件の回帰。

### 8.3 ログでの確認

- M10-1：戻る操作で、§4.2 のイベントがどの順で出るか、`didFinish` の有無、`titleMessage` / `kvoTitle` / `pageshow` の発火有無、各時点のタイトル有無・長さ・変化有無を記録する。
- M10-2 後：同じ操作で `pageTitle` が戻り先のタイトルへ変わり、`onTitleChange` がタブへ届くこと（必要なら一時ログ）。恒久ログにタイトル本文を残さない。

### 8.4 M10-3 の結果（2026-12-16）

- ユーザー確認（2026-12-16）：25ch.jp の戻るでタイトルが戻り先になること（約 10 回）、戻る → 進む → 戻るの追随、25ch.jp 以外の一般サイトでの戻る、再読み込み・通常のリンク遷移での更新を確認。すべて問題なし。
- 未確認：復元先が元々タイトル空のページ、SPA の `document.title` 変更の手動確認、iOS 実機。
- 自動確認：macOS build 成功、macOS test 193 件 / 0 失敗（既存 189 ＋ 新規 4）、iOS build 成功。
- SPEC を v0.34 に更新し、F-30 と AC-55〜57 を追加した。詳細は `docs/MEASURE-M10.md`。

## 9. リスクと対応

| リスク | 影響 | 対応 |
| --- | --- | --- |
| 原因が仮説と異なり、A/B とも効かない | 症状が直らない | M10-1 の診断で確定してから M10-2 の実装範囲を決める。必要なら C や別経路を追加検討 |
| KVO の空タイトルでタブがちらつく | 目障り | KVO 経由の空/nil を無視する実装を基本にし、空タイトル復元の確認結果で判断する |
| KVO の後始末漏れ | クラッシュ・リーク | `NSKeyValueObservation` をプロパティで保持し、破棄時に invalidate する。テストでセッション破棄経路を確認する |
| `pageshow` / `popstate` の二重通知 | 表示更新の重複 | `updatePageTitle` の同値ガードで `onTitleChange` を抑制する。テストで通知回数を確認する |
| SPA でタイトルを頻繁に変える | 通知・ログ量増加 | 既存の `MutationObserver` と同じく同値ガードで抑える。KVO 追加で JS 側の post は増えない |
| テストが WKWebView の履歴・キャッシュ挙動に依存して不安定 | CI の誤検知 | スクリプト単体テストとモデル経路のテストを分ける。結合テストはタイムアウトと待機条件を明示する |
| iOS 実機で再現しない/別挙動 | 確認不足 | 共有 `WebViewModel` の変更としてビルド確認し、実機確認はユーザーに依頼する |

### 9.1 戻し方

- M10-2 のコミットを revert すれば、タイトル更新の追加経路を外せる。M10-1 の診断ログは M10-2 で削除するため、恒久ログは残らない。
- SPEC の記述は M10-3 のコミットに含まれるため、合わせて revert する。
- リリース版にユーザー向けの無効化フラグは設けない。

## 10. 代替案

- **案 C（`didFinish` 後の遅延再取得）**：単独ではタイミング依存で再発しやすい。M10-1 で A/B が効かない特殊経路が判明した場合の限定フォールバックとしてのみ検討する。
- **ホスト名（25ch.jp）で分岐**：サイト固有の回避になり、他のサイトで再発する。採用しない。
- **BFCache・キャッシュの無効化**：戻る・進むの体感が悪化し、原因（タイトル通知経路）と対応箇所がずれる。採用しない。
- **`WKWebView` の KVO 監視をやめて `evaluateJavaScript("document.title")` を `didFinish` でのみ読む**：`didFinish` が呼ばれない/タイトルが遅れて確定する経路を取りこぼす。採用しない。

## 11. 決定事項（2026-12-16 承認済み）

1. **原因の確定**：M10-1 の診断ログで、BFCache 復元（`pageshow persisted=true`）で `titleMessage` が来ず、`didFinish` も来ないこと、復元後に KVO が正しいタイトルで発火していることを確定した（§1.4 / §4.3）。恒久修正は M10-2 まで行わない。
2. **実装する案**：実測を踏まえ、案 A（`webView.observe(\.title)` の KVO 監視）のみを採用する。案 B（`pageshow` / `popstate` の再通知）は `pageshow` 時点でタイトルが空になる実測とちらつきのため採用しない（§5.7）。
3. **KVO 経由の空/nil タイトル**：空/nil/空白は無視する（`updatePageTitleFromWebViewTitle(_:)` と同じ扱い）。復元先が元々空タイトルのページの場合は前のタイトルが残る既知の未対応ケースとして記録し、M10-2 ではタイミング依存のクリアを入れない（§5.5 / §5.7）。
4. **スクリプトのテスト用切り出し**：`titleObserverScript` の切り出しは行わない。KVO の入口 `updatePageTitleFromWebViewTitle(_:)` を internal にし、実 WKWebView で `polyphonyTitle` を外して KVO 経由を確認するテストを追加する（§5.7）。
5. **SPEC**：M10-3 で v0.34 に更新し、受け入れ条件は AC-55〜57 を追加する（内容は §7 の案を基本とする）。
6. **iOS の確認範囲**：`PolyphonyIOS` のビルド成功を自動確認とし、iOS 実機での戻る操作はユーザー確認待ちとする。

## 12. 報告時に確認する項目

- プランの完了条件のうち満たしたもの／未確認のもの
- M10-1 で記録したタイトル遷移（`didStart` / `didCommit` / `didFinish` / `titleMessage` / `kvoTitle` / `pageshow` の有無と順序）
- 原因の確定内容と、棄却した仮説
- macOS の build / test の結果とテスト件数（既存 189 件＋新規）
- iOS のビルド結果
- 手動確認の結果（ユーザー確認待ちの項目を明記）
- SPEC の更新内容と版
- `docs/MEASURE-M10.md` の内容
- コミットハッシュ
