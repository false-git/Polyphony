# M4 実装プラン：ブラウザタブとロケーションバー

- 対象 SPEC：`docs/SPEC.md` v0.15（§2 スコープ、§4.8 ブラウザタブ、§7 データ、§10 受け入れ条件）
- 前提：M3 完了。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen。ビルド・テストコマンドが通る状態
- 作成日：2026-12-01
- 状態：**M4-1 実装完了**（2026-12-01。GUI の実操作はユーザー確認待ち）
- 作業ブランチ：`m4`（`main` から作成。マージ・push は指示があるまで行わない）
- 参考：なし。外部実装は参照しない

> このマイルストーンは M4-1 の 1 段階で構成する。M4-1 の終了時に、ビルド・テスト・コミットまでを行い、次の段階へは進まない。

## 1. ゴール

Muse アカウントの分離を保ったまま、同じウィンドウに**通常のブラウザタブ**を追加できるようにする。ブラウザタブは `WKWebsiteDataStore.default()` を使い、ブラウザタブ同士で Cookie・localStorage を共有する。Muse アカウントのデータストアとは独立させ、アカウントの 5 件上限にも数えない。

M4-1 の終了時点で、次が言える状態にする。

- タブバーの追加操作から「Museアカウント」と「ブラウザタブ」を選べる。
- ブラウザタブを複数追加でき、タブごとに最後の URL を保存・復元できる。
- ブラウザタブのロケーションバーで URL を入力し、Enter で移動できる。スキームなしは `https://` を補完する。
- 戻る・進む・再読み込みがロケーションバーから操作できる。
- アカウントタブの許可ドメイン外 http/https メインフレーム遷移を、新しいブラウザタブで開いて選択状態にする。
- 既存のアカウントタブ・ログイン・最終 URL・データストアが壊れない。

## 2. スコープ

### 2.1 やること

- ブラウザタブのモデル、一覧、選択状態、追加・選択・閉じる操作
- `WKWebsiteDataStore.default()` を使うブラウザ用 WebView セッション
- ブラウザタブごとの最終 URL の保存・復元
- ロケーションバー（URL 入力、Enter、戻る、進む、再読み込み、読み込み表示）
- スキームなし入力への `https://` 補完と、`http`/`https` 以外の拒否
- タブバー追加メニュー（Museアカウント／ブラウザタブ）
- アクティブタブの永続化と、アカウント削除・ブラウザタブを閉じた後の選択のフォールバック
- アカウントタブの外部リンクを新しいブラウザタブで開く遷移意図と、その実行
- ブラウザタブ用の単体テスト
- `docs/SPEC.md` への仕様・受け入れ条件の追記

### 2.2 やらないこと

- ブックマーク、履歴一覧、ダウンロード管理、検索エンジン連携
- ブラウザタブの並べ替え、ピン留め、複製
- ブラウザタブのデータ削除 UI（共有の default ストアを消す操作は持たない）
- アカウントとブラウザタブのデータ共有・移行
- ブラウザタブへの Muse 用 Enter / Ctrl+Enter スクリプトの注入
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
| Enter / Ctrl+Enter スクリプト | 注入する | 注入しない |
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

- 既存のアカウントタブの後ろにブラウザタブを並べる。ブラウザタブは地球アイコンと「ブラウザ N」で表示する。
- 追加ボタンをメニューにし、「Museアカウント…」と「ブラウザタブ」を選べるようにする。
  - アカウント 5 件到達時は「Museアカウント…」だけを無効化する。「ブラウザタブ」は常に追加できる。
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

- ブラウザタブ一覧は起動時に読み、空でも自動作成しない（アカウントの初回自動作成とは独立）。
- 復号できないブラウザタブ一覧は `polyphony.browserTabs.unreadable.<UUID>` に退避し、空で起動する。
- 最終 URL はページの読み込み完了後 1 秒のデバウンスと、アプリ終了時に同期書き込みする（アカウント側と同じ方式）。
- アカウント側のキー（`polyphony.accounts`、`polyphony.selectedAccountID`、`polyphony.lastURL.<UUID>`）は変更しない。

### 3.7 アカウントタブからの外部リンク

- `URLPolicy.accountIntent(for:isMainFrame:)` を追加し、`allow` / `openInBrowserTab(URL)` / `block` の 3 値を返す。
- アカウントタブの許可ドメイン外 http/https メインフレームは `openInBrowserTab` とする。サブフレームは `allow`、http/https 以外は `block` とする。
- `BrowserTabOpener` が新しいブラウザタブを作成し、その URL を最初の URL として保存し、アクティブにする。
- 新しいウィンドウ要求（`target=_blank` 等）は `WKUIDelegate.createWebViewWith` で同じ意図を使う。`decidePolicyFor` で allow し、`createWebViewWith` で 1 回だけ開く。
- `URLPolicyTests` で遷移意図、`BrowserTabOpenerTests` でタブ作成・選択・初期 URL 保存を確認する。

## 4. 実装単位

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M4-1 | ブラウザタブ一式と外部リンクのブラウザタブ展開 | §5 の受け入れ条件を満たし、ビルド・テストが通り、`M4: ブラウザタブとロケーションバー` に続く追加変更を `M4: 外部リンクをアプリ内ブラウザで開く` でコミットする |

M4-1 は次の順で進める。

1. URL 解決・復元ポリシー、ブラウザタブ・最終 URL・アクティブタブのストア
2. ブラウザ用セッション、`WebViewModel` のモードとナビゲーション分岐
3. ロケーションバー、ブラウザ WebView、タブバー、ContentView の統合
4. アカウントタブの外部リンク意図と `BrowserTabOpener` の統合
5. 単体テスト、SPEC / README の更新
6. build / test、差分確認、コミット

## 5. 受け入れ条件

SPEC §10 の AC-08（M4 更新）と AC-18〜AC-22 に対応する。

- **AC-18** ブラウザタブが `WKWebsiteDataStore.default()` を使い、ブラウザタブ同士で Cookie・localStorage を共有する。アカウントのデータストアとは共有しない。
- **AC-19** ブラウザタブのロケーションバーで URL を入力して Enter で移動できる。スキームなしは `https://` が補完され、戻る・進む・再読み込みが動く。
- **AC-20** ブラウザタブを複数追加でき、再起動後にタブ一覧と各タブの最終 URL が復元される。
- **AC-21** タブバーの追加メニューから「Museアカウント…」と「ブラウザタブ」を選べる。アカウント 5 件時はアカウント追加だけが無効になる。
- **AC-22** 既存のアカウントタブ・ログイン・最終 URL・データストアが維持される。ブラウザタブは 5 アカウント上限に数えない。ブラウザタブに Muse 用 Enter スクリプトを注入しない。
- **AC-08（M4 更新）** アカウントタブで許可ドメイン外の http/https メインフレーム遷移は、新しいブラウザタブで開かれ、そのタブが選択される。サブフレームはアカウントタブ内に留まり、`javascript:` などの危険なスキームは開かれない。

## 6. テスト

- `BrowserURLResolverTests`
  - スキームなし → `https://` 補完、`http`/`https` 維持、空白除去
  - 空・空白のみ・非 Web スキーム・ホストなし・長すぎる URL の拒否
  - ブラウザ用最終 URL ポリシー（任意の `http`/`https` を許可）
- `BrowserTabStoreTests`
  - 初回は空、追加・複数追加・選択・永続化
  - 選択中タブを閉じたときのフォールバック、最後のタブを閉じたときの空状態
  - アカウント 5 件とブラウザタブ複数件が互いに影響しないこと
- `BrowserLastURLStoreTests`
  - タブごとの保存・復元、非 Web URL の拒否、長さ制限、削除
- `TabSelectionStoreTests`
  - アクティブタブの永続化・復元、存在しないタブからのフォールバック
- `BrowserSessionStoreTests`
  - ブラウザセッションが `WKWebsiteDataStore.default()` を共有すること
- `URLPolicyTests`
  - 許可ドメインはアカウントタブ内、許可ドメイン外の http/https メインフレームは `openInBrowserTab`、サブフレームは `allow`、危険スキームは `block`
- `BrowserTabOpenerTests`
  - 外部リンクからブラウザタブが作成され、選択され、初期 URL が保存されること
  - 非 Web URL ではタブを作成しないこと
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
- AC-08（M4 更新）と AC-18〜AC-22 のうち、コード・単体テストで確認できたものと、GUI 操作が必要なためユーザー確認待ちのもの
- コミットハッシュ
