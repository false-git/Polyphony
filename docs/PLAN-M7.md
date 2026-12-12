# M7 実装プラン：チャットの添付（ファイル選択）対応

- 対象 SPEC：`docs/SPEC.md` v0.30（§2 スコープ、§4.7 ナビゲーション、§4.13 ポップアップ、§6.2 ログ、§10 受け入れ条件、§12 iOS 版）
- 前提：M6 完了（`main` = `b8ae087`）。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen。macOS の build / test と iOS のビルドが通る状態
- 作成日：2026-12-11（2026-12-12 iOS 方針を変更）
- 状態：**M7-1〜M7-3 実装済み（M7 完了。実機確認の一部は未確認）**
- iOS 方針：iPhone 版は WebKit 既定のファイル選択で添付できることをユーザーが確認済み（2026-12-12）。挙動を変えないため、Polyphony 独自の `runOpenPanelWith` は iOS に実装しない。
- 作業ブランチ：`m7`（`main` の `b8ae087` から作成済み。このプランは M7-1 のコミットに含める）
- 参考：なし。外部実装は参照しない

> このマイルストーンは M7-1（共通ロジックと macOS）、M7-2（ポップアップと iOS 既定動作の確認）、M7-3（SPEC・回帰・手動確認）の 3 段階で構成する。各段階の終了時にビルド・テスト・コミットを行い、次の段階へは進まない。

## 1. 背景と原因

### 1.1 現象

macOS 版の Muse アカウントタブで、チャット入力欄の「+」（添付）ボタンを押しても何も起きない。ファイル選択パネルが表示されず、エラーも出ない。iOS 版では同じ入力欄の「+」が既に動作している（2026-12-12 ユーザー確認）。WebKit 既定のファイル選択が使われているため、M7 では iOS の挙動を変えない。

### 1.2 原因

1. Polyphony は `WKUIDelegate` の `webView(_:runOpenPanelWith:initiatedByFrame:completionHandler:)` を実装していない。`WKUIDelegate` の拡張には `createWebViewWith` しかない（`Polyphony/WebViewModel.swift:751-797`）。`runOpenPanel` / `openPanel` の実装はリポジトリ内に 0 件。
2. `WebViewModel` は自分を `WKUIDelegate` に設定している（`Polyphony/WebViewModel.swift:158`）。ポップアップの `PopupWebSession` も同様に自分を `WKUIDelegate` に設定しているが、実装は `createWebViewWith` と `webViewDidClose` だけ（`Polyphony/PopupWebSession.swift:80`、`:292-311`）。
3. Muse のフロントエンドは、添付ボタンで隠しファイル入力をクリックしている。2026-12-11 時点で確認した Muse 配信 JS（WebKit のネットワークキャッシュ）には、次の入力とクリック処理がある。
   - `<input ref={nt} type="file" multiple class="sr-only" aria-hidden>`
   - ボタンは label「Attach file」で、`onClick: nt.current?.click()`。
   - `accept` の指定はなく、全ファイル種別が対象。`multiple` があるため複数選択を要求する。
4. macOS の `WKWebView` は `<input type="file">` のクリックを `WKUIDelegate.runOpenPanelWith` に委譲する。実装がない場合、WebKit はパネルを表示せず、ページにも選択結果を返さない。このため「押しても何も起きない」ように見える。Muse 側の不具合や権限エラーではない。iOS は WebKit 既定のファイル選択が動作しており、この症状は macOS に限られる。

### 1.3 既存実装の前提

- アカウントタブ、ブラウザタブは共通の `WebViewModel` を使う（`Polyphony/WebViewModel.swift:28-31`、`:68-159`）。`WKUIDelegate` も共通。
- ポップアップは `PopupWebSession` が独自の `WKWebView` と `WKUIDelegate` を持つ（`Polyphony/PopupWebSession.swift:40-90`）。
- iOS は WebKit 既定のファイル選択が動作しているため、Polyphony はファイル選択用のビューコントローラ探索を持たない。`IOSPopupPresenter` の最上位ビューコントローラ探索（`PolyphonyIOS/IOSPopupPresenter.swift:55-91`）はポップアップ専用のまま変更しない。
- macOS の App Sandbox は無効（`project.yml:18`）。iOS の deployment target は 27.0（`project.yml:43-44`）。

### 1.4 なぜ今回直すのか

SPEC は Muse の Web 画面を WKWebView で使うことを前提にしている。添付はチャットの基本操作であり、`<input type="file">` を押しても無反応なのは既存機能の欠落である。M6 で追加したポップアップ内にも同じ入力がある可能性があるため、アカウントタブだけを直すと同じ問題が残る。原因が WebKit の標準デリゲート未実装に限定されているため、仕様変更としてファイル選択対応を追加する。

## 2. ゴール

M7-1〜M7-3 の終了時点で、次が言える状態にする。

- macOS 版の Muse アカウントタブで添付ボタンを押すと、親ウィンドウに対する `NSOpenPanel` のシートが開く。
- iOS 版は WebKit 既定のファイル選択をそのまま使い、添付操作の挙動を変えない。
- macOS で、1 件選択、複数選択、キャンセルが `WKOpenPanelParameters` の `allowsMultipleSelection` / `allowsDirectories` に沿って動く。
- 選択したファイルが Muse の添付として扱われ、送信できる。
- ブラウザタブとアカウントタブのポップアップでも、同じ添付操作が動く。
- パネル表示中の二重クリックや別画面からの要求で、パネルが二重に開いたり、完了ハンドラが二重に呼ばれたりしない。
- ファイル名・パス・内容をログに出さない。開いた／キャンセル／失敗と、件数・種別（ファイル／ディレクトリ）だけを記録する。
- 既存のログイン、アカウント分離、ポップアップ、ブラウザタブ、最終 URL 保存、Enter 改行、Markdown コピー、HTML ダウンロードが壊れない。
- 既存テストを書き換えず、すべて成功する。

## 3. スコープ

### 3.1 やること

- macOS の `WKUIDelegate.runOpenPanelWith` を `WebViewModel` と `PopupWebSession` に実装する。`#if os(macOS)` で囲み、iOS には実装しない。
- `WKOpenPanelParameters` から、複数選択・ディレクトリ選択の要求を読み取る。共通の `FileOpenPanelRequest(parameters:)` に集約する。
- macOS は `NSOpenPanel` を親ウィンドウのシートとして表示する。
- iOS は WebKit 既定のファイル選択を利用し、Polyphony 独自の実装を追加しない。
- キャンセル時は `completionHandler(nil)` を呼ぶ。選択時は URL 配列を返す。
- パネル表示中の再入を防ぎ、完了ハンドラを必ず 1 回だけ呼ぶ。
- ファイル選択のログ（open / cancel / failure / busy、件数・種別まで）を追加する。
- ファイル選択の設定を組み立てる純粋ロジックと、再入を管理するクラスの単体テストを追加する。
- `docs/SPEC.md` の仕様変更、受け入れ条件、`docs/MEASURE-M7.md` の追加。
- macOS のビルド・テスト、iOS のビルドと、実機・GUI の手動確認項目の整備。

### 3.2 やらないこと

- ドラッグ＆ドロップによるファイル添付。
- カメラ撮影、写真ライブラリ専用 UI、スキャン。
- ファイル内容の変換・圧縮・プレビュー・画像リサイズ。
- アプリ独自のファイル選択画面、最近使ったファイル、ブックマーク。
- アップロードの進捗表示、中断・再開、失敗した添付の再試行 UI。
- `accept` 属性に基づくファイル種別のフィルタ。`WKOpenPanelParameters` は `accept` を公開しないため、パネル側では制限しない。
- iOS のファイル選択実装（WebKit 既定を使うため）。iOS のディレクトリ選択も独自には扱わない。
- セキュリティスコープ付きブックマークの保存、再起動後のファイルアクセス維持。
- Muse の添付 UI 自体の変更、JavaScript シムによる `<input type="file">` の置き換え。
- ブラウザタブのポップアップ対応など、M7 と無関係な既存仕様の変更。

## 4. 設計

### 4.1 全体像

- 共通の純粋ロジックと再入管理を `Polyphony/` に置く。
  - `FileOpenPanelRequest`：`allowsMultipleSelection`、`allowsDirectories` を持つ値型。
  - `FileOpenPanelPolicy`：要求から macOS のパネル設定を組み立てる純粋関数。
  - `FileOpenPanelCoordinator`：アプリ全体で 1 つのパネルだけを表示し、完了時に状態を戻す `@MainActor` クラス。`shared` は `#if os(macOS)` でのみ macOS 用プレゼンタを生成する。
  - `FileOpenPanelSurface`：ログ用に `account` / `browser` / `popup` を区別する値型。`WebViewModel` は `mode` から account / browser を決め、`PopupWebSession` は popup を渡す。
  - `FileOpenPanelPresenting`：プラットフォーム別プレゼンタのプロトコル。
- プラットフォーム別の表示：
  - macOS：`Polyphony/MacFileOpenPanel.swift` の `MacFileOpenPanelPresenter`。
  - iOS：独自プレゼンタを持たず、WebKit 既定のファイル選択を使う。
- `WebViewModel` の `WKUIDelegate` 拡張に `runOpenPanelWith` を追加し、`FileOpenPanelCoordinator` に委譲する。iOS ではメソッド自体をコンパイルしない。
- `PopupWebSession` の `WKUIDelegate` 拡張にも同じメソッドを macOS でのみ追加し、同じコーディネータに委譲する（M7-2）。
- ブラウザタブは `WebViewModel` を共有しているため、追加実装なしで同じ挙動になる。
- `project.yml` の iOS ターゲット `excludes` に `MacFileOpenPanel.swift` を追加する（`project.yml:47-60` の既存リストに 1 行追加）。共有ファイルは `Polyphony/` に置く。
- iOS の既存ポップアップ表示（`IOSPopupPresenter`）は変更しない。

### 4.2 パネル設定の組み立て

`WKOpenPanelParameters` は公開イニシャライザを持たないため、デリゲート内で次の `FileOpenPanelRequest` に写してから純粋ロジックに渡す。

```swift
struct FileOpenPanelRequest: Equatable, Sendable {
    let allowsMultipleSelection: Bool
    let allowsDirectories: Bool
}
```

- `FileOpenPanelPolicy` は、要求を macOS の設定に変換する。
  - `canChooseFiles`、`canChooseDirectories`、`allowsMultipleSelection`。
- macOS のディレクトリ要求：
  - `allowsDirectories == true`：`canChooseDirectories = true`、`canChooseFiles = false`、`allowsMultipleSelection` は要求どおり。
  - `allowsDirectories == false`：`canChooseDirectories = false`、`canChooseFiles = true`。
- iOS は独自のポリシーを持たない。WebKit 既定のファイル選択に任せる。
- `accept` の指定は `WKOpenPanelParameters` から取得できない。パネルでは全ファイル種別を表示し、Muse / WebKit 側の受け入れ判定に委ねる。これは仕様に明記する。
- 判定は文字列や UI に依存しない値型で実装し、macOS のテストターゲットから単体テストできるようにする。

### 4.3 macOS の表示

- `MacFileOpenPanelPresenter` が `NSOpenPanel` を作る。
- 設定：
  - `allowsMultipleSelection = request.allowsMultipleSelection`
  - `canChooseFiles` / `canChooseDirectories` は §4.2 のとおり
  - `canCreateDirectories = false`
  - `resolvesAliases = true`
- 親ウィンドウは `webView.window` を第一候補にする。取得できない場合は `NSApp.keyWindow` → `NSApp.mainWindow` の順にフォールバックする。どれも取得できない場合は、パネルを表示せず `filepanel_fail reason=no_window` をログに残し、`completionHandler(nil)` を呼ぶ。
- `beginSheetModal(for: parentWindow)` でシート表示する。アプリ全体をブロックする `runModal` は使わない。
- 応答が `.OK` なら `panel.urls` を返す。`.cancel` または URL が空なら `nil` を返す。
- 完了ハンドラは `NSOpenPanel` のシート終了時に 1 回だけ呼ぶ。キャンセルも `nil` として必ず呼ぶ。
- ポップアップ内では `webView.window` がポップアップの `NSWindow` になるため、そのウィンドウに対するシートになる。

### 4.4 iOS の表示

- iOS は WebKit 既定のファイル選択を使う。`WebViewModel` / `PopupWebSession` に `runOpenPanelWith` を実装しない。
- 2026-12-12 時点で、iPhone 版の Muse アカウントタブでは「+」から既定のファイル選択が開き、添付できることをユーザーが確認済み。
- Polyphony が独自の `WKUIDelegate` 実装を追加すると、WebKit の既定動作を上書きして現在動いている添付を壊す可能性がある。このため iOS は変更しない。
- iOS の変更は「ビルドが通り、既存の WebKit 既定動作を妨げるコードを追加していないこと」までを自動確認とし、実際の添付操作はユーザー確認待ちとする。

### 4.5 対象画面（アカウント・ブラウザ・ポップアップ）

- **アカウントタブ**：macOS の `WebViewModel` の `runOpenPanelWith` で対応する。今回の主対象。
- **ブラウザタブ**：`WebViewModel` を共有しているため、同じメソッドで自動的に対応する。追加の分岐は設けない。
- **ポップアップ**：macOS の `PopupWebSession` の `WKUIDelegate` にも同じメソッドを追加する（M7-2）。OAuth の途中やコネクタ設定画面でファイル入力を求められる可能性があり、未実装だと同じ無反応が再発する。共有の `FileOpenPanelCoordinator` に委譲するだけで、表示・キャンセル・ログの実装は共通になる。
- **iOS**：アカウントタブ、ブラウザタブ、ポップアップのいずれも WebKit 既定のファイル選択を使う。Polyphony は追加実装をしない。
- 対象は **macOS のアカウントタブ、ブラウザタブ、ポップアップの 3 画面**とする。iOS は既定動作の確認のみ行う。

### 4.6 再入と完了ハンドラ

- `FileOpenPanelCoordinator` は `@MainActor` のクラスとし、アプリ全体で 1 つのインスタンス（`shared`）を使う。
- パネル表示中に別の `runOpenPanelWith` が来た場合（二重クリック、別タブ、ポップアップからの要求）は、2 つ目を表示しない。`filepanel_busy` をログに残し、2 つ目の `completionHandler(nil)` を即座に呼ぶ。
- 1 つ目のパネルが閉じたら、必ずコーディネータの「表示中」状態を解除してから、保存しておいた完了ハンドラを呼ぶ。
- プレゼンタは `FileOpenPanelResult`（selected / cancelled / failed）を返し、コーディネータが完了ハンドラとログに変換する。これにより、失敗理由をログに残しつつ、WebKit には `nil` を返せる。
- 完了ハンドラはコーディネータ内で 1 回だけ呼ばれるようにガードする。プレゼンタが失敗した場合（ウィンドウなし、プレゼンタなし）も同じ経路で `nil` を返す。
- テスト用にプレゼンタを差し替えられるイニシャライザを用意し、`shared` を使わずに再入・完了 1 回・失敗時 `nil` を単体テストする。
- パネル表示中に親ウィンドウやポップアップが閉じるケースは、OS のシート／モーダル終了に任せる。手動確認で、パネルが残らないことと、次回の添付が busy のままにならないことを確認する（§9）。

### 4.7 ファイル URL の寿命とセキュリティ

- macOS は App Sandbox が無効（`project.yml:18`）。`NSOpenPanel` が返す URL はユーザーの元ファイルを指す。Polyphony はコピーせず、そのまま WebKit に渡す。
  - ユーザーがアップロード前にファイルを移動・削除すると、WebKit の読み込みが失敗し得る。アプリ側で内容を保持・再試行はしない。
  - セキュリティスコープ付きブックマークは作らない。再起動後のアクセス維持もしない。
- iOS は WebKit 既定のファイル選択に任せる。Polyphony はファイル URL を受け取らない。
- Polyphony は選択された URL を WebKit の完了ハンドラに渡すだけで、永続化しない。ファイルの内容をアプリが読む・変換する・ログに出すことはしない。
- `completionHandler` には `[URL]?` を渡す。キャンセル・失敗は `nil`、成功は 1 件以上の URL 配列とする。空配列は成功として扱わない。

### 4.8 ログ

`Logger(subsystem: "net.wizard-limit.polyphony", category: "filepanel")` を追加する。

- 記録する（macOS の独自実装のみ）：
  - `filepanel_open platform=macos surface=account|browser|popup multiple=true|false directories=true|false`
  - `filepanel_complete count=N kind=files|directories`
  - `filepanel_cancel`
  - `filepanel_fail reason=no_window|no_presenter`
  - `filepanel_busy`
- iOS は WebKit 既定のため、Polyphony の `filepanel` ログは出ない。
- 記録しない：ファイル名、パス、拡張子、UTI、ファイル内容、URL、Cookie、認証情報。
- 件数と種別（ファイル／ディレクトリ）までに留める。ホスト名も必須ではないため、ファイル選択ログには出さない。
- 既存の navigation / download / popup ログの形式に合わせ、`privacy: .public` は件数・bool・理由などの非機密値だけに使う。

## 5. 仕様変更（docs/SPEC.md）

実装と同時に次を更新する。実装後の SPEC は v0.31 とする。

1. **ヘッダ**：更新日と版を v0.31 にし、状態を M7 完了（手動確認の一部はユーザー確認待ち）にする。
2. **§2.1 やること**：Muse のチャット入力欄などの `<input type="file">` から、macOS は `NSOpenPanel` でファイルを選択できることを追加する。iOS は WebKit 既定のファイル選択を利用する。
3. **§2.2 やらないこと**：ドラッグ＆ドロップ、カメラ・写真ライブラリ専用 UI、ファイル内容の変換、アップロード進捗・再試行、`accept` による種別フィルタ、iOS の独自ファイル選択実装を追加する。
4. **§4.1 機能一覧**：F-27「チャットの添付（ファイル選択）」を追加する。概要は「macOS のアカウントタブ・ブラウザタブ・ポップアップの `<input type="file">` を NSOpenPanel で選択できる。複数選択・キャンセル・再入を扱う。iOS は WebKit 既定のファイル選択を使う」。
5. **§4.7 ナビゲーションと外部リンク**：macOS のファイル選択はナビゲーションではなく `WKUIDelegate` で処理し、URL を開かないことを追記する。アカウントタブ、ブラウザタブ、ポップアップのすべてで同じ挙動にすることを明記する。
6. **§4.14 ファイル選択（新設）**：§4.1〜§4.8 の内容を仕様として記載する。
   - macOS の `runOpenPanelWith` 実装、複数選択・ディレクトリ要求の反映、キャンセル時の `nil`。
   - macOS の `NSOpenPanel` シート、親ウィンドウのフォールバック、`allowsDirectories` の扱い。
   - iOS は WebKit 既定のファイル選択を使い、Polyphony は独自実装を追加しないこと。
   - パネル表示中の再入は 1 つに制限し、2 つ目はキャンセル扱い。
   - ファイル URL の寿命（macOS は元ファイル）、内容を読まないこと、永続化しないこと。
   - `accept` をパネルで強制できないこと、選択後の受け入れは WebKit / Muse に委ねること。
   - ログの方針（件数・種別まで、名前・パス・内容は出さない）。
7. **§5.1 メインウィンドウ**：添付ボタンで OS 標準のファイル選択パネルが開き、アプリ独自のファイル選択画面は持たないことを追記する。
8. **§6.2 出力とログ**：macOS のファイル選択について、open / cancel / failure / busy を件数・種別まで記録することを追記する。
9. **§10 受け入れ条件**：AC-46〜AC-50 を追加する（§7）。
10. **§12 iOS 版**：iOS は WebKit 既定のファイル選択をそのまま使い、Polyphony 独自の `runOpenPanelWith` を実装しないことを追記する。現在の添付操作の挙動を変えない。
11. **§13 変更履歴**：v0.31 の行を追加する。日付は実装日とする。

## 6. 実装単位

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M7-1 | 共通ロジックと macOS 対応 | `FileOpenPanelRequest`、`FileOpenPanelPolicy`、`FileOpenPanelCoordinator`、`MacFileOpenPanelPresenter` を追加し、`WebViewModel` に `runOpenPanelWith` を実装する。macOS の build / test が通り、パネル設定・再入・完了 1 回の単体テストが成功する。実際の添付操作はユーザー確認待ち。`M7-1: ファイル選択パネルの基盤とmacOS対応` でコミットする |
| M7-2 | ポップアップ追加（macOS）と iOS 既定動作の確認 | `PopupWebSession` に macOS 限定の `runOpenPanelWith` を実装する。macOS の build / test と iOS のビルドが通る。iOS は独自実装を追加せず、既定のファイル選択で添付できることをユーザーに確認してもらう。`M7-2: ポップアップのファイル選択とiOS既定動作の確認` でコミットする |
| M7-3 | SPEC 確定・回帰・手動確認 | §5 の SPEC 更新、AC-46〜AC-50 の整理、`docs/MEASURE-M7.md` の作成、既存テストの回帰確認、手動確認チェックリストの実施と記録を行う。macOS の build / test と iOS のビルドが通り、未確認項目を報告に明記する。`M7-3: ファイル選択の仕様と回帰確認` でコミットする |

M7-1 では `WebViewModel` の `runOpenPanelWith` を `#if os(macOS)` で囲み、iOS には実装しない。`FileOpenPanelCoordinator.shared` も macOS でのみ生成する。これにより、iOS の WebKit 既定のファイル選択を上書きしない。M7-2 では macOS のポップアップに同じ処理を追加し、iOS は既定動作の確認だけを行う。

各段階の確認方法：

- M7-1：macOS の build / test と新規単体テスト。実際の添付はユーザーに macOS で確認してもらう。
- M7-2：macOS の build / test、iOS のビルド。iOS は既定のファイル選択で添付できることをユーザーに確認してもらう（Polyphony 側の変更がないことの確認）。
- M7-3：macOS の build / test、iOS のビルド、全既存テストの回帰。手動確認の結果を `docs/MEASURE-M7.md` に記録し、未確認項目を明記する。

進め方：

1. 共通の値型・ポリシー・再入コーディネータと単体テスト
2. macOS プレゼンタ、`WebViewModel` の `runOpenPanelWith`、アカウントタブ・ブラウザタブでの確認
3. `PopupWebSession` の `runOpenPanelWith`（macOS のみ）、ログ、再入の確認
4. iOS のビルドと、既定のファイル選択が維持されていることの確認
5. SPEC 更新、MEASURE 作成、回帰テスト、手動確認
6. build / test、差分確認、コミット

## 7. 受け入れ条件

- **AC-46** macOS の Muse アカウントタブで添付ボタンを押すと、親ウィンドウに対する `NSOpenPanel` のシートが開く。`allowsMultipleSelection` と `allowsDirectories` が `WKOpenPanelParameters` に従う。キャンセルすると添付されず、パネルが残らない。1 件または複数件を選ぶと Muse の添付として扱われ、送信できる。実操作はユーザー確認待ち。
- **AC-47** iOS の Muse アカウントタブでは、従来どおり WebKit 既定のファイル選択で添付できる。Polyphony は iOS に独自の `runOpenPanelWith` を実装せず、添付操作の挙動を変えない。実機操作はユーザー確認待ち。
- **AC-48** macOS でパネル表示中に二重クリックや別画面からの要求があっても、パネルは 1 つだけ開く。2 つ目の要求はキャンセルとして扱われ、完了ハンドラは各要求につき 1 回だけ呼ばれる。親ウィンドウ／プレゼンタが取得できない場合は、パネルを出さずに `nil` を返し、失敗をログに残す。
- **AC-49** macOS のブラウザタブとアカウントタブのポップアップでも、同じ添付操作が動く。既存の `window.open`、ポップアップの表示・閉じる、ナビゲーション、ダウンロード、最終 URL 保存の挙動は変わらない。既存テストがすべて成功する。
- **AC-50** ファイル選択のログには、open / cancel / failure / busy と、件数・種別（ファイル／ディレクトリ）だけが記録される。ファイル名、パス、拡張子、内容、URL、Cookie、認証情報は記録されない。アプリがファイル内容を読み取ったり変換したりしない。

## 8. テスト

### 8.1 単体テスト

- `FileOpenPanelPolicyTests`
  - `allowsMultipleSelection` の true / false が macOS の設定に反映されること。
  - `allowsDirectories == false` のとき、macOS は `canChooseFiles = true`、`canChooseDirectories = false` になること。
  - `allowsDirectories == true` のとき、macOS は `canChooseDirectories = true`、`canChooseFiles = false` になること。
  - 既定値（複数選択なし、ディレクトリなし）が安全側になること。
- `FileOpenPanelCoordinatorTests`
  - 1 回目の要求でプレゼンタが 1 回呼ばれ、完了時に URL 配列が返ること。
  - 表示中に 2 回目の要求をすると、プレゼンタを呼ばず、2 回目に `nil` が返ること。
  - 1 回目の完了後に 3 回目の要求を受け付けられること（busy が解除される）。
  - プレゼンタが失敗を通知した場合、完了ハンドラが `nil` で 1 回だけ呼ばれること。
  - キャンセル時に `nil` が返り、busy が解除されること。
- `PopupWebSessionTests`（M7-2 で追加）
  - 既存の close / 子ポップアップ / データストアのテストが壊れないこと。`runOpenPanelWith` の入口は薄い委譲のため、`WKOpenPanelParameters` を直接組み立てるテストは行わない（公開イニシャライザがない）。
- 既存テスト（`URLPolicyTests`、`PopupNavigationPolicyTests`、`PopupWebSessionTests`、`WebViewModelPopupTests`、`AccountSessionStoreTests` 等）を変更せず、すべて通ること。

### 8.2 ビルド

- macOS：
  - `xcodegen generate && xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
- iOS：
  - `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`

### 8.3 手動確認（ユーザー確認待ち）

Muse の実アカウントと実ファイルが必要なため、自動では再現できない。次をユーザーに確認してもらう。

1. macOS：Muse アカウントタブの添付ボタンで `NSOpenPanel` が開き、1 件選んで添付・送信できること。
2. macOS：複数ファイルを選択でき、すべて添付されること。
3. macOS：キャンセルで何も添付されず、再度添付ボタンを押せること。
4. macOS：パネルを開いたまま二重クリックしても、パネルが 1 つだけであること。
5. macOS：パネルを閉じた後に別のアカウントタブへ切り替え、そのタブの添付ボタンが動くこと（別タブ）。
6. macOS：ブラウザタブのファイル入力でも同じパネルが開くこと。
7. macOS：ポップアップ（コネクタ接続など）のファイル入力でも同じパネルが開くこと。
8. iOS：Muse アカウントタブの添付ボタンで、従来どおり WebKit 既定のファイル選択が開き、1 件／複数件を添付できること（M7 の変更で壊れていないこと）。
9. iOS：キャンセルで何も添付されず、再度押せること。
10. iOS：別のアカウントタブ、ブラウザタブ、ポップアップのファイル入力でも、従来どおりファイル選択が開くこと。
11. macOS：添付後にファイルを移動・削除した場合の失敗が、アプリのクラッシュにならないこと（必要なら）。
12. macOS：ログにファイル名・パス・内容が出ていないこと。

「パネルが開く」「選択できる」はユーザー確認待ちとし、確認できるまでは完了扱いにしない。

## 9. リスクと対応

| リスク | 影響 | 対応 |
| --- | --- | --- |
| `accept` をパネルに反映できない | 許可されない種別を選べてしまい、選択後に添付が失敗する | `WKOpenPanelParameters` が `accept` を公開しないため、パネルでは制限しない。Muse / WebKit の受け入れ判定に委ね、失敗してもクラッシュしないようにする。仕様に明記する |
| iOS に独自の `runOpenPanelWith` を追加して既定動作を上書きする | 現在動いている添付が壊れる | iOS には実装せず、`#if os(macOS)` で囲む。iOS のビルドと、既定のファイル選択が維持されていることを確認する |
| 選択後にファイルを移動・削除する | アップロードが失敗する | ファイル内容を保持しない。失敗は WebKit / Muse 側のエラーとして扱い、アプリはクラッシュしない |
| パネルの再入で完了ハンドラが二重に呼ばれる、または busy が残る | WebKit のアップロードが停止する、次回の添付ができない | コーディネータで表示中を管理し、完了を 1 回にガードする。失敗・キャンセルでも必ず解除する。二重クリックを手動確認する |
| 親ウィンドウ／プレゼンタが取得できない | パネルが出ず、無反応に見える | `filepanel_fail reason=no_window|no_presenter` をログに残し、`nil` で完了する。クラッシュしない |
| ポップアップ・ブラウザタブに実装したことで既存の UI デリゲートが変わる | ポップアップやブラウザの挙動が変わる | 追加するのは `runOpenPanelWith` だけで、`createWebViewWith` / `webViewDidClose` は変更しない。既存テストと手動確認で回帰を確認する |
| パネル表示中に親ウィンドウやポップアップを閉じる | シート／モーダルが残る、busy が解除されない | OS のシート終了に任せる。手動確認で、残らないことと次回の添付ができることを確認する。問題があれば M7-3 で修正する |
| macOS の App Sandbox を将来有効にする | `NSOpenPanel` の URL を後から読めない | 現状は Sandbox 無効（`project.yml:18`）。有効化する場合は security-scoped bookmark の設計を別途行う |
| Swift 6 の並行性で完了ハンドラが MainActor 外から呼ばれる | UI 更新のクラッシュ、コンパイル警告 | コーディネータとプレゼンタを `@MainActor` にし、完了ハンドラも MainActor で呼ぶ。ビルドで警告を確認する |

## 10. 代替案

- **JavaScript で `<input type="file">` を置き換える／クリックを横取りする**：WebKit のファイル選択は `WKUIDelegate` が担うため、JS シムではパネルを出せない。採用しない。
- **`NSOpenPanel.runModal` を使う**：実装は簡単だが、アプリ全体をブロックし、親ウィンドウとの関係も不明確になる。シート表示を採用する。
- **iOS にも独自の `runOpenPanelWith` を実装する**：現在は WebKit 既定で添付が動いており、上書きすると壊す可能性がある。M7 では採用しない。
- **アカウントタブだけ対応する**：最小変更だが、ブラウザタブとポップアップで同じ無反応が残る。ブラウザタブは追加コストがなく、ポップアップも薄い委譲で済むため、macOS の 3 画面を対象にする。
- **ポップアップだけ別実装にする**：コードが重複し、ログや再入の挙動がずれる。共有コーディネータに委譲する。
- **独自のファイル選択 UI を作る**：OS 標準のパネル／ピッカーで要件を満たせる。アクセス権・sandbox・一時ファイルの扱いを自前で持つ必要があり、採用しない。
- **ドラッグ＆ドロップで代替する**：添付ボタンの無反応は直らない。非スコープとする。

## 11. ユーザー判断が必要な点

1. **対象画面**
   - 選択肢：アカウントタブ + ブラウザタブ + ポップアップ（推奨）／アカウントタブのみ。
   - 推奨理由：ブラウザタブは `WebViewModel` 共有のため追加コストがなく、ポップアップも同じコーディネータへの委譲で済む。3 画面を揃えることで、同じ無反応が別画面で再発しない。
2. **再入の単位**
   - 選択肢：アプリ全体で 1 パネル（推奨）／ウィンドウ・WebView ごとに 1 パネル。
   - 推奨理由：macOS のシートは親ウィンドウをブロックするため、同時に複数開く操作経路がほぼない。アプリ全体で 1 つにすると、二重クリックやプログラム要求でも状態が一意になる。
3. **`accept` の扱い**
   - 選択肢：パネルでは制限しない（実質上の唯一の選択肢）／選択後に独自に拡張子を検査する。
   - 推奨理由：`WKOpenPanelParameters` は `accept` を公開しない。独自検査は Muse の受け入れ仕様と二重管理になり、正当なファイルを拒否するリスクがある。パネルでは制限せず、WebKit / Muse に委ねる。

## 12. 報告時に確認する項目

- プランの完了条件のうち満たしたもの／未確認のもの
- macOS の build / test の結果とテスト件数
- iOS のビルド結果
- AC-46〜AC-50 のうち、コード・単体テストで確認できたものと、実機・GUI 操作が必要なためユーザー確認待ちのもの
- macOS のパネル設定（複数選択・ディレクトリ）、キャンセル、再入、完了 1 回の結果
- ファイル名・パス・内容がログに出ていないこと
- ブラウザタブ・ポップアップ・既存機能の回帰確認
- コミットハッシュ
