# M11 実装プラン：Muse の音声通話ボタンでマイク権限が得られない問題

- 対象 SPEC：`docs/SPEC.md` v0.36（M11-3 で更新済み）
- 前提：M10 完了（`main` = `2d22b3e`）。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen
- 作成日：2026-12-24
- 状態：**完了（M11-1〜M11-3）**（2026-12-24。macOS と iPhone 実機の Muse アカウントタブで、許可ダイアログ表示→許可→通話成功をユーザー確認済み。拒否時・クラッシュなし・設定変更後の再試行・ダイアログの用途説明文言などは未確認）
- 作業ブランチ：`m11`（`main` = `2d22b3e` から作成）
- 関連資料：`docs/SPEC.md`、`docs/PLAN-M10.md`、`docs/MEASURE-M10.md`、`docs/MEASURE-M11.md`

> このマイルストーンは M11-1（実装とテスト）、M11-2（SPEC・回帰・手動確認）の 2 段階で構成する。各段階の終了時にビルド・テスト・コミットを行い、次の段階へは進まない。

## 1. 背景と調査で確認済みの事実

### 1.1 現象

macOS 版・iPhone 版のどちらでも、Muse タブで通話ボタンを押すと、次のエラーが表示されて通話を開始できない（ユーザー報告）。

> 音声通話を開始できませんでした。もう一度実行するか、問題が解決されない場合は技術的な問題として報告してください。

### 1.2 調査結果（確認済み）

- 上記の文言は Muse 側の i18n キー `2gUXS5` の unknown フォールバックであり、Polyphony の文言ではない。
- Muse の JS は音声通話の開始に `getUserMedia({audio:true})` を使う（カメラは要求しない）。
- Polyphony の macOS ターゲット・iOS ターゲットとも、`NSMicrophoneUsageDescription` が Info.plist に無い。
  - `project.yml` は両ターゲットとも `GENERATE_INFOPLIST_FILE: YES` で、`INFOPLIST_KEY_*` にマイク用途の説明を設定していない。
  - リポジトリ内に手書きの Info.plist は無く、Info.plist は `project.yml` の設定から生成される。
- `Polyphony/WebViewModel.swift` の `WKUIDelegate` 拡張には `runOpenPanelWith`（macOS のみ）と `createWebViewWith` はあるが、`webView(_:requestMediaCapturePermissionFor:initiatedByFrame:type:decisionHandler:)` の実装が無い。
- `Polyphony/PopupWebSession.swift` の `WKUIDelegate` 拡張にも同じく `requestMediaCapturePermissionFor` の実装が無い。
- `WebViewModel` は Muse アカウントタブとブラウザタブで共有され、ポップアップは `PopupWebSession` が独自の `WKWebView` と `WKUIDelegate` を持つ。

### 1.3 まだ確認できていないこと

- 実際に Muse の通話ボタンを押したとき、WebKit が `requestMediaCapturePermissionFor` を呼んでいるか（未実装のため既定で拒否されていると推測されるが、ログでは未確認）。
- `NSMicrophoneUsageDescription` が無いことと delegate 未実装のどちらが、どの段階で失敗を引き起こしているか（両方とも修正対象の候補）。
- macOS の TCC・iOS のマイク権限ダイアログの実表示、許可後の実際の通話音声。
- Muse の通話ページ・iframe の正確なオリジン（`muse.ai` とそのサブドメインで足りるか）。

## 2. ゴール

M11-2 の終了時点で、次が言える状態にする。

- macOS・iPhone の Muse アカウントタブで通話ボタンを押すと、初回は OS のマイク権限ダイアログ（用途説明付き）が表示され、許可すると `getUserMedia({audio:true})` が成功して通話を開始できる（実機操作はユーザー確認待ち）。
- 権限を拒否した場合は、Muse 側のエラー表示にとどまり、アプリはクラッシュしない。OS の設定で許可に変えたあと再試行できる（実機操作はユーザー確認待ち）。
- マイク権限は Muse の音声通話に必要な範囲に限定する。カメラは許可しない。Muse の許可対象外オリジン、ブラウザタブ、ポップアップの非 Muse ページには許可しない（スコープは §10 の確認事項に従う）。
- 生成される macOS / iOS の Info.plist に `NSMicrophoneUsageDescription` が含まれる。
- 既存テスト 193 件を書き換えずに成功し、新規テストが成功する。iOS のビルドも成功する。
- SPEC を v0.35 に更新し、`docs/MEASURE-M11.md` に実測と確認結果を残す。

## 3. スコープ

### 3.1 やること

- M11-1：実装とテスト。
  - `project.yml` の macOS / iOS 両ターゲットに `INFOPLIST_KEY_NSMicrophoneUsageDescription` を追加し、`xcodegen generate` で生成される Info.plist に反映する。
  - 音声キャプチャ許可の判定を純粋関数（例：`MediaCapturePolicy`）に切り出し、`WebViewModel` と `PopupWebSession` の `WKUIDelegate` に `requestMediaCapturePermissionFor` を実装する。
  - 判定ロジックの単体テストを追加する。
  - 必要に応じて許可・拒否の最小ログを追加する（§5.4、§10 の確認事項）。
  - macOS の build / test と iOS のビルドを確認する。
- M11-2：SPEC・回帰・手動確認。
  - `docs/SPEC.md` を v0.35 に更新する（§8）。
  - 既存テストの回帰確認、macOS / iOS のビルド確認、生成 Info.plist の確認結果を記録する。
  - macOS・iPhone 実機での権限ダイアログ・通話・拒否時の挙動をユーザーに依頼し、結果を `docs/MEASURE-M11.md` に記録する。

### 3.2 やらないこと

- カメラ権限（`NSCameraUsageDescription`、カメラのキャプチャ許可）。今回の Muse の通話は音声のみ。
- ブラウザタブや任意の Web サイトへのマイク許可（必要なら別途相談）。
- JavaScript の注入・シムによる `getUserMedia` の差し替えや、Muse 側のエラー表示・i18n の変更。
- TCC の自動許可、許可状態の保存・強制、OS の権限設定を回避する実装。
- iOS の `AVAudioSession` 設定や通話音声の再生経路の変更（実機確認で別の問題が出た場合は、実装せず報告して相談する）。
- App Sandbox・Hardened Runtime・entitlement の追加（必要と判明した場合は、原因を確認して別途提案する）。
- マイク以外の用途説明キー（カメラ、写真、連絡先など）の追加。
- ポップアップやファイル選択など既存機能の仕様変更。

## 4. 段階（実装単位）

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M11-1 | Info.plist の用途説明追加、`requestMediaCapturePermissionFor` の実装とテスト | `project.yml` に `INFOPLIST_KEY_NSMicrophoneUsageDescription` を macOS / iOS 両ターゲットへ追加する。`MediaCapturePolicy` と delegate 実装を追加し、単体テストを追加する。既存テスト 193 件と新規テストが成功し、macOS build / test と iOS build が成功する。`M11-1: Muse の音声通話でマイク使用を許可する` でコミットする |
| M11-2 | SPEC・回帰・手動確認 | SPEC を v0.35 に更新し、`docs/MEASURE-M11.md` を作成する。回帰確認と生成 Info.plist の確認を行い、macOS・iPhone 実機の手動確認をユーザーに依頼する。`M11-2: 音声通話のマイク権限の仕様と回帰確認` でコミットする |

各段階の確認方法：

- M11-1：macOS の build / test、iOS のビルド、生成されたアプリの Info.plist の確認。実機での権限ダイアログと通話はユーザーに依頼する。
- M11-2：macOS の build / test、iOS のビルド、手動確認（macOS・iPhone の許可・拒否・設定変更後の再試行、ブラウザタブ・ポップアップの非影響）。

## 5. 設計

### 5.1 Info.plist（`project.yml`）

- macOS ターゲット `Polyphony` と iOS ターゲット `PolyphonyIOS` の両方の `settings.base` に次を追加する（文言は §10 の確認事項）。

  ```yaml
  INFOPLIST_KEY_NSMicrophoneUsageDescription: Muse の音声通話でマイクを使用します。
  ```

- 手書きの Info.plist は追加せず、既存方針どおり `GENERATE_INFOPLIST_FILE: YES` と `INFOPLIST_KEY_*` で生成する。
- `xcodegen generate` でプロジェクトを再生成し、ビルド後の macOS アプリと iOS アプリの Info.plist を `plutil -p` 等で確認し、キーと値が入っていることを M11-1 または M11-2 で記録する。
- macOS は App Sandbox 無効だが、マイク取得には TCC の権限と用途説明が必要。iOS もマイク取得には `NSMicrophoneUsageDescription` が必要。

### 5.2 `requestMediaCapturePermissionFor` の実装

- `WebViewModel` と `PopupWebSession` の `WKUIDelegate` 拡張に、次を実装する。

  `webView(_:requestMediaCapturePermissionFor:initiatedByFrame:type:decisionHandler:)`

- `decisionHandler` はメインアクターから 1 回だけ呼ぶ。許可・拒否のどちらの経路でも必ず呼ぶ。
- 判定は `WebViewModel` / `PopupWebSession` に直接書かず、共有の純粋関数（例：`MediaCapturePolicy`）へ切り出す。入力は「モード／サーフェス」「要求元フレームのオリジン（スキーム・ホスト）」「要求種別」とし、出力は許可判定（とログ用の理由）とする。
- 許可の条件（承認済み）：
  - 対象は Muse アカウントタブ（`mode == .museAccount`）。ブラウザタブ（`mode == .browser`）は拒否する。
  - ポップアップ（`PopupWebSession`）は、Muse アカウントのポップアップで Muse の許可オリジンからの音声要求に限り同じ判定を使う。非 Muse オリジンは拒否する。
  - 要求種別はマイク（音声）のみ許可する。カメラ、カメラ＋マイクは拒否する。
  - 要求元フレームのオリジンは `https` かつ `muse.ai` またはそのサブドメイン（`muse.ai` 完全一致、または `.muse.ai` で終わるホスト）。`http`、他ホスト、オリジンが取れない場合は拒否する。
  - トップページの URL ではなく、`initiatedByFrame` の `securityOrigin`（または同等のフレームオリジン）で判定する。Muse ページ内の第三者 iframe からの要求は通さない。
  - 許可対象の要求には `.prompt` を返し、それ以外は `.deny` を返す（`.prompt` は macOS と iPhone 実機で許可ダイアログ表示→許可→通話成功まで確認済み。拒否時などは未確認）。
- 許可対象でも、最終的な OS のマイク権限（TCC）は OS のダイアログでユーザーが決める。Polyphony は TCC を回避しない。
- `WKUIDelegate` のメソッドがない場合の WebKit 既定動作に依存せず、明示的に許可・拒否を返す。

### 5.3 既存挙動への影響

- `WebViewModel` はアカウントタブとブラウザタブで共有するため、ブラウザタブは policy で明示的に拒否する（現状維持）。
- `PopupWebSession` はアカウントタブのポップアップ用。Muse の通話がポップアップ内で行われる場合に備え、同じ policy で Muse オリジンの音声のみ許可する。
- ファイル選択（`runOpenPanelWith`）、ポップアップ生成（`createWebViewWith`）、ナビゲーション、ダウンロード、タイトル更新の実装は変更しない。
- Muse の DOM や JS には手を入れない。

### 5.4 ログ（承認済み）

- 原因確認と将来の切り分けのため、`os.Logger` の新規カテゴリ `media` を追加し、許可・拒否の判定時に次だけを記録する。
  - 対象（`account` / `browser` / `popup`）、要求種別（`microphone` / `camera` / `cameraAndMicrophone`）、判定（`allow` / `deny`）、拒否理由（`not_muse_origin` / `unsupported_type` / `unsupported_surface` / `missing_origin` など）、要求元ホスト。
- URL 全体、クエリ、フラグメント、Cookie、認証情報、ページ内容、音声データは記録しない。
- 恒久ログにする場合は SPEC §6.2 に追記する。調査目的の一時ログにする場合は M11-2 で削除する。

### 5.5 代替案

- **delegate を実装せず、Info.plist のキー追加だけで様子を見る**：WebKit の既定動作で拒否されたままの可能性が高く、原因の片方しか潰せない。採用しない。
- **`requestMediaCapturePermissionFor` で常に `.grant` / `.prompt` を返す**：任意のページにマイクを許可することになり、ブラウザタブや第三者 iframe まで対象になる。オリジンと種別で制限しない案は採用しない。
- **JS で `getUserMedia` をラップしてダミー音声を返す／エラーを握り潰す**：実際の通話音声が送れず、Muse 側の挙動も変わる。採用しない。
- **カメラも同時に許可する**：Muse の通話は `getUserMedia({audio:true})` であり、不要な権限を増やさない。採用しない。

## 6. テスト方針

### 6.1 単体テスト（macOS）

- `MediaCapturePolicyTests`（新規）で、純粋関数の判定を表形式で確認する。
  - Muse アカウントタブ・`https://muse.ai`・マイク → 許可。
  - `https://<subdomain>.muse.ai`・マイク → 許可（サブドメインの境界：`evilmuse.ai` は拒否）。
  - `http://muse.ai`、他ホスト、`about:blank`、オリジンなし → 拒否。
  - カメラ、カメラ＋マイク → 拒否。
  - ブラウザタブ・Muse オリジンのマイク → 拒否（現状維持）。
  - ポップアップ・Muse オリジンのマイク → 許可、非 Muse オリジン → 拒否。
- delegate の実装そのものは `WKFrameInfo` を直接生成しにくいため、判定ロジックを純粋関数へ寄せてテストする。delegate が 1 回だけ `decisionHandler` を呼ぶことはコードレビューと実機確認で確認する。
- Info.plist は、ビルドしたアプリの Info.plist を `plutil` で確認した結果を `docs/MEASURE-M11.md` に記録する（単体テストで TCC ダイアログは出さない）。
- ログを追加する場合、既存のログ方針（秘密情報を出さない）に反しないことをテストまたはコードレビューで確認する。

### 6.2 回帰

- 既存テスト 193 件を書き換えずにすべて成功する。
- 新規テスト件数を実測し、`docs/MEASURE-M11.md` と SPEC の AC に記録する。
- macOS：
  - `xcodegen generate`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
- iOS：
  - `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- 生成 Info.plist の確認：
  - macOS アプリと iOS アプリのビルド成果物の Info.plist に `NSMicrophoneUsageDescription` があること。

### 6.3 手動確認（ユーザー確認待ち）

自動テスト・TCC ダイアログ・実通話の音声確認はエージェントから実行できないため、次はユーザー確認項目とする。結果は §10.2 に記録する。

- macOS 実機：
  1. マイク権限が未許可の状態で、Muse アカウントタブの通話ボタンを押す。
  2. OS のマイク権限ダイアログに Polyphony の用途説明が表示されることを確認する。
  3. 許可すると通話が開始され、相手側に音声が届くことを確認する。
  4. 拒否した場合に Muse のエラー表示にとどまり、クラッシュしないことを確認する。システム設定で許可に変えたあと、再度通話を開始できることを確認する。
  5. ブラウザタブでマイクを要求するページを開いても、マイクが許可されないことを確認する（可能なら）。
- iPhone 実機：
  1. 初回の通話ボタンで OS のマイク権限ダイアログ（用途説明付き）が出ることを確認する。
  2. 許可で通話開始・音声送受信、拒否でエラー表示・クラッシュなし、設定変更後の再試行を確認する。
- 既存機能の非影響：ポップアップ、ファイル選択、HTML ダウンロード、タイトル更新、Enter 改行が従来どおり動くことを確認する。
- 上記の実機確認ができない間は、未確認として報告する。

## 7. 受け入れ条件（SPEC v0.35 に反映済み）

既存の AC は AC-57 まで。M11-2 で AC-58〜AC-60 を追加した。

- **AC-58（macOS）** Muse アカウントタブの通話ボタンを押すと OS のマイク権限ダイアログが表示され、許可後に通話できることをユーザー確認済み（2026-12-24）。拒否時のクラッシュなし・エラー表示、設定変更後の再試行、ダイアログの用途説明文言は未確認。
- **AC-59（iOS）** iPhone 実機の Muse アカウントタブで、権限ダイアログ表示→許可→通話成功までをユーザー確認済み（2026-12-24）。拒否時のエラー表示・クラッシュなし、設定変更後の再試行、ダイアログの用途説明文言は未確認。
- **AC-60（範囲と回帰）** 生成された macOS / iOS の Info.plist に `NSMicrophoneUsageDescription` が含まれることを `plutil` で確認した。マイク許可は Muse アカウントタブ（および Muse アカウントのポップアップ）の `https` の `muse.ai` 系オリジンからの音声要求に限られ、カメラ・ブラウザタブ・他ホスト・第三者 iframe は拒否されることを `MediaCapturePolicyTests` で確認した。既存 193 件と新規 7 件の計 200 件の単体テスト、macOS build / test、iOS build が成功した。実機での拒否時の挙動とブラウザタブ・ポップアップ・第三者 iframe の非影響は未確認。

## 8. SPEC 更新方針（M11-2）

現状確認：`docs/SPEC.md` は v0.34。機能一覧は F-01〜F-30、節は §4.1〜§4.15、受け入れ条件は AC-01〜AC-57。

M11-2 で次を更新する（版は v0.35）。

- **§4.1 機能一覧**：F-31 を追加する（例：「Muse の音声通話マイク権限」）。概要に、Muse の音声通話で OS のマイク権限を得て `getUserMedia` の音声要求を許可することを記載する。
- **§4.16 新設**（§4.15 の後）：Muse の音声通話とマイク権限の仕様を記載する。
  - 対象は macOS / iOS の Muse アカウントタブ（および Muse アカウントのポップアップ）。
  - `NSMicrophoneUsageDescription` を両ターゲットの Info.plist に含める。
  - `WKUIDelegate` の `requestMediaCapturePermissionFor` で、`https` の `muse.ai` 系オリジンからの音声要求のみ許可し、カメラ・他ホスト・ブラウザタブ・第三者 iframe は拒否する。
  - 許可後も OS の TCC ダイアログでユーザーが決定する。拒否時はクラッシュせず Muse のエラー表示にとどまる。
  - マイク権限を回避・保存・自動許可しない。
- **§6.2 出力とログ**：恒久ログを追加する場合のみ、`media` カテゴリで記録する項目（対象・種別・判定・理由・ホスト）と記録しない情報を追記する。
- **§9 非機能要件**：セキュリティ/互換性の行に、マイク権限の範囲と実機確認待ちの状態を追記する。
- **§10 受け入れ条件**：AC-58〜AC-60 を追加する（§7 の案を基本とする）。
- **§11.1 決定事項**：マイク権限の対象範囲・許可オリジン・カメラ拒否・権限判定の方式を追記する。
- **§12 iOS 版（M5）**：iOS も同じ delegate と `NSMicrophoneUsageDescription` を使うこと、TCC ダイアログの確認はユーザー確認待ちであることを追記する。
- **§13 変更履歴**：v0.35 の行を追加する。

## 9. リスクと戻し方

### 9.1 リスクと対応

| リスク | 影響 | 対応 |
| --- | --- | --- |
| `.prompt` の実機挙動が想定と異なり、ダイアログが出ない／通話が始まらない | 症状が直らない | macOS と iPhone 実機は `.prompt` でダイアログ表示→許可→通話成功までをユーザー確認済み（2026-12-24）。拒否時の挙動は未確認。必要なら許可対象オリジンに限り `.grant` に切り替える（OS の TCC ダイアログは残る）。切り替えた場合は判定理由と結果を記録する |
| 許可対象が広すぎ、他サイトや iframe にマイクを許可する | プライバシー侵害 | `https` の `muse.ai` 系オリジン、音声のみ、Muse アカウントタブ／ポップアップに限定する。トップ URL ではなく要求元フレームのオリジンで判定し、テストで境界を確認する |
| WebKit が delegate を呼ばず、Info.plist だけでは直らない、または delegate だけでは直らない | 原因の取りこぼし | M11-1 で両方を実装し、実機確認でログ（`media` カテゴリ）を確認する。必要なら一時的に詳細ログを追加して切り分ける |
| `NSMicrophoneUsageDescription` の文言が不適切、または iOS の権限ダイアログで表示されない | UX・審査/実機確認への影響 | 文言を §10 で確認し、生成 Info.plist と実機ダイアログの両方で確認する |
| Info.plist が `project.yml` と生成プロジェクトでずれる | ビルドしたアプリにキーが入らない | `xcodegen generate` を実行し、ビルド成果物の Info.plist を `plutil` で確認する。手書き Info.plist は追加しない |
| 既存のポップアップ・ファイル選択・ダウンロード・タイトル更新への回帰 | 既存機能の破損 | 既存 193 件のテスト、macOS / iOS ビルド、手動確認で確認する。delegate の他メソッドは変更しない |
| マイク権限の拒否後に再試行しても改善しない（OS の仕様） | ユーザーが「壊れた」と感じる | 拒否時はクラッシュせず、設定変更で再試行できることを仕様・手動確認に含める。Polyphony から権限を強制変更しない |
| iOS の実機ビルド・署名・インストールができない | 確認不足 | ビルドは `CODE_SIGNING_ALLOWED=NO` で確認し、実機インストールと操作はユーザー確認待ちとして明記する |

### 9.2 戻し方

- M11-1 のコミットを revert すれば、`project.yml` の用途説明キーと delegate 実装・policy・テスト・ログをまとめて外せる。Info.plist は再生成で元に戻る。症状は元の「通話を開始できない」に戻るが、クラッシュはしない。
- SPEC と `docs/MEASURE-M11.md` は M11-2 のコミットに含まれるため、合わせて revert する。
- ユーザー向けの無効化フラグや設定は設けない。
- `main` への直接 push、rebase、force push は行わない。

## 10. 確認事項（2026-12-24 承認済み）

1. **許可する画面の範囲**：Muse アカウントタブと Muse アカウントのポップアップのみ許可し、ブラウザタブは拒否する。
2. **許可するオリジン**：`https` の `muse.ai` とそのサブドメインのみ。既存のアカウント許可ドメイン全体には広げない。
3. **WebKit への回答**：許可対象に `.prompt`、それ以外に `.deny`。実機で `.prompt` が動かない場合は `.grant` に切り替える（OS の TCC ダイアログは別途出る）。
4. **用途説明の文言**：「Muse の音声通話でマイクを使用します。」。
5. **ログ**：`media` カテゴリの最小ログ（対象・種別・判定・理由・ホスト）を恒久追加する。
6. **段階の分け方**：M11-1（実装とテスト）／M11-2（SPEC・回帰・手動確認）の 2 段階。iOS 実機確認はユーザー確認待ちとして M11-2 で記録する。
7. **実機確認の担当**：macOS・iPhone の権限ダイアログ、許可後の実通話、拒否・再試行の確認はユーザーに依頼する。実機で要求元のオリジンも確認する。

### 10.1 M11-1 の結果（2026-12-24）

- `project.yml` の macOS / iOS 両ターゲットに `INFOPLIST_KEY_NSMicrophoneUsageDescription` を追加し、`xcodegen generate` で再生成した。
- `Polyphony/MediaCapturePolicy.swift` に純粋関数と `media` カテゴリの最小ログを追加し、`WebViewModel` と `PopupWebSession` の `WKUIDelegate` に `requestMediaCapturePermissionFor` を実装した。`decisionHandler` は各経路で 1 回だけ呼ぶ。
- 単体テスト：既存 193 件＋新規 7 件（`MediaCapturePolicyTests`）の計 200 件が成功（0 失敗）。
- macOS build / test 成功、iOS build 成功。
- 生成された Info.plist の確認：macOS アプリと iOS アプリの両方に `NSMicrophoneUsageDescription` = 「Muse の音声通話でマイクを使用します。」が含まれることを `plutil -p` で確認した。
- 実機確認の結果と M11-2 の内容は §10.2 に記録する。

### 10.2 M11-2 の結果（2026-12-24）

- `docs/SPEC.md` を v0.35 に更新し、F-31、§4.16、AC-58〜AC-60、§6.2 の `media` ログ、§9 の非機能要件、§11.1 の決定事項、§12 の iOS 記述、§13 の変更履歴を追加した。`docs/MEASURE-M11.md` を作成した。
- 回帰確認：`xcodegen generate`、macOS build 成功、macOS test 200 件 / 0 失敗（既存 193 ＋ 新規 7）、iOS build 成功。生成された macOS / iOS の Info.plist に `NSMicrophoneUsageDescription` = 「Muse の音声通話でマイクを使用します。」が含まれることを `plutil -p` で再確認した。
- 手動確認：macOS と iPhone 実機の Muse アカウントタブで、通話ボタンにより OS のマイク権限ダイアログが表示され、許可後に通話できることをユーザー確認済み（2026-12-24）。iPhone は「許可ダイアログ表示→許可→通話成功」までを確認済み。
- 未確認（ユーザー確認待ち）：macOS・iPhone の拒否時の挙動・クラッシュなし・設定変更後の再試行・ダイアログの用途説明文言、ブラウザタブ非影響、ポップアップ・ファイル選択・HTML ダウンロード・タイトル更新・Enter 改行の実機非影響、実機の要求元オリジンと `media` ログ値。

## 11. 報告時に確認する項目

- プランの完了条件のうち満たしたもの／未確認のもの
- 作業ブランチ `m11` とコミットハッシュ（M11-1、M11-2）
- `project.yml` の変更内容と、生成された macOS / iOS の Info.plist に `NSMicrophoneUsageDescription` が入った確認結果
- `MediaCapturePolicy` の許可・拒否条件と単体テストの結果（既存 193 件＋新規件数）
- macOS build / test、iOS build の結果
- 実機確認の結果（macOS・iPhone の許可・拒否・再試行・通話音声、ユーザー確認待ちの項目を明記）
- SPEC の更新内容と版（v0.35）、追加した F / § / AC 番号
- `docs/MEASURE-M11.md` の内容
- 未確認のまま残った事項と、次の段階へ進む前に必要な判断
