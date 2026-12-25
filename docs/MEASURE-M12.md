# M12 実測メモ：Polyphony

- 計測日：2026-12-25
- 対象：`m12` ブランチ（M12-1 コミット `511c141`、M12-2 完了時点。M12-3 は承認済み・未着手）
- 環境：macOS 27.3.1（26C91）、Xcode 27.3（27C47）、Swift 6.4.4 / SwiftUI + WKWebView。iOS は `generic/platform=iOS` のビルドで確認し、iPhone 実機の確認は行っていない。個人パス・ホスト名・共有名は書かない
- ビルド・テスト：
  - macOS: `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build` → `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
  - iOS: `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" -derivedDataPath .build/ios CODE_SIGNING_ALLOWED=NO build`
- 数値：実測値のみを書く。未確認の項目は「未確認」と明記し、実施済みとして扱わない。

## 1. 結果の要約

| 項目 | 結果 |
| --- | --- |
| macOS build（M12-2 再実行） | 成功 |
| macOS 単体テスト（M12-2 再実行） | 200 件 / 0 失敗（既存 193 ＋ 更新 7） |
| iOS build（M12-2 再実行） | 成功（`CODE_SIGNING_ALLOWED=NO`） |
| 更新した単体テスト | `MediaCapturePolicyTests` 7 件（既存 193 件は変更なし） |
| M12-1 コミット | `511c141` `M12-1: マイク許可の判定を .grant に変更する` |
| M12-2 の変更 | `docs/SPEC.md` v0.37、`docs/MEASURE-M12.md`、`docs/PLAN-M12.md`（M12-2 結果・M12-3 承認済み・未着手） |
| 生成 Info.plist（macOS / iOS） | 両方に `NSMicrophoneUsageDescription` = 「Muse の音声通話でマイクを使用します。」を確認 |
| 正しく ad-hoc 署名した `.build` Debug ビルドの実機確認 | 初回ダイアログ 1 回・許可後通話成功・再起動後なし・タブ切替なしをユーザー確認済み（2026-12-25） |
| 署名なし `/Applications` 版の実測 | 1 回の要求でダイアログ 2 回・再起動後の許可維持なし（2026-12-25） |
| 署名修正後の Release 版 | 未確認（M12-3 未実施） |
| iPhone 実機の `.grant` 変更後 | 未確認 |
| 拒否時・設定変更後の再試行・用途説明文言 | 未確認 |
| ブラウザタブ・ポップアップ・第三者 iframe の非影響 | 未確認 |
| 二重プロンプトの根本原因の完全確定 | 未確認（署名不備が最有力） |

## 2. 調査・切り分け

### 2.1 現象

macOS 版で Muse のタブを切り替えるたびに、マイク許可の確認ダイアログが表示される（ユーザー報告・2026-12-24）。M11 では許可対象の要求に `WKPermissionDecision.prompt` を返しており、`WKUIDelegate` の確認応答として WebKit の確認 UI が繰り返し出ていた。

### 2.2 確認済みの事実

- WebKit の `requestMediaCapturePermissionFor` に対する `.prompt` は WebKit 自身の確認ダイアログ（`NSAlert`）を出し、`.grant` は確認 UI をスキップして `allow(...)` を直接呼ぶ。OS の TCC ダイアログは別レイヤーで残る。
- 1 回の `getUserMedia({audio:true})` に対して、OS の TCC 要求は 2 経路で発生する。
  1. Polyphony（WebKit UI プロセス）からの直接要求：`requestSystemValidation` → `AVCaptureDevice requestAccessForMediaType` → `tccd` のプロンプト。
  2. WebKit GPU プロセスのマイクキャプチャに伴う sandboxd 経由の要求：`com.apple.webkit.microphone` sandbox extension の発行 → sandboxd の承認要求 → `tccd` のプロンプト。
- `.grant` 変更後、M12-1 の正しく ad-hoc 署名された `.build` Debug ビルドでは、初回の通話ボタン押下時に OS ダイアログが 1 回だけ表示され、許可後に通話成功。同じアプリの再起動後とタブ切替ではダイアログが表示されなかった（ユーザー確認・2026-12-25）。
- 一方、`release.sh` が `CODE_SIGNING_ALLOWED=NO` / `CODE_SIGN_IDENTITY=""` / `DEVELOPMENT_TEAM=""` でビルドし `ditto` で配置した署名なしの `/Applications/Polyphony.app` では、同じビルドでも 1 回の要求に対して OS ダイアログが 2 回表示され、再起動後に許可が維持されなかった（実機ログ・ユーザー報告・2026-12-25）。
- 署名修正後の Release ビルド（M12-3）は未実施のため、リリース版での解消は未確認である。根本原因は署名不備が最有力だが、TCC データベースを直接読めず（`unable to open database file`）、正常に署名した Release ビルドとの比較も未実施のため、完全確定ではない。

### 2.3 署名なし `/Applications` 版の実測ログ（2026-12-25）

署名状態（読み取り調査）：

- `/Applications/Polyphony.app` は `release.sh` の署名なし手順で配置された Universal 2 のアプリ。
- `codesign --verify --strict` は `code object is not signed at all` で失敗。
- 実行ファイル（arm64 スライス）は `flags=0x20002(adhoc,linker-signed)`、`Identifier=Polyphony`、`Info.plist=not bound`、`Sealed Resources=none`、`TeamIdentifier=not set`、`CDHash=3e857c31b08ee10246b53388616ded740d14144c`。バンドル署名（`_CodeSignature`）はない。

代表例：PID 32060（09:30:32 起動）の初回要求。

| 時刻（JST） | 実測イベント |
| --- | --- |
| 09:30:38.483 | WebKit がマイク要求を受ける（`requestUserMediaPermissionForFrame`） |
| 09:30:38.521 | WebKit の `processUserMediaPermissionValidRequest` が `action: Prompt`（1 回） |
| 09:30:38.525 | 1 回目の `tccd display_prompt`（msgID=32060.5、Polyphony からの直接要求） |
| 09:30:44.054 | 1 回目の応答 `0x0` |
| 09:30:44.056 | `media_capture surface=account type=microphone decision=allow reason=allowed host=muse.ai`（1 回のみ） |
| 09:30:44.057 | sandboxd が `request approval` → `tcc_send_request_authorization()` |
| 09:30:44.063 | 2 回目の `tccd display_prompt`（msgID=608.2331、accessing=Polyphony PID 32060、requesting=sandboxd PID 608） |
| 09:30:45.187 | 2 回目の応答 `0x0` |
| 09:30:45.189 | WebKit GPU プロセスが `updateSandboxAccess: Adding 1 extensions` / `updateCaptureAccess ... audio=1` |
| 09:30:45.325 | `captureStateChanged` 0→2048 |

同型の 2 回プロンプトを PID 31394・31576・32060・32206 の各初回要求で確認した。`media_capture` の判定ログは 1 回の要求につき 1 回で、delegate が 2 回呼ばれたわけではない。

保存されないことについて：

- 09:31:18 前後の `tccd` ログに、既存レコードの CDHash `e7420b9d...` / `7a3b92f8...` に対する `matchesCodeRequirement` の失敗（`SecStaticCodeCheckValidity` の status `-67050`）が記録されていた。09:27:32 にも別 CDHash `2298c3f5...` の同様の記録があり、実行中アプリの CDHash `3e857c31...` とは一致しない。
- Apple TN3127 では、署名なしコードには Designated Requirement（DR）がなく、ad-hoc 署名の DR はビルド固有の CDHash に固定されるため、macOS がバージョン間の同一性を安定して追跡できないと説明されている。今回の署名なし版はバンドル署名のない linker-signed の実行ファイルであり、この状態と「1 回目の許可が同じ要求の 2 回目に再利用されない」「再起動後に許可が維持されない」という挙動は整合する。
- 推測：TCC の許可レコードを実行中のコードに結び付けられず、同じ要求内でも再度確認が発生し、再起動後は許可が再利用されない。ただし、TCC データベースの直接確認や、署名を修正した Release ビルドでの再現・解消の確認は未実施であり、因果の完全確定には至っていない。

補足：`.build/Build/Products/Debug/Polyphony.app` は M12-1 より前の 2026-12-24 22:49:40 の旧ビルドで、上記ログの起動対象ではない。2026-12-25 のユーザー確認は、M12-1 のソースを正しく ad-hoc 署名した `.build` の Debug ビルドで行われた。

## 3. 実装

### 3.1 M12-1 の変更内容

- `Polyphony/MediaCapturePolicy.swift` の `MediaCaptureOutcome.permissionDecision` を、`.allowed` は `.grant`、`.denied(_)` は `.deny` に変更した。`MediaCapturePolicy.evaluate` の許可条件（surface・種別・https・`muse.ai` 系オリジン）、拒否理由、ログ形式は変更していない。
- `PolyphonyTests/MediaCapturePolicyTests.swift` の期待値テストを `testAllowedRequestsMapToGrantAndDeniedRequestsMapToDeny` に改名し、許可時は `.grant`、全拒否理由（`unsupportedSurface` / `unsupportedType` / `missingOrigin` / `nonHTTPSOrigin` / `notMuseOrigin`）は `.deny` になることを確認した。既存 193 件のテストは変更していない。
- `WebViewModel` と `PopupWebSession` の `requestMediaCapturePermissionFor` は `permissionDecision` を返す既存実装のままで、`decisionHandler` を 1 回だけ呼ぶ。

### 3.2 M12-2 の変更内容

- `docs/SPEC.md` を v0.37 に更新した（F-31、§4.16、§6.2、§9、AC-58〜AC-60、§11.1、§12、§13 変更履歴）。
- `docs/MEASURE-M12.md` を作成した。
- `docs/PLAN-M12.md` を更新し、M12-2 完了、M12-3 承認済み・未着手を明記した。
- M12-3 の `release.sh` 変更、`/Applications` の置き換え、push・PR 作成は行っていない。

## 4. 単体テストで確認済みの項目

### 4.1 `MediaCapturePolicyTests`（7 件）

| 項目 | 確認内容 |
| --- | --- |
| アカウントタブの許可 | `https` の `muse.ai`、大文字の `MUSE.AI`、`www.muse.ai`、`call.www.muse.ai` からのマイク要求を許可 |
| ポップアップの許可 | surface が `popup` の `https` の `muse.ai` 系からのマイク要求を許可 |
| ブラウザタブの拒否 | surface が `browser` のマイク要求を `unsupported_surface` で拒否 |
| カメラの拒否 | `camera`、`cameraAndMicrophone`、`unsupported` を `unsupported_type` で拒否 |
| スキーム・ホストの拒否 | `http` / `wss` を `non_https_origin`、`evilmuse.ai` / `muse.ai.example.com` / `example.com` / `facebook.com` を `not_muse_origin` で拒否 |
| オリジン欠落の拒否 | protocol / host が nil・空・空白のみを `missing_origin`、`about` を `non_https_origin` で拒否 |
| WebKit への回答の対応 | `allowed` → `.grant`、`denied` → `.deny` を確認 |

### 4.2 既存テスト

- 既存 193 件のアサーション・期待値は変更していない。
- 更新した 7 件と合わせて 200 件、0 失敗。

### 4.3 単体テストで確認していないこと

- `WKFrameInfo` を直接生成できないため、delegate メソッドが実際に `decisionHandler` を 1 回だけ呼ぶことは単体テストでは確認していない。コードレビューと実機確認（`media_capture` ログが 1 回、通話成功）で補った。
- TCC ダイアログの表示・許可・拒否の状態遷移は自動テストしていない。

## 5. 自動確認（M12-2 で再実行）

### 5.1 macOS

```text
** BUILD SUCCEEDED **
	 Executed 200 tests, with 0 failures (0 unexpected) in 3.607 (3.648) seconds
** TEST SUCCEEDED **
```

- `MediaCapturePolicyTests` は 7 件すべて成功。
- ビルド・テストの実行日：2026-12-25。

### 5.2 iOS

```text
** BUILD SUCCEEDED **
```

- `CODE_SIGNING_ALLOWED=NO`、`-destination "generic/platform=iOS"`、`-derivedDataPath .build/ios` で実行。
- iOS の単体テストターゲットは設けていないため、テスト件数はない。

### 5.3 生成 Info.plist

`plutil -p` で確認した結果（抜粋）。

macOS（`.build/Build/Products/Debug/Polyphony.app/Contents/Info.plist`）：

```text
  "CFBundleIdentifier" => "net.wizard-limit.polyphony"
  "NSMicrophoneUsageDescription" => "Muse の音声通話でマイクを使用します。"
```

iOS（`.build/ios/Build/Products/Debug-iphoneos/Polyphony.app/Info.plist`）：

```text
  "CFBundleIdentifier" => "net.wizard-limit.polyphony.ios"
  "NSMicrophoneUsageDescription" => "Muse の音声通話でマイクを使用します。"
```

## 6. 手動確認の結果

確認済みと未確認を区別する。実施していない項目を実施済みにしない。

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| 正しく ad-hoc 署名した `.build` Debug ビルドで、初回の通話ボタン押下時に OS ダイアログが 1 回だけ表示される | 確認済み | ユーザー（2026-12-25） |
| 許可後に通話できる | 確認済み | ユーザー（2026-12-25） |
| 同じアプリを再起動して再度通話ボタンを押してもダイアログなし（許可維持） | 確認済み | ユーザー（2026-12-25） |
| タブ切替でもダイアログなし | 確認済み | ユーザー（2026-12-25） |
| 署名なし `/Applications` 版で 1 回の要求につき OS ダイアログが 2 回表示される | 確認済み（実機ログ・ユーザー報告） | 実測（2026-12-25） |
| 署名なし `/Applications` 版で再起動後に許可が維持されない | 確認済み（実機ログ・ユーザー報告） | 実測（2026-12-25） |
| macOS のダイアログに用途説明「Muse の音声通話でマイクを使用します。」が表示される | 未確認（ダイアログ表示自体は確認済み） | — |
| macOS で権限を拒否したときクラッシュせず Muse のエラー表示にとどまる | 未確認 | — |
| macOS のシステム設定で許可に変えたあと再試行できる | 未確認 | — |
| macOS のブラウザタブでマイクが許可されない | 未確認 | — |
| macOS のポップアップ・第三者 iframe・既存機能（ファイル選択・HTML ダウンロード・タイトル更新・Enter 改行）への非影響 | 未確認 | — |
| 正しく署名されたアプリを再ビルドした際に OS ダイアログが再表示されるか（ad-hoc 署名の CDHash 変化） | 未確認 | — |
| 署名修正後の Release ビルドを `/Applications` に配置した際の挙動 | 未確認（M12-3 未実施） | — |
| iPhone 実機の `.grant` 変更後の権限ダイアログ・通話 | 未確認（M11 時点の `.prompt` では許可ダイアログ表示→許可→通話成功を確認済み 2026-12-24） | — |
| iPhone 実機での拒否時・設定変更後の再試行・用途説明文言 | 未確認 | — |

## 7. AC-58〜60 の状況

| AC | 状態 | 根拠・未確認の理由 |
| --- | --- | --- |
| AC-58（macOS の権限ダイアログと通話） | 一部確認済み | 正しく ad-hoc 署名した `.build` Debug ビルドで初回 1 回・許可後通話成功・再起動後なし・タブ切替なしをユーザー確認済み（2026-12-25）。署名なし `/Applications` 版では 2 回・非永続化を実測（2026-12-25）。署名修正後 Release、拒否時、設定変更後の再試行、用途説明文言、再ビルド後の再許可有無は未確認 |
| AC-59（iPhone 実機） | 一部確認済み | M11 時点の `.prompt` で、iPhone 実機の Muse アカウントタブに権限ダイアログが表示され、許可後に通話できることをユーザー確認済み（2026-12-24）。`.grant` 変更後の iPhone 実機、拒否時のエラー表示・クラッシュなし、設定変更後の再試行、用途説明文言は未確認 |
| AC-60（範囲と回帰） | 一部確認済み | 生成 Info.plist の両方に `NSMicrophoneUsageDescription` があることを `plutil` で確認（macOS は `net.wizard-limit.polyphony`、iOS は `net.wizard-limit.polyphony.ios`）。`MediaCapturePolicyTests` で許可時 `.grant`・拒否時 `.deny` と範囲を確認。既存 193 件＋更新 7 件の計 200 件の単体テスト、macOS build / test、iOS build が成功（2026-12-25 再実行）。実機での拒否時、用途説明文言、ブラウザタブ・ポップアップ・第三者 iframe の非影響、iOS 実機の `.grant` 変更後は未確認 |

## 8. 残課題

- **署名修正後の Release 版（M12-3）**：`release.sh` の署名無効オプションを外し、`project.yml` の ad-hoc 署名に任せる案 a が承認済み（2026-12-25）だが未実施。`/Applications` に配置した Release 版での初回 1 回・再起動後なし・タブ切替なし、および署名検証（Identifier、Info.plist 封入、Sealed Resources、CDHash）は未確認。`/Applications` の置き換えは M12-3 実装・一時ディレクトリ検証後に別途の明示承認が必要。
- **二重プロンプトの根本原因の完全確定**：署名なし版のログ（`-67050`・別 CDHash・2 経路）と正しく署名した Debug ビルドの実機確認から署名不備が最有力だが、TCC データベースの直接確認や正常署名の Release ビルドでの追試はしていない。推測を実測として扱わない。
- **iOS 実機の `.grant` 変更後**：M11 の `.prompt` での確認（2026-12-24）はあるが、`.grant` 変更後の権限ダイアログ・通話・拒否・再試行は未確認。
- **拒否・再試行・文言**：macOS / iOS とも拒否時のエラー表示・クラッシュなし、システム設定で許可に変えたあとの再試行、ダイアログの用途説明文言は未確認。
- **非影響確認**：ブラウザタブ・ポップアップ・第三者 iframe のマイク拒否、ファイル選択・HTML ダウンロード・タイトル更新・Enter 改行などの既存機能への非影響は未確認。
- **再ビルド時の再許可**：正しく署名された ad-hoc アプリでも再ビルドで CDHash が変わる可能性があり、再ビルド後に OS ダイアログが再表示されるかは未確認。Apple Development 証明書による署名は将来の選択肢として保留（Team / provisioning の確認が必要）。
- **`decisionHandler` の呼び出し回数**：単体テストでは確認できないため、コードレビューと実機の `media_capture` ログ 1 回・通話成功で補っている。

## 9. 実行コマンド

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" -derivedDataPath .build/ios CODE_SIGNING_ALLOWED=NO build
plutil -p .build/Build/Products/Debug/Polyphony.app/Contents/Info.plist
plutil -p .build/ios/Build/Products/Debug-iphoneos/Polyphony.app/Info.plist
```
