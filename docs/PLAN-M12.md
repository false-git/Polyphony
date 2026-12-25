# M12 実装プラン：Muse タブ切替でマイクの確認ダイアログが繰り返し出る問題

- 対象 SPEC：`docs/SPEC.md` v0.36（M12-2 で v0.37 に更新予定）
- 前提：M11 完了（`main` = `96f7c12`）。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen
- 作成日：2026-12-24
- 状態：**M12 承認済み（2026-12-24）。M12-1 完了、M12-2 未実施**
- 作業ブランチ：`m12`（`main` = `96f7c12` から作成）
- 関連資料：`docs/SPEC.md`、`docs/PLAN-M11.md`、`docs/MEASURE-M11.md`、`docs/MEASURE-M12.md`（M12-2 で作成）

> このマイルストーンは M12-1（実装とテスト）、M12-2（SPEC・回帰・手動確認）の 2 段階で構成する。各段階の終了時にビルド・テスト・コミットを行い、次の段階へは進まない。

## 1. 背景と調査で確認済みの事実

### 1.1 現象

macOS 版で Muse のタブを切り替えるたびに、マイク許可の確認ダイアログが表示される（ユーザー報告・2026-12-24）。M11 では Muse アカウントタブと Muse アカウントのポップアップの許可対象要求に `WKPermissionDecision.prompt` を返している（`MediaCapturePolicy.permissionDecision`）。

### 1.2 調査結果（確認済み）

- WebKit の実装では、`WKUIDelegate` の `requestMediaCapturePermissionFor` に対する `.prompt` は `promptForGetUserMedia()` を呼び、macOS では `alertForPermission` が WebKit 自身の確認 UI（`NSAlert`）を出す。`.grant` は `allow(...)` を直接呼び、この WebKit の確認 UI をスキップする。OS の TCC ダイアログは別レイヤーで、実際にマイクを開くときに GPU プロセスから `tccd` へ問い合わせられる。
- Polyphony の実装は、許可対象に対して `.prompt` を返す（`Polyphony/MediaCapturePolicy.swift` の `permissionDecision`、`WebViewModel` / `PopupWebSession` の `requestMediaCapturePermissionFor`）。
- `Polyphony/WebView.swift` の `makeNSView` は同一の `WKWebView` を付け替えるだけで、`ContentView` はアクティブなタブのビューだけを表示する。タブ切替で `WKWebView` の再生成やページの再読み込みは起きない。
- キャッシュ済みの Muse JS（読み取り専用調査）では、`getUserMedia` の呼び出しは音声通話・ディクテーション（`vm_noise` / streaming）・音声入力系の開始処理にある。`visibilitychange` / `focus` / `pageshow` から直接 `getUserMedia` を呼ぶ箇所は見つからず、タブ切替時に Muse が直接再実行している証拠は得られていない（minified のため網羅は未確認）。
- WebKit は `.prompt` でユーザーが許可した要求を `m_grantedRequests` に保存し、条件が一致すれば以後 `Grant` を返す。ただし `resetAccess`（メインフレーム文書の変更など）、フレーム ID・オリジンの変化、非ユーザージェスチャ時の期限などで再び `Prompt` になり得る。

### 1.3 実測ログ（2026-12-24、macOS 実機）

読み取りのみで確認した実測値。個人パス・ホスト名・秘密情報は記載しない。

- Polyphony の `media` カテゴリログ（`subsystem == "net.wizard-limit.polyphony" AND category == "media"`）：
  - `22:37:00.142` `media_capture surface=account type=microphone decision=allow reason=allowed host=muse.ai`
  - `22:39:30.964` 同上
  - 確認できた `media_capture` は 2 件。
- WebKit の `com.apple.WebKit:WebRTC` ログ：
  - `processUserMediaPermissionValidRequest ... action: Prompt` が `22:33:13.160`、`22:35:49.298`、`22:37:00.142`、`22:39:30.964` の 4 件。
  - 各 Prompt の 2〜3.5 秒後に `grantRequest`（`22:33:16.701`、`22:35:51.017`、`22:37:01.684`、`22:39:34.017`）。確認 UI でユーザーが許可した時間差と整合する。
  - `22:37:51.240` と `22:38:53.975` は `action: Grant`。
  - `22:36:14`〜`22:36:15` に `didCommitLoadForFrame` が複数フレーム分あり、その直後の `22:37:00.142` に Prompt が再発している。
  - `22:33:13.160` と `22:35:49.298` の Prompt に対応する `media_capture` ログは確認できていない（理由は未確定）。
- 同時刻の `tccd` ログでは `kTCCServiceMicrophone` が `device-microphone is 2`、`auth_value=2 (0x2)`（許可済み）で複数回記録されている。OS の TCC 許可は成立済みの状態で問い合わせが続いている。
- `22:34` に音声通話が動作し、`22:34:10.939` にトラック終了、`captureStateChanged ... watchdog set to 600` を確認。`22:35:51` 以降にマイク入力が再開している形跡がある。

### 1.4 まだ確認できていないこと

- 画面に表示されたダイアログの見た目・文言が WebKit の確認ダイアログか OS の TCC ダイアログか（エージェントは画面を確認できない。ログと実装からは WebKit 確認経路の再入が強く示唆される）。
- どのユーザー操作（タブ切替、通話操作、ページ内遷移、再接続など）が各 `action: Prompt` を引き起こしたか。タブ切替と Prompt 時刻の 1 対 1 対応。
- 22:33 / 22:35 の Prompt に対応する `media_capture` ログが得られなかった理由。
- `.grant` に変更した後の実機挙動（初回 TCC のみか、タブ切替でダイアログが出ないか、ad-hoc 署名の再ビルドで TCC が再確認されるか）。

## 2. ゴール

M12-2 の終了時点で、次が言える状態にする。

- Polyphony は許可対象（Muse アカウントタブ／Muse アカウントのポップアップ、`https` の `muse.ai` 系、マイクのみ）に対して `.grant` を返し、WebKit 自身の確認ダイアログを出さない。拒否対象は従来どおり `.deny` を返す。
- 許可条件は M11 から変更しない。ブラウザタブ、カメラ・カメラ＋マイク、非 HTTPS、`muse.ai` 系以外のホスト、オリジン欠落、第三者 iframe は拒否のまま。
- OS の TCC ダイアログは別レイヤーとして残り、初回や未許可時に OS が判断する。Polyphony は TCC を回避・保存・自動許可しない。
- 既存テスト 193 件は書き換えずに成功し、`MediaCapturePolicyTests` を更新したテストが成功する。macOS build / test と iOS build が成功する。
- `docs/SPEC.md` を v0.37 に更新し、`docs/MEASURE-M12.md` に実測と確認結果を残す。
- 実機でのタブ切替時の再表示有無、初回の OS ダイアログ、ad-hoc 再ビルド時の TCC 挙動はユーザー確認待ちとして明記する。

## 3. スコープ

### 3.1 やること

- M12-1：実装とテスト。
  - `MediaCapturePolicy.permissionDecision` の `.allowed` の戻り値を `.prompt` から `.grant` に変更し、コメントを実態に合わせて更新する。
  - `MediaCapturePolicyTests` の `.prompt` 期待テストを `.grant` 期待に更新し、拒否理由が引き続き `.deny` になることを確認する。
  - `xcodegen generate`、macOS build / test、iOS build を確認する。
  - `M12-1: マイク許可の判定を .grant に変更する` などでコミットする。
- M12-2：SPEC・回帰・手動確認。
  - `docs/SPEC.md` を v0.37 に更新する（§8）。
  - `docs/MEASURE-M12.md` を作成し、実測ログ・ビルド/テスト結果・ユーザー確認結果を記録する。
  - macOS / iOS のビルド、既存テストの回帰確認、生成 Info.plist の再確認を行う。
  - macOS 実機（必要なら iPhone 実機）での手動確認をユーザーに依頼し、結果を記録する。
  - `M12-2: マイク許可の仕様更新と回帰確認` などでコミットする。

### 3.2 やらないこと

- Wave 1 の許可条件（surface / 種別 / スキーム / ホスト）の拡大・変更。ブラウザタブや任意サイトへのマイク許可。
- カメラ権限の追加、`NSMicrophoneUsageDescription` の変更。
- TCC の自動許可、許可状態の保存・強制、OS の権限設定を回避する実装。
- 署名・公証・Hardened Runtime・App Sandbox・entitlements の変更（ad-hoc 署名のまま）。
- Muse の JS / DOM への介入、`getUserMedia` のラップやモック。
- タブ切替の実装変更（`WebView` の再生成やページ再読み込みの抑止など）。既に同一 `WKWebView` を保持している。
- M11 のブランチやコミットの書き換え（rebase / force push を含む）。
- 既存 193 件のテストの書き換え。
- M11 の未確認項目（拒否時の挙動、設定変更後の再試行、用途説明文言、ブラウザタブ非影響など）の解消をこのマイルストーンの完了条件にすること。ただし実機確認の機会があれば結果を記録する。

## 4. 段階（実装単位）

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M12-1 | `.grant` への変更とテスト更新 | `MediaCapturePolicy.permissionDecision` の許可時を `.grant` に変更し、コメントを更新する。`MediaCapturePolicyTests` を更新し、既存 193 件と合わせて全テストが成功する。`xcodegen generate`、macOS build / test、iOS build が成功する。`M12-1: マイク許可の判定を .grant に変更する` でコミットする |
| M12-2 | SPEC・回帰・手動確認 | `docs/SPEC.md` を v0.37 に更新し、`docs/MEASURE-M12.md` を作成する。回帰確認と生成 Info.plist の再確認を行い、macOS / iPhone 実機の確認をユーザーに依頼して結果を記録する。`M12-2: マイク許可の仕様更新と回帰確認` でコミットする |

各段階の確認方法：

- M12-1：macOS の build / test、iOS のビルド。実機確認はユーザーに依頼する。
- M12-2：macOS の build / test、iOS のビルド、生成 Info.plist の確認、手動確認（macOS のタブ切替・初回 OS ダイアログ・再ビルド時 TCC、必要に応じて iPhone 実機）。

## 5. 設計

### 5.1 `.prompt` → `.grant` の変更

- `Polyphony/MediaCapturePolicy.swift` の `MediaCaptureOutcome.permissionDecision` を次のように変える。

  - `.allowed` → `.grant`（現行 `.prompt`）
  - `.denied(_)` → `.deny`（変更なし）

- `MediaCapturePolicy.evaluate` の判定条件・拒否理由・ログ形式は変更しない。
- `WebViewModel` と `PopupWebSession` の `requestMediaCapturePermissionFor` は `permissionDecision` を返すだけなので、原則変更不要。`decisionHandler` を 1 回だけ呼ぶ実装も維持する。
- `media` カテゴリのログ `decision=allow` は「policy が許可対象と判定した」意味のまま変更しない。必要なら SPEC §6.2 で「`allow` は delegate が `.grant` を返すことを示す」と補足する。
- `.grant` により WebKit の確認ダイアログ（`promptForGetUserMedia` → `alertForPermission`）は出ない。OS の TCC ダイアログは残り、初回や未許可時に OS が表示する。
- 変更は macOS / iOS 共通の `MediaCapturePolicy` に及ぶため、iOS も同じく `.grant` になる。iOS 実機の挙動は M12-2 のユーザー確認項目に含める。

### 5.2 既存挙動への影響

- 許可対象の判定範囲は変わらないため、ブラウザタブ・カメラ・非 HTTPS・他ホスト・第三者 iframe は従来どおり拒否される。
- ポップアップ、ファイル選択、ナビゲーション、ダウンロード、タイトル更新、Enter 改行、スクロール抑止の実装は変更しない。
- Muse の DOM や JS には手を入れない。
- タブ切替時の `WKWebView` の付け替え・ページ保持の実装は変更しない。

### 5.3 代替案

- **`.prompt` のまま、Muse JS 側の再要求を抑止する**：Muse の JS は変更対象外であり、minified かつキャッシュ版で再要求の引き金も未確定。採用しない。
- **`.prompt` のまま、WebKit の grant キャッシュを維持するようナビゲーションを制限する**：Muse のページ遷移やフレーム変化を制限することになり、既存機能へ影響する。採用しない。
- **M11 の `media` ログを削除する**：切り分けに有用であり、M11 で恒久ログとして承認済み。維持する。
- **`.grant` に加えて署名を固定し TCC の再確認を避ける**：署名・公証は現行仕様の非スコープ。必要なら別途提案する。

## 6. テスト方針

### 6.1 単体テスト（macOS）

- 既存 193 件のアサーション・期待値は変更しない。
- `PolyphonyTests/MediaCapturePolicyTests.swift`（7 件）を更新する。
  - `testAllowedRequestsMapToPromptAndDeniedRequestsMapToDeny` を `testAllowedRequestsMapToGrantAndDeniedRequestsMapToDeny` に改名し、`MediaCaptureOutcome.allowed.permissionDecision` の期待値を `.grant` にする。
  - 拒否理由（`unsupportedSurface` / `unsupportedType` / `missingOrigin` / `nonHTTPSOrigin` / `notMuseOrigin`）が `.deny` になることを同じテスト内で確認する。
  - 許可条件（surface・オリジン・種別）を確認する既存 6 件はそのまま維持する。
- テスト件数は既存 193 件＋`MediaCapturePolicyTests` 7 件＝計 200 件の見込み。実測値を `docs/MEASURE-M12.md` と SPEC に記録する（件数が変わった場合は実測を正とする）。
- `WKFrameInfo` を直接生成できないため、delegate が `decisionHandler` を 1 回だけ呼ぶことは引き続きコードレビューと実機確認で補う。
- TCC ダイアログの表示・許可・拒否は自動テストしない。

### 6.2 回帰

- 既存テスト 193 件を書き換えずにすべて成功する。
- macOS：
  - `xcodegen generate`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build`
  - `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
- iOS：
  - `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- 生成 Info.plist の確認：
  - macOS / iOS のビルド成果物に `NSMicrophoneUsageDescription` が残っていることを `plutil -p` で再確認する（`project.yml` は変更予定なし）。

### 6.3 手動確認（ユーザー確認待ち）

自動テスト・実機のダイアログ表示・TCC 状態遷移はエージェントから実行できないため、次はユーザー確認項目とする。結果は §10 と `docs/MEASURE-M12.md` に記録する。

- macOS 実機：
  1. マイク権限が未許可の状態で、Muse アカウントタブの通話ボタンを押す。WebKit の origin 表示付き確認ダイアログではなく、OS のマイク権限ダイアログ（用途説明付き）が出ることを確認する。
  2. 許可すると通話を開始でき、音声が送受信できることを確認する。
  3. 通話中・通話終了後に、Muse アカウントタブ間・ブラウザタブとの間でタブを複数回切り替え、確認ダイアログが再表示されないことを確認する。
  4. 再ビルドしたアプリで（ad-hoc 署名の cdhash が変わる可能性がある）、OS のマイク権限ダイアログがどう表示されるか確認する。
  5. 可能なら、マイク権限を拒否した場合の挙動、システム設定で許可に変えたあとの再試行も確認する。
- iPhone 実機（可能なら）：
  1. `.grant` 変更後のビルドで、初回の通話ボタンにより OS のマイク権限ダイアログ（用途説明付き）が出て、許可後に通話できることを確認する。
  2. 拒否時のエラー表示・クラッシュなし、設定変更後の再試行を確認する。
- 既存機能の非影響：ポップアップ、ファイル選択、HTML ダウンロード、タイトル更新、Enter 改行が従来どおり動くことを確認する。
- 確認できない間は未確認として報告し、実施済みにしない。

## 7. 受け入れ条件（SPEC v0.37 に反映予定）

既存の AC は AC-60 まで。新規 AC は追加せず、AC-58〜AC-60 の記述を M12 の内容に合わせて更新する（番号の追加が必要になった場合は M12-2 で相談する）。

- **AC-58（macOS）** Muse アカウントタブで通話ボタンを押すと、初回は OS のマイク権限ダイアログが表示され、許可後に通話できる（既存のユーザー確認済み 2026-12-24 を維持）。`.grant` 変更後、タブ切替で WebKit の確認ダイアログが再表示されないこと、再ビルド時の TCC 挙動はユーザー確認待ち。拒否時・設定変更後の再試行・用途説明文言は未確認。
- **AC-59（iOS）** iPhone 実機の Muse アカウントタブで、通話ボタンによりマイク権限ダイアログが表示され、許可後に通話できる（既存のユーザー確認済み 2026-12-24 を維持）。`.grant` 変更後の実機挙動は未確認。
- **AC-60（範囲と回帰）** 生成された macOS / iOS の Info.plist に `NSMicrophoneUsageDescription` が含まれることを `plutil` で確認した。マイク許可は Muse アカウントタブと Muse アカウントのポップアップの `https` の `muse.ai` 系オリジンからの音声要求に限られ、カメラ・ブラウザタブ・他ホスト・第三者 iframe は拒否されることを `MediaCapturePolicyTests` で確認した。許可時は `.grant`、拒否時は `.deny` を返すことを同テストで確認した。既存 193 件と更新した 7 件の計 200 件の単体テスト、macOS build / test、iOS build が成功した（実測値は M12-2 で記録）。実機での拒否時の挙動、ダイアログの用途説明文言、ブラウザタブ・ポップアップ・第三者 iframe の非影響、タブ切替時の再表示有無は未確認。

## 8. SPEC 更新方針（M12-2）

現状確認：`docs/SPEC.md` は v0.36。機能一覧は F-01〜F-31、節は §4.1〜§4.16、受け入れ条件は AC-01〜AC-60。

M12-2 で次を更新する（版は v0.37）。

- **ヘッダー**：更新日・版を v0.37 にし、状態の確認状況を M12 の内容に合わせる。
- **§4.1 機能一覧（F-31）**：Muse の音声通話マイク権限の概要に、許可対象は WebKit の確認ダイアログを出さず `.grant` を返し、OS の TCC ダイアログに委ねることを追記する。
- **§4.16 Muse の音声通話のマイク権限**：
  - 許可対象の要求への回答を `.prompt` から `.grant` に変更する。`.prompt` で問題があった場合に `.grant` へ切り替えてよいという仮の記述を、`.grant` 採用の確定記述に置き換える。
  - `.prompt` は要求のたびに WebKit の確認ダイアログを出し、OS の TCC とは別レイヤーであること、`.grant` は WebKit の確認 UI をスキップし、OS の TCC ダイアログは残ることを明記する。
  - 許可条件・拒否条件・拒否時 `.deny`・ログ・Polyphony が TCC を回避しない方針は変更しない。
  - 確認状況を更新する（既存の許可済み確認に加え、`.grant` 変更後のタブ切替・初回 TCC・再ビルド時 TCC はユーザー確認待ち）。
- **§6.2 出力とログ**：`media` ログの `decision=allow` が delegate の `.grant` 回答に対応することを必要に応じて補足する。ログ形式・記録項目は変更しない。
- **§9 非機能要件**：セキュリティのマイク権限の行を更新する。許可対象に `.grant` を返して WebKit の確認ダイアログを出さず、OS の TCC ダイアログは残ることを記載し、確認状況（実測ログ、ユーザー確認待ちの項目）を更新する。
- **§10 受け入れ条件**：AC-58〜AC-60 を §7 の方針で更新する。
- **§11.1 決定事項**：マイク権限の行を `.prompt` から `.grant` に更新し、根拠として WebKit 確認ダイアログの再表示と実測ログを記載する。許可範囲・拒否条件が不変であることも明記する。
- **§12 iOS 版（M5）**：共通の `MediaCapturePolicy` により iOS も `.grant` になること、`.grant` 変更後の実機確認状況を追記する。
- **§13 変更履歴**：v0.37 の行を追加する（M12、`.prompt` → `.grant` とその理由、実測ログ、確認状況）。

## 9. リスクと戻し方

### 9.1 リスクと対応

| リスク | 影響 | 対応 |
| --- | --- | --- |
| `.grant` により許可対象の要求が WebKit 確認なしで通る | 許可範囲の誤りがそのままマイク利用につながる | 許可条件は M11 のまま（Muse アカウントタブ／ポップアップ、`https` の `muse.ai` 系、マイクのみ、要求元フレームのオリジン判定）変更しない。拒否理由と境界を既存テストで維持し、拒否は `.deny` のまま確認する |
| ad-hoc 署名（`CODE_SIGN_IDENTITY: "-"`、署名・公証なし）のため、再ビルドで cdhash が変わり TCC の再許可を求められる | ビルドのたびに OS のマイク権限ダイアログが出る可能性 | 仕様どおり署名は変更しない。タブ切替ごとではなくビルド単位の可能性としてユーザー確認項目に含め、実測結果を記録する |
| `.grant` でも初回や権限未許可時に OS の TCC ダイアログが出る／出ない | 期待と異なる体感 | 実機で未許可状態から確認し、表示回数・文言・タイミングを記録する。Polyphony から TCC を操作しない |
| 共有コードの変更で iOS の挙動が変わる | iOS で通話・権限に影響 | iOS build を確認し、可能なら iPhone 実機での確認をユーザーに依頼する。問題があれば実装せず報告する |
| 既存のポップアップ・ファイル選択・ダウンロード・タイトル更新・Enter 改行への回帰 | 既存機能の破損 | 既存 193 件のテスト、macOS / iOS ビルド、手動確認で確認する。`MediaCapturePolicy` 以外の実装は変更しない |
| Muse 側の再要求の引き金が残り、別のダイアログや不具合が出る | 症状の再発 | `.grant` で WebKit 確認 UI は出なくなる想定。実機でタブ切替・通話開始/終了を確認し、残る場合は原因を切り分けて報告する |
| 22:33 / 22:35 の Prompt と `media_capture` ログの対応が未確定のまま | 原因の説明に穴が残る | M12 の変更とは独立した未確定事項として記録し、必要なら追加調査を提案する。推測で修正を重ねない |
| 拒否時の挙動・設定変更後の再試行が未確認のまま | 異常時の UX が不明 | M11 からの未確認項目として維持し、実機確認できた範囲を記録する |

### 9.2 戻し方

- M12-1 のコミットを revert すれば、`MediaCapturePolicy.permissionDecision` が `.prompt` に戻り、テストも元に戻る。データ移行や永続化の変更はない。
- M12-2 のコミットを revert すれば、SPEC と `docs/MEASURE-M12.md` の変更が戻る。
- ユーザー向けの無効化フラグや設定は設けない。
- `main` への直接 push、rebase、force push は行わない。

## 10. 確認事項・ユーザー確認項目

### 10.1 承認済みの確認事項（2026-12-24 承認）

1〜5 は提案どおり承認された。

1. **`.grant` への変更**：許可条件・拒否条件は変えず、許可対象の `WKPermissionDecision` だけを `.prompt` から `.grant` に変更する。WebKit の確認ダイアログは出さず、OS の TCC ダイアログは残る。
2. **段階の分け方**：M12-1（`.grant` 実装とテスト）／M12-2（SPEC・回帰・手動確認）の 2 段階。
3. **テストの扱い**：既存 193 件は変更せず、`MediaCapturePolicyTests` の許可期待値を `.grant` に更新し、拒否が `.deny` のままであることを確認する。
4. **SPEC の版**：v0.37。AC は新設せず AC-58〜AC-60 を更新する。
5. **署名は変更しない**：ad-hoc 署名のまま。再ビルド時の TCC 再確認は実測して記録する。

### 10.2 ユーザー確認項目（未確認のまま残る項目）

- `.grant` 変更後の macOS 実機で、未許可状態の初回通話時に OS の TCC ダイアログが表示されること（WebKit の origin 表示付き確認ダイアログが出ないこと）。
- 許可後に通話でき、Muse アカウントタブ間・ブラウザタブとのタブ切替を複数回行ってもダイアログが再表示されないこと。表示回数の実測。
- ad-hoc 署名の再ビルド後に、OS のマイク権限ダイアログが再表示されるかどうか。
- 拒否時のクラッシュなし・Muse のエラー表示、システム設定で許可に変えたあとの再試行（M11 からの未確認項目）。
- ダイアログに表示される用途説明の文言（M11 からの未確認項目）。
- ブラウザタブ・ポップアップ・第三者 iframe の非影響、既存機能（ファイル選択・HTML ダウンロード・タイトル更新・Enter 改行）の非影響（M11 からの未確認項目）。
- 可能なら iPhone 実機での `.grant` 変更後の権限ダイアログ・通話・拒否・再試行。
- 画面上のダイアログ種別と、どのタブ切替操作が Prompt に対応するか（調査時点では未確認）。

### 10.3 M12-1 / M12-2 の結果

#### M12-1（2026-12-24 完了）

- `Polyphony/MediaCapturePolicy.swift` の `MediaCaptureOutcome.permissionDecision` を、`.allowed` は `.grant`、`.denied` は `.deny` に変更し、コメントを実態に合わせた。`MediaCapturePolicy.evaluate` の許可条件・拒否条件・ログ形式は変更していない。
- `PolyphonyTests/MediaCapturePolicyTests.swift` の期待値テストを `testAllowedRequestsMapToGrantAndDeniedRequestsMapToDeny` に改名し、許可時は `.grant`、全拒否理由（`unsupportedSurface` / `unsupportedType` / `missingOrigin` / `nonHTTPSOrigin` / `notMuseOrigin`）は `.deny` になることを確認した。既存 193 件のテストは変更していない。
- 自動確認：`xcodegen generate` 成功、macOS build 成功、macOS test 200 件 / 0 失敗（既存 193 件＋`MediaCapturePolicyTests` 7 件）、iOS build 成功。
- 生成 Info.plist の確認：macOS アプリと iOS アプリの両方に `NSMicrophoneUsageDescription` = 「Muse の音声通話でマイクを使用します。」が含まれることを `plutil -p` で確認した。
- 実機でのタブ切替時のダイアログ非表示、初回の TCC ダイアログ、ad-hoc 再ビルド時の TCC 挙動は未確認（ユーザー確認待ち）。

#### M12-2（未実施）

- SPEC 更新、`docs/MEASURE-M12.md` 作成、手動確認は M12-2 で行う。

## 11. 報告時に確認する項目

- プランの完了条件のうち満たしたもの／未確認のもの
- 作業ブランチ `m12` とコミットハッシュ（M12-1、M12-2）
- `MediaCapturePolicy.permissionDecision` の変更内容（`.allowed` → `.grant`、`.denied` → `.deny`、許可条件は不変）
- テスト結果（既存 193 件＋更新した `MediaCapturePolicyTests` の実測件数・失敗数）
- macOS build / test、iOS build、生成 Info.plist の確認結果
- `docs/SPEC.md` の更新内容と版（v0.37）、更新した節・AC 番号
- `docs/MEASURE-M12.md` の内容と、実機確認の結果（ユーザー確認待ちの項目を明記）
- 未確認のまま残った事項と、次の段階へ進む前に必要な判断
