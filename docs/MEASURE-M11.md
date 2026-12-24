# M11 実測メモ：Polyphony

- 計測日：2026-12-24
- 対象：`m11` ブランチ（M11-1〜M11-3 完了時点）
- 環境：macOS 27.2.1（arm64）、Xcode 27.3（27C47）、Swift 6.4.4 / SwiftUI + WKWebView。iOS は `generic/platform=iOS` のビルドに加え、iPhone 実機の手動確認をユーザーが実施（§6）。個人パス・ホスト名・共有名は書かない
- ビルド・テスト：
  - macOS: `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build` → `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
  - iOS: `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" -derivedDataPath .build/ios CODE_SIGNING_ALLOWED=NO build`
- 数値：実測値のみを書く。未確認の項目は「未確認」と明記し、実施済みとして扱わない。

## 1. 結果の要約

| 項目 | 結果 |
| --- | --- |
| macOS build | 成功 |
| macOS 単体テスト | 200 件 / 0 失敗（既存 193 ＋ 新規 7） |
| iOS build | 成功 |
| 新規単体テスト（M11-1） | 7 件（`MediaCapturePolicyTests`） |
| M11-1 コミット | `93c9e7f` `M11-1: Muse の音声通話でマイク使用を許可する` |
| 生成 Info.plist（macOS / iOS） | 両方に `NSMicrophoneUsageDescription` = 「Muse の音声通話でマイクを使用します。」を確認 |
| macOS の通話ボタン | OS のマイク権限ダイアログが表示され、許可後に通話できることをユーザー確認済み（2026-12-24） |
| macOS の拒否時・設定変更後の再試行 | 未確認 |
| macOS のブラウザタブ非影響 | 未確認 |
| ダイアログの用途説明文言 | 未確認（macOS・iPhone とも。ダイアログ表示自体は確認済み） |
| iPhone 実機での権限ダイアログ・通話 | Muse アカウントタブで権限ダイアログが表示され、許可後に通話できることをユーザー確認済み（2026-12-24） |
| ポップアップ・ファイル選択・HTML ダウンロード・タイトル更新・Enter 改行の非影響 | 未確認 |

## 2. 調査で確認した事実と切り分け

### 2.1 現象

macOS 版・iPhone 版とも、Muse タブで通話ボタンを押すと「音声通話を開始できませんでした。…」と表示され、通話を開始できなかった。

### 2.2 確認済みの事実

- 上記の文言は Muse 側の i18n キー `2gUXS5` の unknown フォールバックで、Polyphony の文言ではない。
- Muse の JS は音声通話に `getUserMedia({audio:true})` を使う（カメラは要求しない）。
- macOS / iOS の両ターゲットとも、`project.yml` の `INFOPLIST_KEY_*` に `NSMicrophoneUsageDescription` が無く、生成 Info.plist にも含まれていなかった。
- `Polyphony/WebViewModel.swift` と `Polyphony/PopupWebSession.swift` の `WKUIDelegate` 拡張に、`requestMediaCapturePermissionFor` が実装されていなかった。

### 2.3 切り分けの状況

- 修正前に、実機で WebKit が `requestMediaCapturePermissionFor` を呼んだか、どのオリジンからの要求かをログで記録していない。そのため「Info.plist の不足」と「delegate 未実装」のどちらが単独で失敗を起こしていたかは分離していない。
- 両方を追加した M11-1 のビルドで、macOS と iPhone 実機の Muse アカウントタブでは権限ダイアログ表示→許可→通話成功をユーザー確認済み（2026-12-24）。
- `media` カテゴリのログは追加したが、実機でのログ値（surface・要求種別・判定・理由・要求元ホスト）は取得していない。
- `.prompt` を返す実装で macOS は動作した。`.grant` への切り替えは行っていない。

## 3. 実装

### 3.1 変更内容

- `project.yml` の macOS / iOS 両ターゲットに `INFOPLIST_KEY_NSMicrophoneUsageDescription: "Muse の音声通話でマイクを使用します。"` を追加した。手書き Info.plist は追加していない。
- `Polyphony/MediaCapturePolicy.swift` を追加した。
  - 純粋関数 `MediaCapturePolicy.evaluate(surface:originProtocol:originHost:kind:)` で判定する。
  - 許可：surface が `account` または `popup`、種別が `microphone`、`originProtocol == "https"`、ホストが `muse.ai` 完全一致または `.muse.ai` で終わる場合。
  - 拒否：`browser`（`unsupported_surface`）、マイク以外（`unsupported_type`）、オリジン欠落（`missing_origin`）、`https` 以外（`non_https_origin`）、`muse.ai` 系以外（`not_muse_origin`）。
  - 許可対象は `.prompt`、拒否は `.deny` を返す。
  - `media` カテゴリの `os.Logger` に、`media_capture surface=... type=... decision=... reason=... host=...` を info で記録する。URL 全体・クエリ・Cookie・認証情報・音声データは記録しない。
- `Polyphony/WebViewModel.swift` と `Polyphony/PopupWebSession.swift` の `WKUIDelegate` 拡張に `webView(_:requestMediaCapturePermissionFor:initiatedByFrame:type:decisionHandler:)` を追加した。
  - `WebViewModel` は `mode` に応じて surface を `account` / `browser` にする。
  - `PopupWebSession` は surface を `popup` にする。
  - どちらも `MediaCapturePolicy.evaluate` の結果をログに記録し、`decisionHandler` を 1 回だけ呼ぶ。
  - 判定は `origin`（`WKSecurityOrigin`）の protocol / host で行い、トップページの URL は使わない。
- 既存のファイル選択・ポップアップ・ナビゲーション・ダウンロード・タイトル更新の実装は変更していない。

### 3.2 既存テストの扱い

- 既存 193 件のアサーション・期待値は変更していない。
- テストの弱体化は行っていない。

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
| WebKit への回答の対応 | `allowed` → `.prompt`、`denied` → `.deny` を確認 |

### 4.2 既存テスト

- 既存 193 件はすべて成功した。
- 新規 7 件と合わせて 200 件、0 失敗。

### 4.3 単体テストで確認していないこと

- `WKFrameInfo` を直接生成できないため、delegate メソッドが実際に `decisionHandler` を 1 回だけ呼ぶことは単体テストでは確認していない。実装をコードレビューし、macOS と iPhone 実機の確認（許可ダイアログ表示→許可→通話成功）で動作を確認した。
- TCC ダイアログの表示や許可・拒否の状態遷移は自動テストしていない。

## 5. 自動確認

### 5.1 macOS

```text
** BUILD SUCCEEDED **
	 Executed 200 tests, with 0 failures (0 unexpected) in 3.600 (3.640) seconds
** TEST SUCCEEDED **
```

### 5.2 iOS

```text
** BUILD SUCCEEDED **
```

- iOS の単体テストターゲットは設けていないため、テスト件数はない。
- iOS はビルド成功までを自動確認とした。

### 5.3 生成 Info.plist

`plutil -p` で確認した結果（抜粋）。

macOS（`.build/Build/Products/Debug/Polyphony.app/Contents/Info.plist`）：

```text
  "NSMicrophoneUsageDescription" => "Muse の音声通話でマイクを使用します。"
```

iOS（`.build/ios/Build/Products/Debug-iphoneos/Polyphony.app/Info.plist`）：

```text
  "NSMicrophoneUsageDescription" => "Muse の音声通話でマイクを使用します。"
```

## 6. 手動確認の結果

2026-12-24 のユーザー報告を反映する。確認済みと明記していない項目は未確認として扱い、実施済みにしない。

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| macOS の Muse アカウントタブで通話ボタンを押すと OS のマイク権限ダイアログが表示される | 確認済み | ユーザー（2026-12-24） |
| macOS でマイク権限を許可すると通話できる | 確認済み | ユーザー（2026-12-24） |
| macOS のダイアログに用途説明「Muse の音声通話でマイクを使用します。」が表示される | 未確認（ダイアログ表示自体は確認済み） | — |
| macOS で権限を拒否したときクラッシュせず Muse のエラー表示にとどまる | 未確認 | — |
| macOS のシステム設定で許可に変えたあと再試行できる | 未確認 | — |
| macOS のブラウザタブでマイクが許可されない | 未確認 | — |
| macOS のポップアップ・ファイル選択・HTML ダウンロード・タイトル更新・Enter 改行の非影響 | 未確認 | — |
| iPhone 実機の Muse アカウントタブで権限ダイアログが表示される | 確認済み | ユーザー（2026-12-24） |
| iPhone 実機で許可後に通話できる | 確認済み | ユーザー（2026-12-24） |
| iPhone 実機のダイアログに用途説明が表示される | 未確認（ダイアログ表示自体は確認済み） | — |
| iPhone 実機で拒否時のエラー表示・クラッシュなし・設定変更後の再試行 | 未確認 | — |
| 実機での要求元オリジンと `media` ログ値 | 未確認 | — |

## 7. AC-58〜60 の状況

| AC | 状態 | 根拠・未確認の理由 |
| --- | --- | --- |
| AC-58（macOS の権限ダイアログと通話） | 一部確認済み | 通話ボタンで OS のダイアログが表示され、許可後に通話できることをユーザー確認済み（2026-12-24）。拒否時・設定変更後の再試行・ダイアログの用途説明文言は未確認 |
| AC-59（iPhone 実機） | 一部確認済み | iPhone 実機の Muse アカウントタブで権限ダイアログが表示され、許可後に通話できることをユーザー確認済み（2026-12-24）。拒否時のエラー表示・クラッシュなし・設定変更後の再試行・ダイアログの用途説明文言は未確認 |
| AC-60（範囲と回帰） | 一部確認済み | 生成 Info.plist の両方のキーを `plutil` で確認。`MediaCapturePolicyTests` 7 件を含む 200 件が成功し、macOS build / test・iOS build が成功。実機での拒否時の挙動とブラウザタブ・ポップアップ・第三者 iframe の非影響は未確認 |

## 8. 残課題

- iPhone 実機は Muse アカウントタブで権限ダイアログ表示→許可→通話成功までをユーザー確認済み（2026-12-24）。拒否時のエラー表示・クラッシュなし、設定変更後の再試行、ダイアログの用途説明文言は未確認。
- macOS でも拒否時の挙動、設定変更後の再試行、ブラウザタブ非影響、ダイアログの用途説明文言、既存機能の非影響は未確認。
- `media` カテゴリのログは追加したが、実機での出力は確認していない。Muse の要求元オリジンが `muse.ai` 系以外だった場合は、実測ログを根拠に許可対象を検討する（無条件に広げない）。
- `.prompt` は macOS と iPhone 実機の Muse アカウントタブで、許可ダイアログ表示→許可→通話成功までをユーザー確認済み（2026-12-24）。拒否時の挙動は未確認。`.prompt` で問題がある場合のみ、許可対象オリジンに限り `.grant` への切り替えを検討する（OS の TCC ダイアログは残る）。
- `requestMediaCapturePermissionFor` の `decisionHandler` 呼び出し回数と TCC の状態遷移は自動テストしていない。変更を加える場合はコードレビューと実機確認で補う。

## 9. 実行コマンド

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" -derivedDataPath .build/ios CODE_SIGNING_ALLOWED=NO build
plutil -p .build/Build/Products/Debug/Polyphony.app/Contents/Info.plist
plutil -p .build/ios/Build/Products/Debug-iphoneos/Polyphony.app/Info.plist
```
