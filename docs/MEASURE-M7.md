# M7 実測メモ：Polyphony

- 計測日：2026-12-12
- 対象：`m7` ブランチ（M7-1〜M7-3 完了時点）
- 環境：macOS 27.2.1（26B131、arm64）、Xcode 27.2（27B52）、Swift 6.4.2 / SwiftUI + WKWebView、iOS 実機。個人パス・ホスト名・共有名は書かない
- ビルド・テスト：
  - macOS: `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build` → `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
  - iOS: `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- 数値：実測値のみを書く。未確認の項目は「未確認」と明記し、実施済みとして扱わない。

## 1. 結果の要約

| 項目 | 結果 |
| --- | --- |
| macOS build | 成功 |
| macOS 単体テスト | 176 件 / 0 失敗 |
| iOS build | 成功 |
| M7-1 で追加した単体テスト | 11 件（Policy 4 件、Coordinator 7 件） |
| macOS 手動確認（ユーザー） | 2 項目確認済み / 1 項目一部確認 / 6 項目未確認（9 項目中） |
| iOS 手動確認（ユーザー） | 0 項目確認済み / 3 項目未確認 |
| ポップアップのファイル選択経路 | コード上で確認済み。実操作は未確認（ファイル入力のあるポップアップ画面がない） |
| 実 Muse・実ファイルでの添付 | macOS アカウントタブ・ブラウザタブは添付まで確認済み（2026-12-12）。送信・複数選択・キャンセル・再入は未確認 |

## 2. ビルド・テスト

### 2.1 macOS

```text
** BUILD SUCCEEDED **
Test Suite 'All tests' passed at 2026-12-12 20:37:52.
	 Executed 176 tests, with 0 failures (0 unexpected) in 2.364 (2.398) seconds
** TEST SUCCEEDED **
```

- M7-1 で 11 件の単体テストを追加した。既存 165 件と合わせて 176 件すべて成功した。
- M7-2 / M7-3 では新規テストを追加していない。
- 既存テストの書き換えは行っていない。

### 2.2 iOS

```text
** BUILD SUCCEEDED **
```

- iOS の単体テストターゲットは設けていないため、テスト件数はない。
- iOS は WebKit 既定のファイル選択を使う方針のため、M7 で新しい iOS 用テストは追加していない。

## 3. 単体テストで確認済みの項目

### 3.1 `FileOpenPanelPolicyTests`（4 件）

| 項目 | 確認内容 |
| --- | --- |
| 既定値 | 複数選択なし・ディレクトリなしのとき、`canChooseFiles = true` / `canChooseDirectories = false` / `allowsMultipleSelection = false` になる |
| 複数選択 | `allowsMultipleSelection = true` が macOS の設定に反映される |
| ディレクトリ要求 | `allowsDirectories = true` で `canChooseDirectories = true` / `canChooseFiles = false` になる |
| ディレクトリ + 複数選択 | ディレクトリ要求でも `allowsMultipleSelection` が維持される |

### 3.2 `FileOpenPanelCoordinatorTests`（7 件）

| 項目 | 確認内容 |
| --- | --- |
| 1 回目の要求 | プレゼンタが 1 回呼ばれ、選択 URL が完了ハンドラに返る |
| 再入 | 表示中に 2 回目の要求をすると、プレゼンタを呼ばず、2 回目に `nil` が返る |
| 完了 1 回 | プレゼンタが複数回完了を通知しても、完了ハンドラは 1 回だけ呼ばれる |
| 失敗時 | `.failed` で `nil` が返り、busy が解除される |
| キャンセル時 | `.cancelled` で `nil` が返り、busy が解除される |
| プレゼンタなし | `nil` が返る |
| busy 解除 | 完了ハンドラから次の要求を出しても、2 回目のプレゼンタが呼ばれる |

### 3.3 コード確認のみの項目

| 項目 | 確認内容 |
| --- | --- |
| ポップアップのシート位置 | `MacPopupPresenter` がポップアップの `WKWebView` を `NSWindow.contentView` に設定し、`MacFileOpenPanelPresenter` が `webView.window` を第一候補にするため、シートはポップアップ自身のウィンドウに対して開く |
| ログの内容 | `FileOpenPanel.swift` は件数・種別・bool・失敗理由だけを記録し、ファイル名・パス・URL・内容を記録しない |
| iOS の非実装 | `runOpenPanelWith` は `WebViewModel` と `PopupWebSession` の両方で `#if os(macOS)` の内側にあり、iOS ではコンパイルされない |

## 4. 手動確認の結果（macOS）

2026-12-12 のユーザー確認を反映する。確認済みと明記していない項目は未確認として扱い、実施済みにしない。

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| アカウントタブの添付ボタンで `NSOpenPanel` が開く | 確認済み（パネル表示・添付まで） | ユーザー（2026-12-12） |
| 1 件選択して添付・送信できる | 一部確認（添付まで。送信は未確認） | ユーザー（2026-12-12、添付まで） |
| 複数ファイルを選択して添付できる | 未確認 | — |
| キャンセルで何も添付されず、再度押せる | 未確認 | — |
| パネル表示中の二重クリックでパネルが 1 つだけになる | 未確認 | — |
| ブラウザタブのファイル入力で同じパネルが開く | 確認済み（パネル表示・添付まで） | ユーザー（2026-12-12） |
| ポップアップ（コネクタ接続など）のファイル入力で同じパネルが開く | 未確認（ファイル入力のあるポップアップ画面がなく、操作確認できない。コード経路とビルドのみ確認） | — |
| 添付後にファイルを移動・削除してもクラッシュしない | 未確認 | — |
| 実行ログにファイル名・パス・URL・内容が出ていない | 未確認 | — |

- ブラウザタブの Telegram Web の特定チャットでは添付パネルが開かないが、Safari でも同じチャットで開かないことをユーザーが確認した（2026-12-12）。Telegram Web と WebKit の組み合わせの制約として Polyphony の対象外とする。

## 5. 手動確認の結果（iOS）

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| アカウントタブの添付ボタンで、従来どおり WebKit 既定のファイル選択が開く | 未確認 | — |
| ブラウザタブでも既定のファイル選択が開く | 未確認 | — |
| ポップアップでも既定のファイル選択が開き、M7 の変更で壊れていない | 未確認 | — |

- iPhone 版で「+」が動作することは M7 以前にユーザーが確認している。M7 の変更後の実機再確認は未確認として扱う。
- M7 では iOS に `runOpenPanelWith` を実装していない。iOS build の成功までを自動確認とした。

## 6. AC-46〜AC-50 の状況

| AC | 状態 | 根拠・未確認の理由 |
| --- | --- | --- |
| AC-46（macOS アカウントタブの添付） | 一部確認済み | アカウントタブで添付パネルが開き、ファイルを添付できることをユーザー確認済み（2026-12-12）。送信、複数選択、キャンセル、再入は未確認。パネル設定は `FileOpenPanelPolicyTests` で確認済み |
| AC-47（iOS は既定動作を維持） | 未確認 | iOS に独自実装がないことはコードとビルドで確認済み。M7 変更後の実機操作はユーザー確認待ち |
| AC-48（再入・完了 1 回・失敗時 nil） | 一部確認済み | 再入、完了 1 回、失敗時 `nil`、busy 解除は単体テストで確認済み。実際の二重クリックと親ウィンドウ取得失敗は GUI 未確認 |
| AC-49（ブラウザタブ・ポップアップ） | 一部確認済み | ブラウザタブで添付パネルが開き、ファイルを添付できることをユーザー確認済み（2026-12-12）。ポップアップは、ファイル入力のある画面がなく未確認（`PopupWebSession` の macOS 限定実装で経路をコード確認済み、ビルド成功）。既存テスト 176 件は成功 |
| AC-50（ログに機密情報を出さない） | 一部確認済み | ログ文には件数・種別・bool・失敗理由のみを渡していることをコード確認済み。実ファイルでの実行ログ確認は未確認 |

## 7. 未確認事項のまとめ

- macOS：アカウントタブとブラウザタブの添付パネル表示・添付は確認済み（2026-12-12）。未確認は、送信、複数選択、キャンセル、二重クリック、ポップアップ内の添付（ファイル入力のある画面がない）、ファイル移動・削除時の失敗、実行ログの内容。
- iOS：M7 変更後の実機で、アカウントタブ・ブラウザタブ・ポップアップの既定ファイル選択が従来どおり動くこと。
- これらは実施済みとして扱わない。ユーザー確認待ちとする。

## 8. 実行コマンド

M7-1 で `project.yml` を変更したため、`xcodegen generate` を実行してから build / test した。

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
```
