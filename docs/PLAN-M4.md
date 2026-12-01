# M4 実装プラン：ブラウザタブとロケーションバー

- 対象 SPEC：`docs/SPEC.md` v0.20（§2 スコープ、§4.7 ナビゲーション、§4.8 ブラウザタブ、§4.9 テキスト入力、§7 データ、§10 受け入れ条件）
- 前提：M3 完了。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen。ビルド・テストコマンドが通る状態
- 作成日：2026-12-01
- 状態：**M4-5 実装完了**（2026-12-01。GUI の実操作はユーザー確認待ち）
- 作業ブランチ：`m4`（`main` から作成。マージ・push は指示があるまで行わない）
- 参考：なし。外部実装は参照しない

> このマイルストーンは M4-1（ブラウザタブ一式）、M4-2（タブUI・ブラウザ操作・WebKit 互換修正）、M4-3（タブ追加UI・ブラウザタブの入力とタイトル）、M4-4（contenteditable 入力とタイトルテスト安定化）、M4-5（ブラウザタブの最低1枚保証）の 5 段階で構成する。各段階の終了時に、ビルド・テスト・コミットまでを行い、次の段階へは進まない。

## 1. ゴール

Muse アカウントの分離を保ったまま、同じウィンドウに**通常のブラウザタブ**を追加できるようにする。ブラウザタブは `WKWebsiteDataStore.default()` を使い、ブラウザタブ同士で Cookie・localStorage を共有する。Muse アカウントのデータストアとは独立させ、アカウントの 5 件上限にも数えない。

M4-1〜M4-5 の終了時点で、次が言える状態にする。

- タブバー右端の + で Muse アカウントを追加でき、ブラウザタブはロケーションバーの + で追加できる。
- ブラウザタブを複数追加でき、タブごとに最後の URL を保存・復元できる。
- ブラウザタブのロケーションバーで URL を入力し、Enter で移動できる。スキームなしは `https://` を補完する。
- 戻る・進む・再読み込みがロケーションバーから操作できる。
- アカウントタブの許可ドメイン外 http/https メインフレーム遷移を、新しいブラウザタブで開いて選択状態にする。
- アカウントタブとブラウザタブの上部バーを同じ高さにし、タブ切替でレイアウトが動かない。
- 保存済みブラウザタブが無い場合は起動時に 1 枚作成し、ロケーションバーの + とタブの × で追加・閉じる。
- Muse スペースの blob: サブフレームと、WebKit のページ状態が固まった場合のアプリ内復旧に対応する。
- タブバー右端の + を Muse アカウント追加にし、ブラウザタブの Enter 改行とページタイトル表示を追加する。
- ブラウザタブの contenteditable でも Enter 改行 / Ctrl+Enter 送信を有効にし、title 監視テストを決定的にする。
- ブラウザタブが常に最低 1 枚存在し、最後の 1 枚を閉じても空タブが 1 枚作成・選択される。
- 既存のアカウントタブ・ログイン・最終 URL・データストアが壊れない。

## 2. スコープ

### 2.1 やること

- ブラウザタブのモデル、一覧、選択状態、追加・選択・閉じる操作
- `WKWebsiteDataStore.default()` を使うブラウザ用 WebView セッション
- ブラウザタブごとの最終 URL の保存・復元
- ロケーションバー（URL 入力、Enter、戻る、進む、再読み込み、読み込み表示）
- スキームなし入力への `https://` 補完と、`http`/`https` 以外の拒否
- タブバー右端の +（Muse アカウント追加）とロケーションバー右端の +（ブラウザタブ追加）
- アクティブタブの永続化と、アカウント削除・ブラウザタブを閉じた後の選択のフォールバック
- 上部操作バーの高さ統一、起動時のブラウザタブ 1 枚、ロケーションバー右端の +、タブの ×
- Muse スペースの blob: サブフレーム許可と、ブラウザタブの WebView 再生成
- タブバー右端の + の Muse アカウント追加化、ブラウザタブの textarea / contenteditable の Enter 改行、ページタイトル表示
- 最後のブラウザタブを閉じた際の空タブ作成・選択による最低 1 枚保証
- アカウントタブの外部リンクを新しいブラウザタブで開く遷移意図と、その実行
- ブラウザタブ用の単体テスト
- `docs/SPEC.md` への仕様・受け入れ条件の追記

### 2.2 やらないこと

- ブックマーク、履歴一覧、ダウンロード管理、検索エンジン連携
- ブラウザタブの並べ替え、ピン留め、複製
- ブラウザタブのデータ削除 UI（共有の default ストアを消す操作は持たない）
- アカウントとブラウザタブのデータ共有・移行
- 複数ウィンドウ、ブラウザ拡張、ユーザーエージェント切替

## 3. 設計

### 3.1 タブの種類と選択

- `AppTab` を `.account(UUID)` / `.browser(UUID)` の 2 種類とする。
- `TabSelectionStore` がアクティブタブを 1 つ保持し、`polyphony.activeTab` に `account:<UUID>` / `browser:<UUID>` 形式で保存する。
- 起動時に保存値が存在すればそれを採用する。存在しない・対象が消えている場合は、選択中アカウント → 先頭アカウント → 選択中ブラウザタブ → 先頭ブラウザタブの順にフォールバックする。
- アカウントタブの選択は既存の `AccountStore.select(id:)` と `selectedAccountID` を維持し、ブラウザタブの選択は `BrowserTabStore` の `selectedTabID` を維持する。両方を `TabSelectionStore` が仲介する。
- 既存のアカウント用 `selectedAccountID` の意味・保存形式は変えない。

### 3.2 データストアとセッション

- ブラウザタブは `WKWebsiteDataStore.default()` を使う。全ブラウザタブで同一の Cookie・localStorage・キャッシュを共有する。
- アカウントタブは従来どおり `WKWebsiteDataStore(forIdentifier: accountID)` を使い、ブラウザタブとは共有しない。
- ブラウザタブはアカウントの孤児掃除（`allDataStoreIdentifiers`）の対象外とする。default ストアには identifier がないため、アカウント削除の影響を受けない。
- `BrowserSessionStore` はブラウザタブ UUID ごとに `WebViewModel` と `WKWebView` を保持する。非アクティブのブラウザタブも保持する。
- ブラウザタブを閉じるときは、そのタブのセッションと最終 URL だけを破棄する。共有 default ストアのデータは消さない。

### 3.3 WebView のモード

`WebViewModel` に `WebViewMode`（`.museAccount` / `.browser`）を追加する。既定は `.museAccount` とし、既存のアカウント側の挙動を変えない。

| 項目 | Muse アカウント | ブラウザタブ |
| --- | --- | --- |
| データストア | アカウント UUID のストア | `WKWebsiteDataStore.default()` |
| ホーム | `https://muse.ai/` | 空（`about:blank`） |
| ナビゲーション | 許可ドメイン外の http/https メインフレームは新しいブラウザタブへ | `http`/`https` はすべてタブ内で開く。それ以外は拒否 |
| 新しいウィンドウ | 許可 URL は同じ WebView、外部 URL は新しいブラウザタブ | `http`/`https` は同じタブで開く |
| Enter / Ctrl+Enter スクリプト | 注入する | textarea / contenteditable に注入する（ログイン欄・認証パスを除外、ロケーションバーは対象外） |
| 最終 URL の保存条件 | `URLRestorePolicy`（Muse の許可ドメイン等） | `BrowserURLRestorePolicy`（`http`/`https` のみ） |

- `currentURL` を `@Published` にして、ロケーションバーがページ遷移に追随できるようにする。
- ブラウザモードでは `loadHome()` を空ページとして扱い、`reload()` は URL がない場合に何もしない。

### 3.4 ロケーションバー

- ブラウザタブの WebView 上部に置く。
- 戻る・進む・再読み込み、URL 入力欄、読み込みインジケータで構成する。
- Enter で移動する。前後の空白は除去する。
- `http://` / `https://` があればそのまま使う。スキームなしは `https://` を補完する。
- `http`/`https` 以外、ホストなし、空白を含む入力、2048 文字超は移動せず、入力欄の下に短いエラーを表示する。
- ページ遷移で URL が変わったら入力欄へ反映する。ただし入力中（フォーカス中）は上書きしない。
- アクセシビリティラベルを戻る・進む・再読み込み・URL 入力欄に付ける。

### 3.5 タブバーと追加操作

- 既存のアカウントタブの後ろにブラウザタブを並べる。ブラウザタブは地球アイコンと Web ページの title を表示する。空なら「ブラウザ N」、長い場合は末尾省略。
- タブバー右端の + は Muse アカウント追加ボタンにし、5 件到達時は無効化する。
  - ブラウザタブの追加はロケーションバー右端の + が担う。
- ブラウザタブは右クリックメニューから閉じられる。閉じたタブがアクティブなら、残りのブラウザタブ、なければアカウントへフォールバックする。
- アカウントの件数表示は従来どおり「アカウント N / 5」とし、ブラウザタブを数えない。
- 名前変更・削除ボタンは、アカウントタブがアクティブなときだけ有効にする。

### 3.6 永続化

| データ | キー | 内容 |
| --- | --- | --- |
| ブラウザタブ一覧 | `polyphony.browserTabs` | `BrowserTab` の JSON 配列（`id`、`createdAt`） |
| 選択中ブラウザタブ | `polyphony.selectedBrowserTabID` | UUID 文字列 |
| アクティブタブ | `polyphony.activeTab` | `account:<UUID>` / `browser:<UUID>` |
| ブラウザタブの最終 URL | `polyphony.browserTab.lastURL.<UUID>` | `http`/`https` の URL 文字列 |

- ブラウザタブ一覧は起動時に読み、保存済みが無ければ 1 枚作成する。アカウントの初回自動作成とは独立。
- 復号できないブラウザタブ一覧は `polyphony.browserTabs.unreadable.<UUID>` に退避し、空で起動する。
- 最終 URL はページの読み込み完了後 1 秒のデバウンスと、アプリ終了時に同期書き込みする（アカウント側と同じ方式）。
- アカウント側のキー（`polyphony.accounts`、`polyphony.selectedAccountID`、`polyphony.lastURL.<UUID>`）は変更しない。

### 3.7 アカウントタブからの外部リンク

- `URLPolicy.accountIntent(for:isMainFrame:)` を追加し、`allow` / `openInBrowserTab(URL)` / `block` の 3 値を返す。
- アカウントタブの許可ドメイン外 http/https メインフレームは `openInBrowserTab` とする。サブフレームは `allow`、http/https 以外は `block` とする。
- `BrowserTabOpener` が新しいブラウザタブを作成し、その URL を最初の URL として保存し、アクティブにする。
- 新しいウィンドウ要求（`target=_blank` 等）は `WKUIDelegate.createWebViewWith` で同じ意図を使う。`decidePolicyFor` で allow し、`createWebViewWith` で 1 回だけ開く。
- `URLPolicyTests` で遷移意図、`BrowserTabOpenerTests` でタブ作成・選択・初期 URL 保存を確認する。

### 3.8 M4-2 追加修正（2026-12-01）

1. **上部バー高さの統一**：アカウントタブの `.toolbar` をやめ、ブラウザタブと同じコンテンツ内の操作バー（36pt）に統一する。ウィンドウツールバーの出現・消滅による上下移動をなくす。
2. **起動時のブラウザタブと +**：保存済みブラウザタブが無ければ `BrowserTabStore.ensureAtLeastOneTab()` で 1 枚作る。ロケーションバー右端にも新しいタブの + を置く。
3. **タブの × 閉じる**：ブラウザタブのタイトル部分と × を別ボタンにし、× で閉じる。選択状態は既存のフォールバックに従う。
4. **Muse スペース**：Muse のスペースは `blob:https://muse.ai/...` をサブフレームで使う。アカウントタブでは許可ドメイン由来の blob サブフレームだけ許可し、メインフレームの blob は拒否する。ブラウザタブでは http/https 由来の blob を許可する。
5. **ブラウザタブの復旧**：右クリックメニューに「タブを再読み込み（WebView 再生成）」を追加する。URL を維持して WKWebView を作り直す。

### 3.9 M4-3 追加修正（2026-12-01）

1. **タブバー右端の +**：サブメニューを廃止し、Muse アカウント追加ボタンにする。5 件時は無効化し、help と accessibility を「Museアカウントを追加」に揃える。ブラウザタブの + はロケーションバー右端に残す。
2. **ブラウザタブの Enter 改行**：`MuseTextInputScript` にブラウザ用ソースを追加し、ホスト制限なしで textarea に適用する。ログイン入力欄と認証パスは除外する。`BrowserSessionStore` にも Enter改行設定を追加し、既存・新規セッションへ即時反映する。ロケーションバーは SwiftUI 側の入力欄なので対象外。
3. **ブラウザタブのページタイトル**：`WKUserScript` の title 監視（MutationObserver）と `WKScriptMessageHandler` で `WebViewModel.pageTitle` を更新し、`BrowserTabStore` に保存する。表示は title、空なら「ブラウザ N」、長い場合は末尾省略。

#### M4-2 の調査メモ

- **Telegram Web K の QR**：ブラウザタブの実画面で QR のプレースホルダ（スピナー）が残る状態を確認した。同じデータストアをコピーした WKWebView 検証では、user agent・Cookie・localStorage・IndexedDB・crypto.subtle・service worker が利用可能で、QR canvas 480×480 が生成された。アプリを再起動すると同じタブで QR が表示された。コンソール、UA、IndexedDB、third-party storage、ナビゲーション許可には原因を特定できず、WebKit のページ／WebContent プロセスの状態に依存する再現性の低い問題と判断した。外部ブラウザへは飛ばさず、アプリ再起動またはタブの WebView 再生成で復旧する。
- **Muse スペース**：スペースを開くと `blob:https://muse.ai/...` のサブフレーム遷移が発生し、`URLPolicy` が `blob:` を一律拒否していた。許可ドメイン由来の blob サブフレームを許可することで、遷移が通ることを検証した。Telegram と Muse スペースは「非 http(s) サブフレームを拒否していた」点が共通するが、Telegram の QR 不出現は blob 拒否だけでは再現しなかったため、原因は別と切り分けた。

#### M4-3 の調査メモ

- title 監視は `document.head` の `MutationObserver` で SPA の title 変更にも追随する。
- `WKUserContentController` のメッセージハンドラは弱参照プロキシを介し、WebViewModel との循環参照を避ける。
- ブラウザ用入力スクリプトは非 Muse ホストでも動作するが、ログイン入力欄（`one-time-code`、login/signin/auth の form）と認証パスは除外する。

### 3.10 M4-4 レビュー修正（2026-12-01）

1. **contenteditable 対応**：`textarea` に加えて `contenteditable`（`role=textbox` 相当）を対象にする。Enter は `document.execCommand("insertLineBreak")` を優先し、変化しない場合は Range で `<br>` を挿入して `input` イベントを発火する。Ctrl+Enter は送信ボタン click、なければ合成 Enter。既存の `textarea` の処理は変更しない。
2. **ログイン・認証の除外**：`one-time-code` / password autocomplete / login・signin・auth の form / 認証系の aria-label・placeholder を除外する。ロケーションバーは SwiftUI 側の入力欄なので対象外。
3. **タイトル監視テストの安定化**：ナビゲーション完了時の `WKWebView.title` が nil でも、先に届いた title 通知を消さないようにする。テストは expectation ではなく `pageTitle` をポーリングして確認する。

#### M4-4 の調査メモ

- 全体実行で1回だけ `XCTAssertEqual(nil, Optional("First"))` が発生した原因は、title 監視スクリプトの通知が `didFinish` より先に届いた後、`WKWebView.title` がまだ nil の `didFinish` フォールバックが `pageTitle` を消していた競合と判断した。
- `updatePageTitleFromNavigation()` は `webView.title` が nil/空のときは何もしない。空 title は監視スクリプトが通知する。
- contenteditable の Enter は WebKit で `insertLineBreak` が通らない場合に Range で `<br>` を挿入する。サイトのエディタが独自に DOM を管理する場合、入力イベントの発火までを保証し、DOM の意味付けはサイトに委ねる。

### 3.11 M4-5 ブラウザタブの最低1枚保証（2026-12-01）

- `BrowserTabStore.close(id:)` を追加し、閉じた結果を `.removed` / `.replacedWithEmpty(BrowserTab)` / `.notFound` で返す。
- 最後の 1 枚を閉じたら、配列から削除した直後に空の `BrowserTab` を 1 枚作成し、`selectedTabID` を新しいタブへ変更して保存する。0 枚にはしない。
- 複数タブがある場合は従来どおり、選択中タブを閉じたら次のタブ、なければ直前のタブへ移る。並び順と他タブの状態は変更しない。
- ContentView は `.replacedWithEmpty` のとき新しいタブを選択する。`wasActive` に関係なく選択する。
- テスト: 最後の 1 枚を閉じると新しい空タブが 1 枚できて選択され、再読み込み後も維持されること。

## 4. 実装単位

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M4-1 | ブラウザタブ一式と外部リンクのブラウザタブ展開 | §5 の受け入れ条件を満たし、ビルド・テストが通り、`M4: ブラウザタブとロケーションバー` に続く追加変更を `M4: 外部リンクをアプリ内ブラウザで開く` でコミットする |
| M4-2 | タブUI統一・ブラウザタブ操作・Muse スペース対応 | AC-23〜AC-26 を満たし、ビルド・テストが通り、`M4: タブUIとWebKit互換性を改善` でコミットする |
| M4-3 | タブ追加UI・ブラウザタブの Enter 改行・ページタイトル | AC-27 を含む §5 を満たし、ビルド・テストが通り、`M4: タブ追加UIとブラウザタブの入力・タイトルを改善` でコミットする |
| M4-4 | contenteditable の Enter 改行とタイトル監視テストの安定化 | AC-28 を含む §5 を満たし、ビルド・テストが通り、`M4: contenteditable対応とタイトル監視テストの安定化` でコミットする |
| M4-5 | ブラウザタブの最低1枚保証 | AC-24 を満たし、ビルド・テストが通り、`M4: ブラウザタブの最低1枚を保証` でコミットする |

M4-1〜M4-5 は次の順で進める。

1. URL 解決・復元ポリシー、ブラウザタブ・最終 URL・アクティブタブのストア
2. ブラウザ用セッション、`WebViewModel` のモードとナビゲーション分岐
3. ロケーションバー、ブラウザ WebView、タブバー、ContentView の統合
4. アカウントタブの外部リンク意図と `BrowserTabOpener` の統合
5. 単体テスト、SPEC / README の更新
6. タブバー + の変更、ブラウザタブの Enter 改行とページタイトル
7. contenteditable 対応、タイトル監視テストの安定化
8. 最後のブラウザタブを閉じた際の空タブ作成
9. build / test、差分確認、コミット

## 5. 受け入れ条件

SPEC §10 の AC-08（M4 更新）と AC-18〜AC-28 に対応する。

- **AC-18** ブラウザタブが `WKWebsiteDataStore.default()` を使い、ブラウザタブ同士で Cookie・localStorage を共有する。アカウントのデータストアとは共有しない。
- **AC-19** ブラウザタブのロケーションバーで URL を入力して Enter で移動できる。スキームなしは `https://` が補完され、戻る・進む・再読み込みが動く。
- **AC-20** ブラウザタブを複数追加でき、再起動後にタブ一覧と各タブの最終 URL が復元される。
- **AC-21** タブバー右端の + で Muse アカウントを追加でき、5 件時は無効になる。ブラウザタブはロケーションバー右端の + で追加できる。
- **AC-22** 既存のアカウントタブ・ログイン・最終 URL・データストアが維持される。ブラウザタブは 5 アカウント上限に数えない。ブラウザタブにも Enter / Ctrl+Enter スクリプトを注入し、ロケーションバーの Enter には影響しない。
- **AC-08（M4 更新）** アカウントタブで許可ドメイン外の http/https メインフレーム遷移は、新しいブラウザタブで開かれ、そのタブが選択される。サブフレームはアカウントタブ内に留まり、`javascript:` などの危険なスキームは開かれない。
- **AC-23** アカウントタブとブラウザタブの上部操作バーが同じ高さで、タブ切替でレイアウトが上下に動かない。
- **AC-24** 保存済みブラウザタブが無い場合は起動時に 1 枚作成される。ロケーションバー右端の + で新しいタブを追加でき、タブの × または右クリックメニューで閉じられる。最後の 1 枚を閉じた場合は空のブラウザタブが 1 枚作成され、選択される。ブラウザタブが 0 枚になることはない。
- **AC-25** Muse のスペースが `blob:` サブフレームを使う場合も読み込める。許可ドメイン外の blob は拒否される。
- **AC-26** ブラウザタブの右クリックから WebView を再生成して再読み込みでき、URL が維持される。Telegram の QR が表示されない状態は、アプリ再起動またはこの再生成で復旧できる。外部ブラウザへは飛ばさない。
- **AC-27** ブラウザタブの表示名が Web ページの title になり、title の変更に追随する。title が空なら「ブラウザ N」、長い場合はタブ内で末尾が省略表示される。
- **AC-28** ブラウザタブの `contenteditable`（`role=textbox` 相当）で Enter は改行、Ctrl+Enter は送信になる。トグル OFF では Web 既定の動作になる。ログイン・認証系の入力欄とロケーションバーは対象外。既存の `textarea` の挙動は変わらない。

## 6. テスト

- `BrowserURLResolverTests`
  - スキームなし → `https://` 補完、`http`/`https` 維持、空白除去
  - 空・空白のみ・非 Web スキーム・ホストなし・長すぎる URL の拒否
  - ブラウザ用最終 URL ポリシー（任意の `http`/`https` を許可）
- `BrowserTabStoreTests`
  - 初回は空、追加・複数追加・選択・永続化
  - 選択中タブを閉じたときのフォールバック、最後のタブを閉じたときの空状態
  - `ensureAtLeastOneTab()` が空のときだけ 1 枚作成し、既存タブを置き換えないこと
  - 最後の 1 枚を閉じると、新しい空タブが 1 枚作成されて選択され、再読み込み後も維持されること
  - title の保存・空 title のフォールバック・表示名の「ブラウザ N」フォールバック
  - アカウント 5 件とブラウザタブ複数件が互いに影響しないこと
- `BrowserLastURLStoreTests`
  - タブごとの保存・復元、非 Web URL の拒否、長さ制限、削除
- `TabSelectionStoreTests`
  - アクティブタブの永続化・復元、存在しないタブからのフォールバック
- `BrowserSessionStoreTests`
  - ブラウザセッションが `WKWebsiteDataStore.default()` を共有すること
  - `recreateSession` が URL を維持して新しいモデルを作ること
  - Enter 改行設定が既存・新規ブラウザセッションへ反映されること
  - title 変更がブラウザタブの保存処理へ伝わり、didFinish の nil title で消えないこと
- `URLPolicyTests`
  - 許可ドメインはアカウントタブ内、許可ドメイン外の http/https メインフレームは `openInBrowserTab`、サブフレームは `allow`、危険スキームは `block`
  - 許可ドメイン由来の blob サブフレームは `allow`、メインフレームの blob と外部ドメイン由来の blob は `block`
- `BrowserTabOpenerTests`
  - 外部リンクからブラウザタブが作成され、選択され、初期 URL が保存されること
  - 非 Web URL ではタブを作成しないこと
- `MuseTextInputScriptTests`
  - ブラウザ用スクリプトが非 Muse ホストの textarea でも Enter 改行・Ctrl+Enter 送信になること
  - contenteditable で Enter 改行・Ctrl+Enter 送信・トグル OFF の素通しになること
  - ログイン用 contenteditable では Enter を処理しないこと
- 既存テスト（AccountStore / LastURLStore / Enter スクリプト等）がすべて通ること

## 7. リスクと対応

| リスク | 影響 | 対応 |
| --- | --- | --- |
| default ストアの共有により、ブラウザタブ間で意図せずログインが共有される | ブラウザタブの仕様どおり | 仕様に明記する。Muse アカウントとは分離する |
| ブラウザタブを閉じても default ストアのデータは残る | データが残る | 仕様に明記する。削除 UI は非スコープ |
| ブラウザタブの増加でメモリが増える | メモリ使用量増加 | 上限は設けず、非アクティブも保持する（アカウントと同じ方針） |
| WebView のモード分岐で既存の Muse 側の挙動が変わる | ログイン・遷移の regression | 既定を `.museAccount` とし、既存テストとビルドで確認する |
| ロケーションバーの URL 解釈が曖昧 | 誤った遷移 | 単体テストで `http`/`https` とスキーム補完を固定する |
| 外部リンクを新しいタブで開く際に二重に開く | ブラウザタブが 2 つできる | 通常のメインフレームは `decidePolicyFor` で 1 回だけ開く。新しいウィンドウ要求は `decidePolicyFor` で allow し、`createWebViewWith` で 1 回だけ開く |

## 8. 報告時に確認する項目

- プランの完了条件のうち満たしたもの／未確認のもの
- build / test の結果とテスト件数
- AC-08（M4 更新）と AC-18〜AC-28 のうち、コード・単体テストで確認できたものと、GUI 操作が必要なためユーザー確認待ちのもの
- コミットハッシュ
