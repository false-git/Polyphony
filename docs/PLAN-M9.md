# M9 実装プラン：戻る操作の -999（キャンセル）をエラー表示しない

- 対象 SPEC：`docs/SPEC.md` v0.32（§4.7 / §5.4 を更新し、v0.33 にする）
- 前提：M8 完了（`main` = `6d5e5f8`）。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen
- 作成日：2026-12-14
- 状態：**M9 完了（M9-1〜M9-3）**。SPEC v0.33・`docs/MEASURE-M9.md` 作成済み
- 作業ブランチ：`m9`（`main` の `6d5e5f8` から作成）
- 関連資料：`docs/MEASURE-M9.md`（M9-3 で作成）

> このマイルストーンは M9-1（原因の確定と再現手順の記録）、M9-2（修正実装と単体テスト）、M9-3（SPEC・回帰・手動確認）の 3 段階で構成する。各段階の終了時にビルド・テスト・コミットを行い、次の段階へは進まない。

## 1. 背景と原因

### 1.1 現象

macOS 版 Polyphony のブラウザタブで https://25ch.jp/ を開き、掲示板のスレッドページから「戻る」を押すと、WebView の上にエラー画面が重なり、次の文言が出る。

> 操作を完了できませんでした。（NSURLErrorDomainエラー-999。）

これはシステムのアラートではなく、`LoadErrorView` が `WebViewModel.errorMessage` を表示したもの（`BrowserWebView` は WebView を残したまま `ZStack` で上に重ねる）。ページの読み込み自体は完了している可能性が高いが、エラー画面が上に残るため操作できない。重なった状態でページが見えるか、再読み込みで復帰するかは未確認。

Safari で同じ操作をした場合の有無は未確認。iOS での再現も未確認。

### 1.2 切り分け結果（実測）

アプリのログ（`subsystem == "net.wizard-limit.polyphony"`, `category == "navigation"`）に、同じ形の失敗が 4 回記録されている。

| 日時 | domain | code | failing host | current host |
| --- | --- | --- | --- | --- |
| 2026-12-13 21:30:24 | NSURLErrorDomain | -999 | 25ch.jp | 25ch.jp |
| 2026-12-14 08:46:31 | NSURLErrorDomain | -999 | 25ch.jp | 25ch.jp |
| 2026-12-14 12:32:22 | NSURLErrorDomain | -999 | 25ch.jp | 25ch.jp |
| 2026-12-14 12:35:45 | NSURLErrorDomain | -999 | 25ch.jp | 25ch.jp |

4 回とも、直前に `WebPageProxy::goBack:` が記録されている。WebKit 側のログを追うと、4 回とも同じ順序だった（2026-12-14 12:32:22 の例。PID・フレーム ID は省略）。4 件すべてで同じ経路であることを確認済み。

```
WebPageProxy::goBack:
FrameLoader::continueLoadAfterNavigationPolicy: Setting provisional document loader
FrameLoader::transitionToCommitted: Clearing provisional document loader
FrameLoader::checkLoadCompleteForThisFrame: Finished frame load with error
    (isTimeout = 0, isCancellation = 1, errorCode = -999)
FrameLoader::continueLoadAfterNavigationPolicy: can't continue loading frame because it will be loaded from cache
WebPageProxy::didFailLoadForFrame: isMainFrame=1, domain=<private>, code=-999
[navigation] fail domain=NSURLErrorDomain code=-999 host=25ch.jp current=25ch.jp
```

読み取れること：

- 失敗はメインフレーム（`isMainFrame=1`）。
- WebKit 自身が `isCancellation = 1` と記録している。ネットワーク・DNS・TLS・HTTP の失敗ではない。
- 通知は `didFailProvisionalLoadForFrame` ではなく **`didFailLoadForFrame`**。つまりアプリ側では `didFail`（`navigation` 引数あり）が呼ばれる。
- キャンセルの理由は「キャッシュから読み込むため、開始済みの読み込みを続行しない」という WebKit 内部の経路。
- 4 回とも、失敗の直前に別のナビゲーション開始は記録されていない。

25ch.jp 側の確認（`webfetch` と `curl` の応答、2026-12-14）：

- スレッドページに meta refresh はない。HTTP は 200 でリダイレクトなし（`cache-control: no-cache`）。
- インラインスクリプトは、URL の `#res-N` が現在の表示に無いときだけ `location.replace('/thread/...?view=all#res-N')` を実行する。
- Cloudflare の beacon（`spa:2`）は `navigate` の監視と `pushState` の patch のみで、自分から遷移しない。

このため、リダイレクト・meta refresh・計測 beacon が -999 を起こしているのではない。**戻る操作に対する WebKit のキャッシュ読み込み経路が原因**と判断する。`#res-N` のスクリプトが関与しているかは未確定（§1.4）。

### 1.3 原因（確定）

1. `NSURLErrorDomain` の **-999 は `NSURLErrorCancelled`**。クライアント（WebKit）がナビゲーションを意図的に中断したことを示す。通信の失敗ではない。
2. 戻る操作では、WebKit が履歴項目の読み込みを開始したあと、「キャッシュから読み込む」経路に切り替わり、開始済みの読み込みを -999 で中断する。この中断はメインフレームの `didFail` としてアプリに通知される（実測 4/4）。
3. `WebViewModel.fail()` は `WebKitErrorDomain` の 102（自前ポリシーによるキャンセル）だけを無視し、`NSURLErrorDomain` の -999 は失敗として扱う。そのため `errorMessage` に `error.localizedDescription` が入り、エラー画面が出る。
4. `errorMessage` をクリアするのは `load` / `loadHome` / `reload` / `didStartProvisionalNavigation` のみ。`didCommit` / `didFinish` ではクリアしない。エラー画面は次のナビゲーション開始まで残る。

SPEC §4.7 は「サブフレームの読み込み失敗でメイン画面をエラー表示にしない」「`WebKitErrorDomain` 102 はエラー画面を出さない」としているが、**メインフレームの -999** は現行仕様の対象外で、実装も失敗として扱っている。

### 1.4 未確定点

- エラー画面の背後でページが完全に表示・操作できるか（ユーザー確認）。
- 25ch.jp 以外でも同じ経路が起きるか。機構上はサイト非依存と考えるが、実測は 25ch.jp の戻る操作のみ。
- 25ch.jp の `#res-N` スクリプトがこの戻る操作に関与しているか。失敗直前の追加ナビゲーションはログに無いため関与していないと考えるが、確定ではない。
- iOS で再現するか。`WebViewModel` は macOS と iOS で共有しているため、修正は両方に効く見込み。
- `WebKit` が -999 を通知した時点で `WKWebView.isLoading` が true か。ログからは直接分からない（§5.6 で扱う）。

## 2. ゴール

M9-3 の終了時点で、次が言える状態にする。

- 25ch.jp のスレッドページから戻る操作を 10 回行っても、エラー画面が出ない。
- 実際の読み込み失敗（名前解決・接続・タイムアウト等）では、従来どおりエラー画面が出る。
- キャンセルの抑止は `didFail` / `didFailProvisionalNavigation` の両方、メインフレーム・サブフレームの両方に適用される。
- 自前ポリシーによるキャンセル（102）の扱いは変わらない。
- 既存テスト 179 件を書き換えず、すべて成功する。新規テストが成功する。
- SPEC を v0.33 に更新し、§4.7 / §5.4 と受け入れ条件を追加する。
- 実測結果を `docs/MEASURE-M9.md` に残す。

## 3. スコープ

### 3.1 やること

- -999 をキャンセルとして判定する純粋関数を追加する。
- `WebViewModel.fail()` で、102 と -999 を共通の経路で抑止する。
- 抑止時に読み込みインジケータの状態を壊さない。
- 失敗ログにコールバック種別（`didFail` / `didFailProvisionalNavigation`）を追加し、次回の切り分けを可能にする。
- 純粋関数の単体テストと、デリゲート経由の挙動テストを追加する。
- SPEC 更新、MEASURE 作成、回帰確認、手動確認の依頼。

### 3.2 やらないこと

- 戻る・進むのキャッシュ挙動そのものの変更（BFCache の無効化、キャッシュのクリア、`WKWebView` 設定の変更）。
- 25ch.jp だけを特別扱いする修正（ホスト名による分岐）。
- -999 以外の `NSURLError` コードの非表示化。
- ポップアップのエラー UI の追加（現状はログのみで、エラー画面を出さない）。
- エラー画面の文言・デザインの変更。
- エラー画面を自動で閉じるタイマーや、リトライの自動化。
- 診断用の恒久的な環境変数・`UserDefaults` フラグ。

## 4. 再現手順と原因の記録（M9-1）

M9-1 ではコードを変更せず、次の手順と実測をこのプランに記録する。原因は §1.2 の 4 回分のログで確定しているため、追加の再現は必須としない。2026-12-15 に M9-1 として記録を確定した。

### 4.1 再現手順（macOS）

1. Polyphony を起動し、ブラウザタブを選ぶ。
2. ロケーションバーに `https://25ch.jp/` を入力して開く。
3. トップページから掲示板のスレッドを 1 つ開き、読み込み完了まで待つ。
4. 戻る（ツールバー、⌘[、または戻るジェスチャ）を 1 回行う。
5. WebView の上に「操作を完了できませんでした。（NSURLErrorDomainエラー-999。）」が出ることを確認する。

### 4.2 ログの取得

再現の前後で、次のいずれかを使う。

```
log stream --style compact --info --debug \
  --predicate 'subsystem == "net.wizard-limit.polyphony" AND category == "navigation"'
```

```
log show --style compact --last 10m --info --debug \
  --predicate 'process == "Polyphony"'
```

§1.2 の原因確認には、後者から次の行を抽出した。

- `WebPageProxy::goBack:`
- `Finished frame load with error (isTimeout = 0, isCancellation = 1, errorCode = -999)`
- `can't continue loading frame because it will be loaded from cache`
- `WebPageProxy::didFailLoadForFrame: ... isMainFrame=1 ... code=-999`
- `[navigation] fail domain=NSURLErrorDomain code=-999 ...`

### 4.3 M9-1 の記録結果（2026-12-15）

- §1.2 に、実測した日時・コード・ホストと、WebKit 側の通知順序・コールバック種別・メインフレームであることを記録した。
- 修正対象は `WebViewModel.fail()`（`Polyphony/WebViewModel.swift`）。`WebKitErrorDomain` 102 のみを無視し、`NSURLErrorDomain` -999 は失敗として扱うことを確認した。
- `didFail` と `didFailProvisionalNavigation` の両方が同じ `fail()` を呼び、コールバック種別を区別していないことを確認した。
- `errorMessage` をクリアするのは `load` / `loadHome` / `reload` / `didStartProvisionalNavigation` のみで、`didCommit` / `didFinish` ではクリアしないことを確認した。
- コード変更を含めない。`M9-1: 戻る操作の-999キャンセルの原因特定` でコミットする。

## 5. 設計

### 5.1 案 A：キャンセル判定を純粋関数に切り出し、`fail()` で一括抑止

`Polyphony/NavigationErrorPolicy.swift` を追加する。

```swift
import Foundation

/// エラー画面を出さない「キャンセル」の種類。
enum NavigationCancellation: String, Equatable, Sendable {
    case policy = "policy cancellation"   // WebKitErrorDomain 102
    case url = "url cancellation"         // NSURLErrorDomain -999
}

/// ナビゲーションの失敗として表示しないエラーを判定する。
enum NavigationErrorPolicy {
    static func cancellation(for error: Error) -> NavigationCancellation? {
        let nsError = error as NSError
        if nsError.domain == "WebKitErrorDomain", nsError.code == 102 {
            return .policy
        }
        if nsError.domain == NSURLErrorDomain,
           nsError.code == NSURLErrorCancelled {
            return .url
        }
        return nil
    }
}
```

`WebViewModel.fail()` は先頭でこの判定を行い、キャンセルならログだけ残して戻る。

```swift
private func fail(_ error: Error, url: URL?, callback: FailureCallback) {
    if let cancellation = NavigationErrorPolicy.cancellation(for: error) {
        navigationLogger.debug(
            "ignored \(cancellation.rawValue, privacy: .public) callback=\(callback.rawValue, privacy: .public) host=\(url?.host ?? "-", privacy: .public)"
        )
        // 別のナビゲーションが進行中なら、その読み込み状態を保つ。
        isLoading = webView.isLoading
        refreshNavigationState()
        return
    }

    // 従来どおり、実際の失敗はエラー画面にする。
    ...
    navigationLogger.error(
        "fail callback=\(callback.rawValue, privacy: .public) domain=\(nsError.domain, privacy: .public) code=\(nsError.code) host=\(failingHost, privacy: .public) current=\(url?.host ?? "-", privacy: .public)"
    )
    ...
}
```

`FailureCallback` は `String` の enum（`committed` / `provisional`）とし、`didFail` と `didFailProvisionalNavigation` から渡す。ログの種類が増えるだけで、ユーザーに見える挙動は変えない。

長所：

- 102 と -999 の判定が 1 か所になり、両方のコールバックから同じ規則で扱える。
- 判定を純粋関数として単体テストできる。`WKWebView` の状態に依存しない。
- 実際の失敗（-1001、-1003、-1004、-1009 など）は従来どおり表示される。
- ログにコールバック種別が入り、次に同種の報告があったときに `didFail` か `didFailProvisionalNavigation` かを切り分けられる。

短所：

- ファイルが 1 つ増える。
- ログの書式が変わる（`callback=` が増える）。

### 5.2 案 B：`fail()` に -999 の条件を直接追加

- 案 A の純粋関数を作らず、`fail()` の 102 判定の直後に `if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled` を足す。
- 最小差分だが、判定が `fail()` の中に残り、単体テストはデリゲート経由になる。

長所：変更が小さい。

短所：102 と -999 の規則が並列に書かれ、片方だけ変更したときに揃えにくい。判定の単体テストが書きにくい。

### 5.3 案 C：`didFailProvisionalNavigation` だけで -999 を無視

- 委譲メソッドごとに判定を分け、provisional のときだけ -999 を抑止する。

長所：`didFail` の失敗表示を変えない。

短所：**今回の実測は `didFail`（`didFailLoadForFrame`）**であり、この案では症状が直らない。却下する。

### 5.4 案 D：`didCommit` / `didFinish` で `errorMessage` をクリアする

- キャンセルを抑止せず、読み込みが進んだらエラー表示を消す。

長所：キャンセルに限らず、古いエラー表示の残留を防げる。

短所：`didCommit` のあとに `didFail` が来る順序（今回の実測）では、`didFail` が後から `errorMessage` を設定し直すため、これだけでは直らない。また、実際の失敗の直後に別の読み込みが進んだ場合に、失敗の表示を消してよいかの判断が別途必要になる。今回は採用しない。

### 5.5 推奨

**案 A を推奨する。** 理由：

1. 原因が「-999 を失敗として扱っていること」に限定されており、キャンセル判定を 102 と共通化するだけで直る。
2. 判定が純粋関数になり、`-999` / `102` / 実際の失敗を同じ土台でテストできる。
3. `didFail` と `didFailProvisionalNavigation` の両方に同じ規則が適用され、今後どちらで通知されても表示が出ない。
4. 実際の失敗コードには手を付けないため、エラー表示を失う範囲が最小。

案 B は、ファイルを増やしたくない場合の代替とする。案 D は、エラー表示の残留が別途問題になったときに単独で検討する（今回は併用しない）。

### 5.6 副作用とフォールバック

- **実際の失敗を隠すリスク**：-999 は「クライアントが中断した」という意味で、サーバ・通信の失敗ではない。中断の結果としてページが表示されない場合は、ユーザーが再読み込みできる。実際の失敗は別のコード（-1001 タイムアウト、-1003 ホスト不明、-1004 接続不可、-1009 オフラインなど）で通知されるため、表示は残る。
- **インジケータ**：抑止時に `isLoading` を無条件で false にすると、戻る直後のキャッシュ読み込み中にスピナーが早く止まる。`isLoading = webView.isLoading` にして、WebKit の実際の読み込み状態に合わせる。102 の抑止でも同じ扱いにするが、メインフレームのポリシーキャンセルでは `webView.isLoading` は false のため、従来と同じ結果になる見込み。
- **`failedURL` / `currentURL`**：抑止時は更新しない。戻る先の URL は `didCommit` で更新済み。
- **エラー表示の残留**：抑止時は `errorMessage` を設定しない。直前のエラー表示は `didStartProvisionalNavigation` で消えている。案 D は追加しない。
- **ログ**：抑止は debug（`ignored ...`）、実際の失敗は error（`fail ...`）のまま。抑止理由とコールバック種別が残る。
- **フォールバック**：想定外の挙動が出た場合は M9-2 のコミットを revert すれば、従来の表示に戻る。

### 5.7 適用範囲

- `WebViewModel` は macOS のアカウントタブ・ブラウザタブと、iOS のアカウントタブ・ブラウザタブで共有している。修正は両プラットフォームに適用する。
- ポップアップ（`PopupWebSession`）は独自のデリゲートを持ち、失敗時はログのみでエラー画面を出さない。今回は変更しない。
- ホスト名による分岐はしない。25ch.jp は再現確認の対象であり、修正条件には使わない。

## 6. 実装単位

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M9-1 | 原因の確定と再現手順の記録 | §1.2 / §4 に実測と手順を記入する。コード変更は含めない。`M9-1: 戻る操作の-999キャンセルの原因特定` でコミットする |
| M9-2 | 修正実装と単体テスト | `NavigationErrorPolicy` を追加し、`fail()` を共通経路にする。抑止時に `errorMessage` を設定しない。macOS の build / test が通り、既存 179 件＋新規テストが成功する。`M9-2: キャンセルされたナビゲーションをエラー表示しない` でコミットする |
| M9-3 | SPEC・回帰・手動確認 | SPEC を v0.33（§4.7 / §5.4、F-29、AC-52〜54）に更新し、`docs/MEASURE-M9.md` を完成させる。既存テストの回帰、iOS のビルド、手動確認の依頼を行う。`M9-3: 戻る操作のキャンセル表示の仕様と回帰確認` でコミットする |

各段階の確認方法：

- M9-1：既存ログの再確認と、コード位置の記録。実装はしない。
- M9-2：macOS の build / test。実アプリでの再現確認はユーザーに依頼する。
- M9-3：macOS の build / test、iOS のビルド、手動確認 10 回、実際の失敗表示の確認。

## 7. 受け入れ条件

- **AC-52** macOS のブラウザタブで 25ch.jp のスレッドページから戻る操作を 10 回行っても、「操作を完了できませんでした。（NSURLErrorDomainエラー-999。）」のエラー画面が出ない。ページが表示され、操作できる。実操作はユーザー確認待ち。
- **AC-53** ナビゲーションのキャンセル（`WebKitErrorDomain` 102、`NSURLErrorDomain` -999）は、`didFail` / `didFailProvisionalNavigation` の両方、メインフレーム・サブフレームの両方でエラー画面を出さない。実際の失敗（-1001、-1003、-1004、-1009 など）では従来どおりエラー画面が出る。既存テスト 179 件がすべて成功する。
- **AC-54** iOS のビルドが成功し、macOS と共有する `WebViewModel` の変更で既存の挙動（102 の抑止、ポップアップ、ダウンロード、タブ復元）が変わらない。iOS 実機での再現・非再現はユーザー確認待ち。

## 8. 検証

### 8.1 手動確認（ユーザー確認待ち）

1. 25ch.jp のスレッドを開き、読み込み完了後に戻る。これを 10 回行い、エラー画面が出ないこと。
2. スレッドの読み込み中に戻る（連打を含む）。
3. 戻るを 2 回連続で行い、そのあと進む。
4. トップページから `#res-N` 付きのリンクでスレッドを開き、戻る。
5. エラー画面が出た場合、その時点の URL と、`log show` の `[navigation]` 行（`ignored` か `fail` か、`callback=`、`code=`）を記録する。
6. ブラウザタブで、存在しないホスト（例：`https://invalid.invalid/`）を開き、従来どおりエラー画面が出ること。
7. アカウントタブで、許可ドメイン外のリンクをクリックしてブラウザタブが開き、エラー画面が出ないこと（102 の回帰）。
8. iOS で、可能なら同じ戻る操作を確認する（再現有無と合わせて）。

### 8.2 自動確認

- macOS：
  - `xcodegen generate`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
- iOS：
  - `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- 新規テスト（純粋関数）：
  - `WebKitErrorDomain` 102 → `.policy`。
  - `NSURLErrorDomain` -999 → `.url`。
  - -1001 / -1003 / -1004 / -1009 → `nil`（抑止しない）。
  - 別ドメインの 102 / -999 → `nil`（ドメインも判定に使う）。
  - `WebKitErrorDomain` の 101 など、102 以外 → `nil`。
- 新規テスト（デリゲート経由、macOS）：
  - `didFail` に -999 → `errorMessage` が nil のまま。
  - `didFailProvisionalNavigation` に -999 → `errorMessage` が nil のまま。
  - `didFail` に -1009 → `errorMessage` が設定される。
  - `didFail` に `WebKitErrorDomain` 102 → `errorMessage` が nil のまま（既存挙動の回帰）。
  - -999 の抑止後に -1009 が来た場合、-1009 は表示される（状態が残らない）。

### 8.3 ログでの確認

- 修正前：`[navigation] fail domain=NSURLErrorDomain code=-999 host=25ch.jp current=25ch.jp`（error）。
- 修正後：同じ操作で `[navigation] ignored url cancellation callback=committed host=25ch.jp`（debug）になり、`fail ... code=-999` が出ない。
  - 2026-12-15 の修正版ビルドで、25ch.jp の戻る操作（`decide ... type=2` → `start` → `ignored url cancellation callback=committed host=25ch.jp`）を確認した。81 行のログ全体で -999 の fail は 0 件（`docs/MEASURE-M9.md` §2.5）。
- 実際の失敗では、従来どおり `fail callback=... domain=... code=-1003 ...` などが出る。
- WebKit 側の `isCancellation = 1` と `didFailLoadForFrame` は変わってよい（WebKit の挙動は変えない）。

## 9. リスクと対応

| リスク | 影響 | 対応 |
| --- | --- | --- |
| 実際の失敗が -999 として通知され、表示されなくなる | 失敗に気づけない | -999 はクライアント側の中断を表し、通信失敗は別コードで通知される。抑止時も debug ログを残す。問題時は M9-2 を revert する |
| 抑止時に `isLoading` が実際とずれる | スピナーが残る、早く止まる | `isLoading = webView.isLoading` に合わせる。手動確認で読み込み中の戻るを確認する |
| 102 の扱いを共通化したことで既存挙動が変わる | 外部リンク遷移でエラー表示が出る／出なくなる | 102 の判定結果は従来と同じ。デリゲート経由の回帰テストを追加する |
| エラー表示が次のナビゲーションまで残る | キャンセル以外の古いエラーが残る | 今回は案 D を採らない。残留が問題になった場合は別途プランにする |
| iOS で同じ -999 が別の文脈で起きる | iOS のエラー表示が減る | 抑止はキャンセルのみ。iOS のビルドを確認し、実機確認はユーザーに依頼する |
| WebKit の通知方法が将来変わる | 別のコード・コールバックで通知される | 失敗ログに `callback=` を追加し、`MEASURE-M9.md` に確認手順を残す |

### 9.1 戻し方

- M9-2 のコミットを revert すれば、-999 が再びエラー画面になる。SPEC の記述は M9-3 のコミットに含まれるため、合わせて revert する。
- リリース版にユーザー向けの無効化フラグは設けない。

## 10. 代替案

- **案 B（`fail()` に直接追加）**：ファイルを増やさない場合の代替。テストはデリゲート経由になる。
- **案 C（provisional のみ抑止）**：今回の実測は `didFail` のため、症状は直らない。採用しない。
- **案 D（`didCommit` / `didFinish` でクリア）**：単独では `didFail` の後勝ちで直らない。併用は今回の範囲外。
- **ホスト名（25ch.jp）で分岐**：サイト固有の回避になり、他のサイトで再発する。採用しない。
- **キャッシュ・BFCache の無効化**：戻る・進むの体感が悪化し、原因（表示判定）と対応箇所がずれる。採用しない。

## 11. 決定事項（2026-12-15 承認済み）

M9-2 は次の方針で実装する。

1. **抑止の範囲**：-999 を、全ホスト・全フレーム・両コールバックでエラー表示しない（案 A）。
2. **102 の共通化**：102 の判定を純粋関数へ移し、挙動は変えない。
3. **`isLoading`**：抑止時は `webView.isLoading` に合わせる。
4. **ログ**：失敗ログに `callback=` を追加する。抑止は debug、失敗は error のまま。
5. **iOS**：共有ロジックのため同じ修正を適用し、ビルドのみ確認する（実機確認はユーザー）。
6. **SPEC**：v0.33 で §4.7 / §5.4 を更新し、F-29 と AC-52〜54 を追加する（M9-3）。

## 12. 報告時に確認する項目

- プランの完了条件のうち満たしたもの／未確認のもの
- M9-1 で記録した -999 の実測（日時・コード・コールバック種別・メインフレームか）
- macOS の build / test の結果とテスト件数（既存 179 件＋新規）
- iOS のビルド結果
- 手動確認 10 回の結果（ユーザー確認待ち）
- 実際の失敗（-1009 など）でエラー画面が出ることの確認結果
- SPEC の更新内容と版
- `docs/MEASURE-M9.md` の内容
- コミットハッシュ
