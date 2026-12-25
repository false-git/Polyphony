# M12 実装プラン：Muse タブ切替でマイクの確認ダイアログが繰り返し出る問題

- 対象 SPEC：`docs/SPEC.md` v0.39（配置後の実機確認結果まで反映済み）
- 前提：M11 完了（`main` = `96f7c12`）。macOS 27、Xcode 27、Swift 6 言語モード、XcodeGen
- 作成日：2026-12-24
- 更新日：2026-12-25（M12-3 の `/Applications` 置き換え・署名再確認・ユーザー実機確認まで完了）
- 状態：**M12-1 / M12-2 / M12-3 承認済み（M12-1 / M12-2 は 2026-12-24、M12-3 の追加・実機確認は 2026-12-25）。M12-1 / M12-2 / M12-3 完了（`/Applications` の置き換え・署名再確認・ユーザー実機確認まで完了）**
- 作業ブランチ：`m12`（`main` = `96f7c12` から作成）
- 関連資料：`docs/SPEC.md`、`docs/PLAN-M11.md`、`docs/MEASURE-M11.md`、`docs/MEASURE-M12.md`（M12-2 で作成）

> このマイルストーンは M12-1（実装とテスト）、M12-2（SPEC・回帰・手動確認）、M12-3（リリースビルドの正しい署名）の 3 段階で構成する。各段階の終了時にビルド・テスト・コミットを行い、次の段階へは進まない。M12-3 は追加計画が承認済み（2026-12-25）で、実施後に `/Applications` の置き換えと実機確認まで完了した。

## 1. 背景と調査で確認済みの事実

### 1.1 現象

macOS 版で Muse のタブを切り替えるたびに、マイク許可の確認ダイアログが表示される（ユーザー報告・2026-12-24）。M11 では Muse アカウントタブと Muse アカウントのポップアップの許可対象要求に `WKPermissionDecision.prompt` を返している（`MediaCapturePolicy.permissionDecision`）。

### 1.2 調査結果（確認済み）

- WebKit の実装では、`WKUIDelegate` の `requestMediaCapturePermissionFor` に対する `.prompt` は `promptForGetUserMedia()` を呼び、macOS では `alertForPermission` が WebKit 自身の確認 UI（`NSAlert`）を出す。`.grant` は `allow(...)` を直接呼び、この WebKit の確認 UI をスキップする。OS の TCC ダイアログは別レイヤーで、1 回のキャプチャ要求に対して UI プロセスの直接要求と GPU プロセスの sandbox extension に伴う sandboxd 経由の要求がある（§1.5）。
- M11 時点の Polyphony の実装は、許可対象に対して `.prompt` を返していた（`Polyphony/MediaCapturePolicy.swift` の `permissionDecision`、`WebViewModel` / `PopupWebSession` の `requestMediaCapturePermissionFor`）。M12-1 で `.grant` に変更した。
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

### 1.5 実機確認結果とリリーススクリプトの署名状態（2026-12-25）

**確認済み（ユーザー実機確認）**

- 正しく ad-hoc 署名された `.build` の Debug ビルド（M12-1）で次を確認した。
  - 初回の通話ボタン押下で OS のマイク権限ダイアログが 1 回だけ表示され、許可後に通話成功。
  - 同じアプリを再起動して再度通話ボタンを押してもダイアログは表示されない（許可が維持される）。
  - タブ切替でもダイアログは表示されない。
- 署名修正後の Release ビルド（M12-3）を `/Applications` に配置した後、次を確認した（2026-12-25）。
  - 初回の通話ボタン押下で OS のマイク許可ダイアログが 1 回だけ表示され、許可後に通話できた。
  - 再起動後に再度通話ボタンを押してもダイアログは表示されなかった。
  - タブ切替でもダイアログは表示されなかった。

**確認済み（読み取り調査・実機ログ）**

- 1 回の `getUserMedia` に対して、WebKit の TCC 要求経路は 2 つある。Polyphony（WebKit UI プロセス）の `requestSystemValidation` からの直接要求と、GPU プロセスの `com.apple.webkit.microphone` sandbox extension 発行に伴う sandboxd 経由の要求である。`.grant` は WebKit 自身の確認 UI をスキップするだけで、OS の TCC 要求は残る。
- 署名なしの `/Applications/Polyphony.app`（旧 `release.sh` 手順で配置）では、1 回の要求で OS のダイアログが 2 回表示され、再起動後に許可が維持されなかった（2026-12-25 の実機ログおよびユーザー報告）。
- M12-3 前の `release.sh` は Release ビルドを `CODE_SIGNING_ALLOWED=NO` / `CODE_SIGN_IDENTITY=""` / `DEVELOPMENT_TEAM=""` で行い、`ditto` で `INSTALL_DIR` へ配置する。このためアプリバンドルは codesign されず、`codesign --verify` は失敗し、実行ファイルは linker-signed のみとなる。`project.yml` の macOS 設定は `CODE_SIGN_IDENTITY: "-"` / Manual / team 空であり、通常の Xcode ビルドでは正しい ad-hoc 署名が付く。
- 正しく署名されたアプリでは同じ許可が再利用され 1 回で済み、署名なし版では 2 回・非永続化になった事実は、署名状態の違いと整合する。M12-3 の署名修正後 Release 版を `/Applications` に配置し、配置後の署名検証（`codesign --verify --strict` 成功、`Identifier=net.wizard-limit.polyphony`、adhoc、linker-signed なし）と実機確認でも 1 回・非再表示を確認した（2026-12-25）。

**未確認**

- 正しく署名されたアプリを再ビルドした場合に OS のマイク権限ダイアログが再表示されるか（ad-hoc 署名の CDHash 変化）。
- iOS 実機での `.grant` 変更後の挙動、拒否時・設定変更後の再試行、用途説明の文言、ブラウザタブ等の非影響。
- 二重プロンプトの根本原因の完全確定（署名不備が最有力。TCC データベースの直接確認は未実施）。

## 2. ゴール

M12-2 の終了時点で、次が言える状態にする。

- Polyphony は許可対象（Muse アカウントタブ／Muse アカウントのポップアップ、`https` の `muse.ai` 系、マイクのみ）に対して `.grant` を返し、WebKit 自身の確認ダイアログを出さない。拒否対象は従来どおり `.deny` を返す。
- 許可条件は M11 から変更しない。ブラウザタブ、カメラ・カメラ＋マイク、非 HTTPS、`muse.ai` 系以外のホスト、オリジン欠落、第三者 iframe は拒否のまま。
- OS の TCC ダイアログは別レイヤーとして残り、初回や未許可時に OS が判断する。Polyphony は TCC を回避・保存・自動許可しない。
- 既存テスト 193 件は書き換えずに成功し、`MediaCapturePolicyTests` を更新したテストが成功する。macOS build / test と iOS build が成功する。
- `docs/SPEC.md` を v0.37 に更新し、`docs/MEASURE-M12.md` に実測と確認結果を残す。
- 実機でのタブ切替時の再表示有無、初回の OS ダイアログ、ad-hoc 再ビルド時の TCC 挙動はユーザー確認待ちとして明記する。

M12-3 の終了時点で、次が言える状態にする。

- `release.sh` が Release / Universal 2 を正しく署名したアプリバンドルとして配置する。配置前に署名検証を通過し、Identifier・Info.plist 封入・Sealed Resources・CDHash を確認できる。
- 署名方式は ad-hoc（`-`）のまま維持し、Developer ID 署名・公証・Apple Development 証明書への切り替え・Hardened Runtime・App Sandbox・entitlements は追加しない。
- macOS 実機の `/Applications` 版で、初回の通話時に OS ダイアログが 1 回だけ表示され、許可後に通話でき、再起動後とタブ切替では表示されないことをユーザー確認で確認する。
- `docs/SPEC.md` を v0.38（実装）および v0.39（`/Applications` 配置後の確認結果を反映）に更新し、`docs/MEASURE-M12.md` に署名検証結果と実機確認結果を追記する。

## 3. スコープ

### 3.1 やること

- M12-1：実装とテスト。
  - `MediaCapturePolicy.permissionDecision` の `.allowed` の戻り値を `.prompt` から `.grant` に変更し、コメントを実態に合わせて更新する。
  - `MediaCapturePolicyTests` の `.prompt` 期待テストを `.grant` 期待に更新し、拒否理由が引き続き `.deny` になることを確認する。
  - `xcodegen generate`、macOS build / test、iOS build を確認する。
  - `M12-1: マイク許可の判定を .grant に変更する` などでコミットする。
- M12-2：SPEC・回帰・手動確認。
  - `docs/SPEC.md` を v0.37 に更新する（§8）。
  - `docs/MEASURE-M12.md` を作成し、実測ログ・ビルド/テスト結果・ユーザー確認結果を記録する。2026-12-25 の実機確認（正しく ad-hoc 署名した `.build` の初回 1 回・再起動後なし・タブ切替なし、署名なし `/Applications` 版の 2 回・非永続化）は、確認済みと未確認（iOS 実機、拒否時、設定変更後の再試行、用途説明文言、署名修正後の Release）を区別して記録する。
  - macOS / iOS のビルド、既存テストの回帰確認、生成 Info.plist の再確認を行う。
  - macOS 実機（必要なら iPhone 実機）での手動確認をユーザーに依頼し、結果を記録する。
  - `M12-2: マイク許可の仕様更新と回帰確認` などでコミットする。
- M12-3：リリースビルドの正しい署名（実施済み。`/Applications` の置き換え・署名再確認・実機確認まで完了）。
  - `release.sh` の Release ビルドから署名無効オプション（`CODE_SIGNING_ALLOWED=NO` / `CODE_SIGN_IDENTITY=""` / `DEVELOPMENT_TEAM=""`）を外し、`project.yml` の ad-hoc 署名（`CODE_SIGN_IDENTITY: "-"`）に任せる（§5.4 の案 a）。
  - ビルド後および配置後に署名検証（`codesign --verify`、`codesign -dvvv` の Identifier / Info.plist 封入 / Sealed Resources / CDHash）を追加し、署名が確認できなければ配置せず失敗させる。既存の退避・ロールバック処理は維持する。
  - 一時ディレクトリ（`INSTALL_DIR=/tmp/...`）で Universal 2・署名・退避・ロールバックを確認する。
  - `docs/SPEC.md` を v0.38 に更新し（§5.7 ローカルリリース、§9、§11.1、§13）、`docs/MEASURE-M12.md` に署名検証結果と実機確認結果を追記する。README のローカルリリース節の署名記述も実態に合わせる。
  - `/Applications` への配置（既存アプリの置き換え）は、実装と一時ディレクトリでの検証が終わった後、ユーザーの明示承認を得てから行う。承認後（2026-12-25）に実行し、配置後の署名再確認とユーザー実機確認を記録した。`docs/SPEC.md` は配置後の結果を反映して v0.39 とした。
  - `M12-3: リリースビルドを正しく署名する`、配置後の確認結果の反映コミットで記録する。

### 3.2 やらないこと

- Wave 1 の許可条件（surface / 種別 / スキーム / ホスト）の拡大・変更。ブラウザタブや任意サイトへのマイク許可。
- カメラ権限の追加、`NSMicrophoneUsageDescription` の変更。
- TCC の自動許可、許可状態の保存・強制、OS の権限設定を回避する実装。
- Developer ID 署名・公証、Hardened Runtime・App Sandbox・entitlements の変更、Apple Development 証明書への切り替え。M12-3 は ad-hoc 署名（`-`）の範囲でのみ署名を修正する。
- M12-3 の承認前・実装前・ユーザーの明示承認前に `/Applications` の既存アプリを置き換えること。
- Muse の JS / DOM への介入、`getUserMedia` のラップやモック。
- タブ切替の実装変更（`WebView` の再生成やページ再読み込みの抑止など）。既に同一 `WKWebView` を保持している。
- M11 のブランチやコミットの書き換え（rebase / force push を含む）。
- 既存 193 件のテストの書き換え。
- M11 の未確認項目（拒否時の挙動、設定変更後の再試行、用途説明文言、ブラウザタブ非影響など）の解消をこのマイルストーンの完了条件にすること。ただし実機確認の機会があれば結果を記録する。

## 4. 段階（実装単位）

| ID | 内容 | 完了条件 |
| --- | --- | --- |
| M12-1 | `.grant` への変更とテスト更新 | `MediaCapturePolicy.permissionDecision` の許可時を `.grant` に変更し、コメントを更新する。`MediaCapturePolicyTests` を更新し、既存 193 件と合わせて全テストが成功する。`xcodegen generate`、macOS build / test、iOS build が成功する。`M12-1: マイク許可の判定を .grant に変更する` でコミットする |
| M12-2 | SPEC・回帰・手動確認 | `docs/SPEC.md` を v0.37 に更新し、`docs/MEASURE-M12.md` を作成する。2026-12-25 の実機確認結果を確認済み・未確認に区別して記録する。回帰確認と生成 Info.plist の再確認を行い、macOS / iPhone 実機の確認をユーザーに依頼して結果を記録する。`M12-2: マイク許可の仕様更新と回帰確認` でコミットする |
| M12-3 | リリースビルドの正しい署名 | `release.sh` が署名無効オプションなしで Release / Universal 2 をビルドし、`project.yml` の ad-hoc 署名により正しく署名されたアプリバンドルを配置する。署名検証（`codesign --verify`、`codesign -dvvv` の Identifier / Info.plist 封入 / Sealed Resources / CDHash）を追加し、未署名なら配置しない。`lipo -archs` が `arm64 x86_64` を維持し、既存の退避・ロールバックを維持する。一時ディレクトリで確認後、`docs/SPEC.md` を v0.38 に更新して `docs/MEASURE-M12.md` に実測を追記する。`/Applications` への配置と実機確認はユーザーの明示承認後に行い、結果を v0.39 として反映する（2026-12-25 実施済み）。`M12-3: リリースビルドを正しく署名する`、配置後の確認結果の反映コミットで記録する |

各段階の確認方法：

- M12-1：macOS の build / test、iOS のビルド。実機確認はユーザーに依頼する。
- M12-2：macOS の build / test、iOS のビルド、生成 Info.plist の確認、手動確認（macOS のタブ切替・初回 OS ダイアログ・再ビルド時 TCC、必要に応じて iPhone 実機）。
- M12-3：`release.sh` を一時ディレクトリ向けに実行して署名・Universal 2・退避・ロールバックを確認する。`/Applications` へは承認後に配置し、署名検証と macOS 実機確認を実施する（2026-12-25 実施済み）。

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
- **`.grant` に加えて署名を固定し TCC の再確認を避ける**：M12-3 として `release.sh` の ad-hoc 署名修正を提案する（§5.4）。Developer ID 署名・公証・Hardened Runtime・App Sandbox・Apple Development 証明書への切り替えは非スコープ。

### 5.4 リリースビルドの署名（M12-3）

M12-3 前の `release.sh` は `xcodebuild` に `CODE_SIGNING_ALLOWED=NO` / `CODE_SIGN_IDENTITY=""` / `DEVELOPMENT_TEAM=""` を渡して Release をビルドするため、配置されるアプリバンドルは codesign されず、実行ファイルの linker-signed のみになる。M12-3 ではこの署名無効指定をやめ、バンドルを正しく ad-hoc 署名する（実施済み。§10.3）。

#### 案の比較

| 案 | 内容 | 長所 | 短所・リスク |
| --- | --- | --- | --- |
| **a. Xcode の署名に任せる（推奨）** | `release.sh` の `xcodebuild` から `CODE_SIGNING_ALLOWED=NO` / `CODE_SIGN_IDENTITY=""` / `DEVELOPMENT_TEAM=""` を外し、`project.yml` の `CODE_SIGN_IDENTITY: "-"` / Manual / team 空による ad-hoc 署名で Release バンドルを作らせる | 実機確認済みの `.build` Debug ビルドと同じ署名経路。Xcode が Info.plist・リソース・実行ファイルを一括して署名するため、手動の署名手順や対象パスの管理が不要。将来リソースやネストしたコードが増えても Xcode の署名処理に従う | Release 構成でも `project.yml` の ad-hoc 署名が有効に働くことを M12-3 実装時に実測確認する必要がある。付かない場合は配置せず停止して報告する |
| **b. ビルド後に手動 codesign** | ビルド後に `codesign --force --sign - "$SOURCE_APP"`（または配置後に `TARGET_APP`）で ad-hoc 署名する | `release.sh` 内で署名タイミングを明示できる | Xcode の署名結果を `--force` で上書きする手動工程が増える。Info.plist・リソース・ネスト要素の封入を自前で保証する必要があり、ditto 前後どちらで署名するか、配置後の検証対象管理も増える。実機確認済みの Xcode 署名経路との差が生じる |

**推奨：案 a**。最小変更で、実機確認済みの Debug ビルドと同じ Xcode の ad-hoc 署名経路を使えるため、確実性と保守性の面で優る。`release.sh` にはビルド後（`SOURCE_APP`）と配置後（`TARGET_APP`）の署名検証を追加し、`codesign --verify --strict` が失敗する場合や `codesign -dvvv` で Identifier・Info.plist 封入・Sealed Resources・CDHash が確認できない場合は、既存の失敗処理（配置削除・退避アプリの復元・derivedData 削除）に乗せて配置を完了させない。案 b は案 a が実測で成立しない場合の代替として、実装を止めて報告したうえで判断する。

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

### 6.3 手動確認（ユーザー確認）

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
- 2026-12-25 のユーザー実機確認結果：正しく ad-hoc 署名された `.build` の Debug ビルド（M12-1）で、初回の通話ボタン押下時に OS ダイアログが 1 回だけ表示され、許可後に通話成功。同じアプリの再起動後とタブ切替ではダイアログが表示されなかった。署名なしの `/Applications` 版では 1 回の要求で 2 回表示され、許可が永続化しなかった（実機ログ・ユーザー報告）。これらは確認済みとして `docs/MEASURE-M12.md` に記録する。さらに、署名修正後の Release 版（M12-3）を `/Applications` に配置した後、初回ダイアログ 1 回・許可後通話成功・再起動後なし・タブ切替なしをユーザー確認済み（2026-12-25）。iOS 実機、拒否時、設定変更後の再試行、用途説明文言、再ビルド時の再許可有無は未確認のまま残る。

### 6.4 リリース署名の確認（M12-3）

- `INSTALL_DIR=/tmp/polyphony-release ./release.sh` のように一時ディレクトリへ配置して確認する（確認後、一時ディレクトリは削除する）。
  - ビルドされたアプリと配置されたアプリの両方で `codesign --verify --strict` が成功する。
  - `codesign -dvvv` で `Identifier=net.wizard-limit.polyphony`、Info.plist が封入されている（`not bound` でない）、`Sealed Resources` が存在する、`CDHash` が表示される、`Signature=adhoc` で linker-signed のみではないことを確認する。
  - `lipo -archs` が `arm64 x86_64` の両方を含み、`Contents/Resources/AppIcon.icns` が存在する。
  - 既存アプリがある場合の退避・置換と、失敗時の配置削除・退避アプリの復元が従来どおり動くことを一時ディレクトリで確認する。
- `/Applications` への配置と実機確認（2026-12-25 実施済み）：
  - 実装と一時ディレクトリでの検証後、ユーザーの明示承認を得て `./release.sh` で既存アプリ（署名なし、PID 37264）を終了してから置き換えた（2026-12-25 10:07 頃）。退避先は残っておらず、`.build/release` は削除済み。
  - 配置後に `codesign --verify --strict` が成功し、`codesign -dvvv` で `Identifier=net.wizard-limit.polyphony`、Info.plist 封入、Sealed Resources、CDHash、`Signature=adhoc`、linker-signed なしを確認した。`lipo -archs` は `x86_64 arm64`。
  - 実機で初回の通話ボタン押下時に OS ダイアログが 1 回だけ表示され、許可後に通話でき、再起動後とタブ切替ではダイアログが表示されないことをユーザー確認で確認した（2026-12-25）。旧署名なし版から置き換えた直後の初回に 1 回表示されることを含む実測結果を記録した。

## 7. 受け入れ条件（SPEC に反映済み）

既存の AC は AC-60 まで。新規 AC は追加せず、AC-58〜AC-60 の記述を M12 の内容に合わせて更新する（番号の追加が必要になった場合は M12-2 で相談する）。

- **AC-58（macOS）** Muse アカウントタブで通話ボタンを押すと、初回は OS のマイク権限ダイアログが表示され、許可後に通話できる（既存のユーザー確認済み 2026-12-24 を維持）。`.grant` 変更後、`.build` Debug ビルドおよび署名修正後 Release 版（`/Applications`）で、初回ダイアログ 1 回・許可後通話成功・再起動後なし・タブ切替なしをユーザー確認済み（2026-12-25）。再ビルド時の TCC 挙動、拒否時・設定変更後の再試行・用途説明文言は未確認。
- **AC-59（iOS）** iPhone 実機の Muse アカウントタブで、通話ボタンによりマイク権限ダイアログが表示され、許可後に通話できる（既存のユーザー確認済み 2026-12-24 を維持）。`.grant` 変更後の実機挙動は未確認。
- **AC-60（範囲と回帰）** 生成された macOS / iOS の Info.plist に `NSMicrophoneUsageDescription` が含まれることを `plutil` で確認した。マイク許可は Muse アカウントタブと Muse アカウントのポップアップの `https` の `muse.ai` 系オリジンからの音声要求に限られ、カメラ・ブラウザタブ・他ホスト・第三者 iframe は拒否されることを `MediaCapturePolicyTests` で確認した。許可時は `.grant`、拒否時は `.deny` を返すことを同テストで確認した。既存 193 件と更新した 7 件の計 200 件の単体テスト、macOS build / test、iOS build が成功した（実測値は M12-2 で記録）。タブ切替時の再表示有無は `.build` Debug ビルドと署名修正後 Release 版（`/Applications`）で確認済み（2026-12-25）。実機での拒否時の挙動、ダイアログの用途説明文言、ブラウザタブ・ポップアップ・第三者 iframe の非影響は未確認。

- M12-3 はローカルリリース手順（`release.sh`）の署名修正であり、新規 AC は追加しない。AC-58〜AC-60 は M12-2 の方針のままとする。

## 8. SPEC 更新方針（M12-2 / M12-3）

現状確認：`docs/SPEC.md` は v0.36。機能一覧は F-01〜F-31、節は §4.1〜§4.16、受け入れ条件は AC-01〜AC-60。

M12-2 で次を更新する（版は v0.37）。

- **ヘッダー**：更新日・版を v0.37 にし、状態の確認状況を M12 の内容に合わせる。
- **§4.1 機能一覧（F-31）**：Muse の音声通話マイク権限の概要に、許可対象は WebKit の確認ダイアログを出さず `.grant` を返し、OS の TCC ダイアログに委ねることを追記する。
- **§4.16 Muse の音声通話のマイク権限**：
  - 許可対象の要求への回答を `.prompt` から `.grant` に変更する。`.prompt` で問題があった場合に `.grant` へ切り替えてよいという仮の記述を、`.grant` 採用の確定記述に置き換える。
  - `.prompt` は要求のたびに WebKit の確認ダイアログを出し、OS の TCC とは別レイヤーであること、`.grant` は WebKit の確認 UI をスキップし、OS の TCC ダイアログは残ることを明記する。
  - 許可条件・拒否条件・拒否時 `.deny`・ログ・Polyphony が TCC を回避しない方針は変更しない。
  - 確認状況を更新する。2026-12-25 のユーザー実機確認として、正しく ad-hoc 署名された `.build` の Debug ビルドで初回 1 回・再起動後なし・タブ切替なしを確認済みと記録する。旧 `release.sh` 手順の署名なし版では 2 回表示・非永続化だったことも記録する。署名修正後の Release 版、iOS 実機、拒否時・再試行・用途説明文言は未確認として区別する。
- **§6.2 出力とログ**：`media` ログの `decision=allow` が delegate の `.grant` 回答に対応することを必要に応じて補足する。ログ形式・記録項目は変更しない。
- **§9 非機能要件**：セキュリティのマイク権限の行を更新する。許可対象に `.grant` を返して WebKit の確認ダイアログを出さず、OS の TCC ダイアログは残ることを記載し、確認状況（実測ログ、確認済み・未確認の項目）を更新する。
- **§10 受け入れ条件**：AC-58〜AC-60 を §7 の方針で更新する。
- **§11.1 決定事項**：マイク権限の行を `.prompt` から `.grant` に更新し、根拠として WebKit 確認ダイアログの再表示と実測ログを記載する。許可範囲・拒否条件が不変であることも明記する。
- **§12 iOS 版（M5）**：共通の `MediaCapturePolicy` により iOS も `.grant` になること、`.grant` 変更後の実機確認状況を追記する。
- **§13 変更履歴**：v0.37 の行を追加する（M12、`.prompt` → `.grant` とその理由、実測ログ、確認状況）。

### 8.2 M12-3 の SPEC 更新（v0.38）

M12-2 の後に、M12-3 で次を更新する。

- **§5.7 ローカルリリース**：署名なしの記述を改め、Release / Universal 2 を `project.yml` の ad-hoc 署名（`CODE_SIGN_IDENTITY: "-"`）でビルドし、バンドル署名（Info.plist 封入・Sealed Resources・CDHash）を検証してから `INSTALL_DIR` へ配置する手順に更新する。既存の退避・ロールバック・derivedData 削除は維持する。Developer ID 署名・公証・Hardened Runtime・App Sandbox・entitlements は行わない点は維持する。
- **§9 非機能要件（保守性「ローカルリリース」）**：未署名のアプリを配置、から ad-hoc 署名済みのアプリを配置、に更新する。
- **§11.1 決定事項（サンドボックス）**：署名・公証もしない、を ad-hoc 署名は行い、Developer ID 署名・公証はしない、に更新する。Hardened Runtime なし・App Sandbox なしは維持する。
- **§13 変更履歴**：v0.38 の行を追加する（M12-3、リリースビルドの ad-hoc 署名と検証、二重プロンプト再発防止）。
- **README**：ローカルリリース節の署名記述を実態（ad-hoc 署名、Developer ID・公証なし）に合わせて更新する。
- **配置後の確認結果（v0.39）**：`docs/SPEC.md` を v0.39 に更新し、`/Applications` の Release 版を置き換えた結果（配置後の署名検証成功、ユーザー実機確認で初回 1 回・許可後通話成功・再起動後なし・タブ切替なし）を §4.16 / §9 / AC-58 / §11.1 / §13 に反映する。v0.38 の履歴は変更しない。AC は追加しない。

## 9. リスクと戻し方

### 9.1 リスクと対応

| リスク | 影響 | 対応 |
| --- | --- | --- |
| `.grant` により許可対象の要求が WebKit 確認なしで通る | 許可範囲の誤りがそのままマイク利用につながる | 許可条件は M11 のまま（Muse アカウントタブ／ポップアップ、`https` の `muse.ai` 系、マイクのみ、要求元フレームのオリジン判定）変更しない。拒否理由と境界を既存テストで維持し、拒否は `.deny` のまま確認する |
| ad-hoc 署名のため、再ビルドで cdhash が変わり TCC の再許可を求められる可能性がある | ビルドのたびに OS のマイク権限ダイアログが出る可能性 | M12-3 はリリーススクリプトの署名無効指定を修正して正しく ad-hoc 署名するに留め、署名方式自体は変更しない。ビルド単位の再確認の可能性としてユーザー確認項目に含め、実測結果を記録する |
| `.grant` でも初回や権限未許可時に OS の TCC ダイアログが出る／出ない | 期待と異なる体感 | 実機で未許可状態から確認し、表示回数・文言・タイミングを記録する。Polyphony から TCC を操作しない |
| 共有コードの変更で iOS の挙動が変わる | iOS で通話・権限に影響 | iOS build を確認し、可能なら iPhone 実機での確認をユーザーに依頼する。問題があれば実装せず報告する |
| 既存のポップアップ・ファイル選択・ダウンロード・タイトル更新・Enter 改行への回帰 | 既存機能の破損 | 既存 193 件のテスト、macOS / iOS ビルド、手動確認で確認する。`MediaCapturePolicy` 以外の実装は変更しない |
| Muse 側の再要求の引き金が残り、別のダイアログや不具合が出る | 症状の再発 | `.grant` で WebKit 確認 UI は出なくなる想定。実機でタブ切替・通話開始/終了を確認し、残る場合は原因を切り分けて報告する |
| 22:33 / 22:35 の Prompt と `media_capture` ログの対応が未確定のまま | 原因の説明に穴が残る | M12 の変更とは独立した未確定事項として記録し、必要なら追加調査を提案する。推測で修正を重ねない |
| 拒否時の挙動・設定変更後の再試行が未確認のまま | 異常時の UX が不明 | M11 からの未確認項目として維持し、実機確認できた範囲を記録する |
| M12-3：Release ビルドに ad-hoc 署名が付かず、未署名のまま配置される | 二重プロンプト・TCC 非永続化が再発する | `release.sh` にビルド後・配置後の署名検証を追加し、署名が確認できなければ既存の失敗処理で配置を完了させない。一時ディレクトリで署名を検証してから `/Applications` を置き換える |
| M12-3：`release.sh` の署名変更で既存の退避・ロールバックが壊れる | 配置失敗時に既存アプリが失われる | 退避・配置・失敗時の削除と復元の流れは変更せず、一時ディレクトリで既存アプリあり／なしと失敗時を確認する |
| M12-3：`/Applications` の旧署名なし版から置き換える際、TCC の許可が引き継がれない | 置き換え後の初回に OS ダイアログが 1 回出る可能性がある | 想定内の挙動として実測・記録する。TCC のリセットや自動許可は行わない |
| M12-3：Release 構成で `project.yml` の ad-hoc 署名（案 a）が効かない | 署名修正が成立しない | 実装時に `codesign -dvvv` で確認する。効かない場合は配置せず停止して報告し、案 b（手動 codesign）や設定の扱いを相談する |
| M12-3：従来の「署名は変更しない」方針との差 | ドキュメントと実装の不整合 | 変更は `release.sh` の ad-hoc 署名と署名検証に限定し、Developer ID・公証・Hardened Runtime・App Sandbox・entitlements は変更しない。SPEC・README・PLAN を更新して記録する |

### 9.2 戻し方

- M12-1 のコミットを revert すれば、`MediaCapturePolicy.permissionDecision` が `.prompt` に戻り、テストも元に戻る。データ移行や永続化の変更はない。
- M12-2 のコミットを revert すれば、SPEC と `docs/MEASURE-M12.md` の変更が戻る。
- M12-3 のコミットを revert すれば、`release.sh` は従来の署名なし手順に戻る。失敗時は `release.sh` の既存処理が新しい配置を削除し、退避した `/Applications/Polyphony.app` を戻す。退避先は従来どおり `INSTALL_DIR` 内の隠しファイルで、成功時に削除される。手動で戻す場合も、退避済みアプリを `/Applications` へ戻すだけであり、アカウントデータはバンドル外のため影響しない。
- ユーザー向けの無効化フラグや設定は設けない。
- `main` への直接 push、rebase、force push は行わない。

### 9.3 将来の選択肢（今回は採用しない）

- **Apple Development 証明書による署名**：現在の環境には有効な Apple Development 証明書が 1 件ある。Developer ID ではなく Apple Development でも、証明書と Team に基づく安定した Designated Requirement になり、再ビルド後も TCC の許可が維持される見込みがある。ただし現状の `project.yml` は team 空・Manual で、provisioning profile や Team 設定の扱い、配布先での検証が必要なため、M12-3 では採用しない。ad-hoc 署名では再ビルドごとに CDHash が変わり、再ビルド後に初回 1 回のダイアログが出る可能性が残る。恒久的に再ビルド後の再許可を避けたい場合の候補として、Team / provisioning の確認後に別途提案する。
- **Developer ID 署名・公証**：ローカル利用前提の現行仕様の非スコープ。配布方針を変える場合に別途判断する。

## 10. 確認事項・ユーザー確認項目

### 10.1 承認済みの確認事項（2026-12-24 承認）

1〜5 は提案どおり承認された。

1. **`.grant` への変更**：許可条件・拒否条件は変えず、許可対象の `WKPermissionDecision` だけを `.prompt` から `.grant` に変更する。WebKit の確認ダイアログは出さず、OS の TCC ダイアログは残る。
2. **段階の分け方**：M12-1（`.grant` 実装とテスト）／M12-2（SPEC・回帰・手動確認）の 2 段階（M12-3 追加後は 3 段階）。
3. **テストの扱い**：既存 193 件は変更せず、`MediaCapturePolicyTests` の許可期待値を `.grant` に更新し、拒否が `.deny` のままであることを確認する。
4. **SPEC の版**：M12-2 は v0.37、M12-3 は v0.38。AC は新設せず AC-58〜AC-60 を更新する。
5. **署名は変更しない**：M12-1 時点では ad-hoc 署名のまま。再ビルド時の TCC 再確認は実測して記録する。M12-3 の追加提案により、**リリーススクリプトの署名無効指定をやめて正しく ad-hoc 署名する範囲**でのみ見直す（2026-12-25 承認済み、§10.4）。Developer ID・公証・Hardened Runtime・App Sandbox・Apple Development 証明書への切り替えは行わない。

### 10.2 ユーザー確認の状況（M12 完了時点）

2026-12-25 時点で、次の項目は確認済みとなった。

- 正しく ad-hoc 署名された `.build` の Debug ビルド（M12-1）での初回 OS ダイアログ 1 回・許可後の通話成功・再起動後の非表示・タブ切替時の非表示（ユーザー実機確認）。
- 署名なしの `/Applications` 版での 2 回表示・非永続化（実機ログおよびユーザー報告）。
- 署名修正後の Release 版（M12-3）を `/Applications` へ配置した後での初回 OS ダイアログ 1 回・許可後の通話成功・再起動後の非表示・タブ切替時の非表示（ユーザー実機確認）、および配置後の署名検証成功。

次の項目は未確認のまま残る。

- 正しく署名されたアプリを再ビルドした場合（ad-hoc 署名では CDHash が変わる）に、OS のマイク権限ダイアログが再表示されるかどうか。
- 拒否時のクラッシュなし・Muse のエラー表示、システム設定で許可に変えたあとの再試行（M11 からの未確認項目）。
- ダイアログに表示される用途説明の文言（M11 からの未確認項目）。
- ブラウザタブ・ポップアップ・第三者 iframe の非影響、既存機能（ファイル選択・HTML ダウンロード・タイトル更新・Enter 改行）の非影響（M11 からの未確認項目）。
- 可能なら iPhone 実機での `.grant` 変更後の権限ダイアログ・通話・拒否・再試行。
- 二重プロンプトの根本原因の完全確定（署名不備が最有力。TCC データベースの直接確認は未実施）。

### 10.3 M12-1 / M12-2 / M12-3 の結果

#### M12-1（2026-12-24 完了）

- `Polyphony/MediaCapturePolicy.swift` の `MediaCaptureOutcome.permissionDecision` を、`.allowed` は `.grant`、`.denied` は `.deny` に変更し、コメントを実態に合わせた。`MediaCapturePolicy.evaluate` の許可条件・拒否条件・ログ形式は変更していない。
- `PolyphonyTests/MediaCapturePolicyTests.swift` の期待値テストを `testAllowedRequestsMapToGrantAndDeniedRequestsMapToDeny` に改名し、許可時は `.grant`、全拒否理由（`unsupportedSurface` / `unsupportedType` / `missingOrigin` / `nonHTTPSOrigin` / `notMuseOrigin`）は `.deny` になることを確認した。既存 193 件のテストは変更していない。
- 自動確認：`xcodegen generate` 成功、macOS build 成功、macOS test 200 件 / 0 失敗（既存 193 件＋`MediaCapturePolicyTests` 7 件）、iOS build 成功。
- 生成 Info.plist の確認：macOS アプリと iOS アプリの両方に `NSMicrophoneUsageDescription` = 「Muse の音声通話でマイクを使用します。」が含まれることを `plutil -p` で確認した。
- 実機確認（2026-12-25、ユーザー、正しく ad-hoc 署名された `.build` の Debug ビルド）：初回の通話ボタン押下で OS ダイアログが 1 回だけ表示され、許可後に通話成功。同じアプリを再起動して再度通話ボタンを押してもダイアログなし（許可維持）。タブ切替でもダイアログなし。
- 署名なしの `/Applications` 版（旧 `release.sh` 手順）：2026-12-25 の実機ログで 1 回の要求につき OS ダイアログが 2 回表示され、再起動後の許可維持なし。ユーザー報告とも一致。
- 未確認：署名修正後の Release 版、iOS 実機、拒否時、設定変更後の再試行、用途説明文言。

#### M12-2（2026-12-25 完了）

- `docs/SPEC.md` を v0.37 に更新した（§4.1 F-31、§4.16、§6.2、§9、§10 AC-58〜AC-60、§11.1、§12、§13 変更履歴。v0.36 の履歴は変更していない）。
- `docs/MEASURE-M12.md` を作成し、実測ログ・ビルド/テスト結果・ユーザー確認結果を記録した。
- 回帰確認（2026-12-25 再実行）：`xcodegen generate` 成功、macOS build 成功、macOS test 200 件 / 0 失敗（既存 193 件＋`MediaCapturePolicyTests` 7 件）、iOS build（`CODE_SIGNING_ALLOWED=NO`）成功。
- 生成 Info.plist の再確認：macOS は Bundle ID `net.wizard-limit.polyphony`、iOS は `net.wizard-limit.polyphony.ios` で、両方に `NSMicrophoneUsageDescription` = 「Muse の音声通話でマイクを使用します。」が含まれることを `plutil -p` で確認した。
- ユーザー実機確認（2026-12-25）を確認済みとして記録した。署名修正後の Release 版、iOS 実機の `.grant` 変更後、拒否時・設定変更後の再試行・用途説明文言・ブラウザタブ等の非影響は未確認のまま残る。

#### M12-3（2026-12-25 完了。`/Applications` 置き換え・署名再確認・実機確認まで完了）

- 2026-12-25 に追加計画と案 a（`release.sh` の署名無効オプションを外し、`project.yml` の ad-hoc 署名に任せる）が承認された。
- `release.sh` を案 a で修正した。`xcodebuild` から `CODE_SIGNING_ALLOWED=NO` / `CODE_SIGN_IDENTITY=""` / `DEVELOPMENT_TEAM=""` を外し、`project.yml` の `CODE_SIGN_IDENTITY: "-"` / Manual / team 空による ad-hoc 署名に任せた。
- ビルド後（`SOURCE_APP`）と配置後（`TARGET_APP`）に署名検証を追加した。`codesign --verify --strict` が成功し、`codesign -dvvv` で `Identifier=net.wizard-limit.polyphony`、Info.plist 封入（`Info.plist entries=...`、not bound でない）、`Sealed Resources version=...`、`CDHash=...`、`Signature=adhoc` を確認し、`linker-signed` が含まれる場合は失敗する。検証結果の要点をログに出力する。既存の退避・ロールバック・derivedData 削除は維持した。
- 一時ディレクトリでの検証（`INSTALL_DIR=/tmp/...`）：
  - 成功時：Release / Universal 2 のビルド成功、`lipo -archs` は `x86_64 arm64`、`AppIcon.icns` あり、`codesign --verify --strict` 成功。`codesign -dvvv` は `Identifier=net.wizard-limit.polyphony`、`Info.plist entries=24`、`Sealed Resources version=2 rules=13 files=2`、`CDHash=ccc7086e5734a08b90322bffd1b07d30164286fc`、`Signature=adhoc`、`flags=0x2(adhoc)`（linker-signed ではない）。既存のダミーアプリは退避後に置き換えられ、成功時に退避先は削除された。`.build/release` は削除された。
  - 失敗時：配置後の確認で失敗するよう一時的な `lipo` ラッパーでシミュレーションし、終了コード 1、新しく配置したアプリの削除、退避したダミーアプリの復元（マーカーファイル確認）、退避先なし、`.build/release` 削除を確認した。
  - 一時ディレクトリ検証時点では `/Applications` の既存アプリは未置換（署名なしのまま、mtime も変化なし）。検証用の一時ディレクトリとラッパーは削除した。
- `docs/SPEC.md` を v0.38 に更新し、README のローカルリリース節の署名記述を実態に合わせた。`docs/MEASURE-M12.md` に M12-3 の実測を追記した。
- `/Applications` への置き換え（ユーザーの明示承認後、2026-12-25 10:07 頃）：起動中の旧 `/Applications/Polyphony.app`（署名なし、PID 37264）を終了して `./release.sh` を実行した。Release / Universal 2 のビルド成功（Signing Identity: `Sign to Run Locally`、`codesign --force --sign -`）。ビルド成果物・配置後の検証とも成功（`Identifier=net.wizard-limit.polyphony`、`Info.plist entries=24`、`Sealed Resources version=2 rules=13 files=2`、`CDHash=ccc7086e5734a08b90322bffd1b07d30164286fc`、`Signature=adhoc`）。既存アプリは退避後に置換され、退避先は残っていない。`.build/release` は削除済み。
- 配置後の署名再確認：`codesign --verify --strict` 成功（`valid on disk` / `satisfies its Designated Requirement`）。`Identifier=net.wizard-limit.polyphony`、`Format=app bundle with Mach-O universal (x86_64 arm64)`、`CodeDirectory flags=0x2(adhoc)`、linker-signed なし、`lipo -archs` は `x86_64 arm64`、TeamIdentifier なし。
- ユーザー実機確認（2026-12-25、`/Applications` の Release 版）：初回の通話ボタン押下で OS のマイク許可ダイアログが 1 回だけ表示され、許可後に通話できた。再起動後に再度通話ボタンを押してもダイアログは表示されず、タブ切替でも表示されなかった。ユーザー報告「確認できた」。
- `docs/SPEC.md` を v0.39 に更新し（v0.38 の履歴は不変更、AC 追加なし）、`docs/MEASURE-M12.md` に `/Applications` 配置・署名再確認・ユーザー実機確認の結果を反映した。
- 未確認（M12 完了時点）：再ビルド時の再許可有無、iOS 実機の `.grant` 変更後、拒否時・設定変更後の再試行・ダイアログの用途説明文言・ブラウザタブ等の非影響、二重プロンプトの根本原因の完全確定。

### 10.4 M12-3 の承認・確認事項（2026-12-25 承認・実施済み）

1. **M12-3 の追加**：M12-2 の後に、`release.sh` の署名修正と検証、SPEC v0.38 / v0.39 更新、`docs/MEASURE-M12.md` 追記を 1 段階として追加する（承認済み）。
2. **署名方法**：推奨案 a（`release.sh` の署名無効オプションを外し、`project.yml` の ad-hoc 署名に任せる）を採用する（承認済み）。案 b（手動 `codesign`）は案 a が実測で成立しない場合に相談する。
3. **`/Applications` の置き換え**：実装と一時ディレクトリでの検証は完了した（2026-12-25）。ユーザーの明示承認を得て 2026-12-25 10:07 頃に `./release.sh` で置き換え、退避先は削除された（承認済み・実施済み）。
4. **Apple Development 証明書**：今回の M12-3 では採用しない。再ビルド後も TCC を維持する将来の選択肢として §9.3 に記載し、Team / provisioning の確認後に別途判断する（承認済み）。
5. **SPEC と README**：M12-3 で `docs/SPEC.md` を v0.38 に更新し、配置後の確認結果を v0.39 に反映した。README のローカルリリース節の署名記述を合わせた。AC は追加していない（完了）。
6. **未確認事項**：一時ディレクトリでの署名・Universal 2・退避・ロールバック検証、`/Applications` 置き換え、配置後の署名再確認、ユーザー実機確認（初回 1 回・許可後通話成功・再起動後なし・タブ切替なし）は完了した。再ビルド時の再許可有無、iOS 実機の `.grant` 変更後、拒否時・設定変更後の再試行・用途説明文言・ブラウザタブ等の非影響、二重プロンプトの根本原因の完全確定は未確認。

## 11. 報告時に確認する項目

- プランの完了条件のうち満たしたもの／未確認のもの
- 作業ブランチ `m12` とコミットハッシュ（M12-1、M12-2、M12-3、配置後の確認結果の反映）
- `MediaCapturePolicy.permissionDecision` の変更内容（`.allowed` → `.grant`、`.denied` → `.deny`、許可条件は不変）
- テスト結果（既存 193 件＋更新した `MediaCapturePolicyTests` の実測件数・失敗数）
- macOS build / test、iOS build、生成 Info.plist の確認結果
- `docs/SPEC.md` の更新内容と版（M12-2 は v0.37、M12-3 は v0.38、配置後の確認結果は v0.39）、更新した節・AC 番号
- `docs/MEASURE-M12.md` の内容と、実機確認の結果（確認済みと未確認の項目を明記）
- M12-3：`release.sh` の変更内容、`codesign --verify --strict` / `codesign -dvvv` の実測（Identifier、Info.plist 封入、Sealed Resources、CDHash）、`lipo -archs`（`arm64 x86_64`）、一時ディレクトリでの退避・ロールバック確認、`/Applications` 配置後の署名再確認と実機確認結果
- 未確認のまま残った事項と、次の段階へ進む前に必要な判断
