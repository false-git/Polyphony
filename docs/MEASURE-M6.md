# M6 実測メモ：Polyphony

- 計測日：2026-12-11
- 対象：`m6` ブランチ（M6-1〜M6-3 完了時点）
- 環境：macOS 27.2.1（arm64）、Xcode 27.2、Swift 6 / SwiftUI + WKWebView、iOS 実機。個人パス・ホスト名・共有名は書かない
- ビルド・テスト：
  - macOS: `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build` → `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
  - iOS: `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- 数値：実測値のみを書く。未確認の項目は「未確認」と明記し、実施済みとして扱わない。

## 1. 結果の要約

| 項目 | 結果 |
| --- | --- |
| macOS build | 成功 |
| macOS 単体テスト | 165 件 / 0 失敗 |
| iOS build | 成功 |
| macOS 手動確認（ユーザー） | 6 項目確認済み / 6 項目未確認 |
| iOS 手動確認（ユーザー） | 2 項目確認済み / 5 項目未確認 |
| ポップアップのデータストア引き継ぎ | 単体テストで確認済み。実画面の Cookie 共有は未確認 |
| `window.close()` による自動 close（macOS） | ユーザー確認済み |
| 認証完了後の自動 close（iOS） | 未確認 |

## 2. ビルド・テスト

### 2.1 macOS

```text
Test Suite 'All tests' passed at ...
	 Executed 165 tests, with 0 failures (0 unexpected) in 2.581 (2.613) seconds
** TEST SUCCEEDED **
```

- ビルドは `** BUILD SUCCEEDED **`、テストは 165 件すべて成功した。
- M6-1 / M6-2 で追加した `PopupNavigationPolicyTests`、`PopupWebSessionTests`、`PopupWindowPlacementTests`、`WebViewModelPopupTests` を含む。既存機能の回帰はない。

### 2.2 iOS

```text
** BUILD SUCCEEDED **
```

- iOS の単体テストターゲットは設けていないため、テスト件数はない。UIKit 依存の表示・ライフサイクルはビルド確認までとする。

## 3. 単体テストで確認済みの項目

| 項目 | 確認内容 |
| --- | --- |
| ポップアップ生成条件 | `about:blank` は種別を問わず許可、スクリプト由来（`.other`）の https はホストを問わず許可、`.other` の http・許可ドメイン外の `.linkActivated`・プレゼンタなし・ブラウザモードは不許可 |
| ナビゲーションポリシー | https の任意ホスト、http メインフレーム拒否、サブフレームの http/https 許可、blob の条件付き許可、危険スキーム拒否 |
| データストア引き継ぎ | 渡された configuration の `websiteDataStore.identifier` がアカウント UUID と一致する |
| 親スクリプト非注入 | 子 WebView の `userContentController.userScripts` が空である |
| close の冪等性 | 二重 close で delegate 解除・dismiss が重複しない。子孫ポップアップを先に閉じる |
| ページ起点の close | `webViewDidClose` が `.pageClosed` として閉じる |
| 深さ上限 | 上限 3 を超える子ポップアップを生成しない |
| 位置計算 | 親中央、可視領域の上下左右へのはみ出し補正、メニューバー・Dock のインセット、可視領域より大きい場合の縮小（最小 360×480）、親ウィンドウ不在時の可視領域中央 |
| プレゼンタ伝播 | `AccountSessionStore` の設定が既存・新規セッションへ伝播する |
| アカウント削除時の close | `removeSession` が対象アカウントのポップアップを閉じる |

## 4. 手動確認の結果（macOS）

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| コネクタ接続でポップアップが開く | OK | ユーザー・2026-12-11 |
| 「リンクページを開けませんでした。ポップアップを許可してから、もう一度実行してください。」が表示されない | OK | ユーザー・2026-12-11 |
| Swarm（Foursquare）の認証が完了し、コネクタが接続される | OK | ユーザー・2026-12-11 |
| Muse の `window.close()` でポップアップが自動的に閉じる | OK | ユーザー・2026-12-11 |
| 切断 → 再接続でもポップアップが開く | OK | ユーザー・2026-12-11 |
| 初期位置が親ウィンドウ中央になる（位置補正コミット後） | OK | ユーザー・2026-12-11 |
| タイトルバーの × で閉じる | 未確認 | — |
| Esc 単独で閉じる | 未確認 | — |
| タブ切替中もポップアップが維持される | 未確認 | — |
| アカウント削除時にポップアップが閉じる | 未確認 | — |
| アプリ終了後にポップアップが残らない | 未確認 | — |
| 複数ポップアップ・ネストの実操作 | 未確認 | — |

- macOS の実コネクタ確認は、位置補正後のビルドで行った。
- 閉じる操作は `window.close()` のみ確認した。タイトルバーの × と Esc は個別に確認していない。

## 5. 手動確認の結果（iOS）

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| コネクタ接続でページシートが開く | OK | ユーザー・2026-12-11 |
| ナビゲーションバーの「閉じる」で閉じられる | OK | ユーザー・2026-12-11 |
| 認証完了と自動 close | 未確認 | — |
| スワイプで閉じる | 未確認 | — |
| バックグラウンド → 復帰でポップアップが維持される | 未確認 | — |
| ネストしたポップアップの実操作 | 未確認 | — |
| シーン破棄・切断時に閉じる | 未確認 | — |

## 6. AC-40〜AC-45 の状況

| AC | 状態 | 根拠・未確認の理由 |
| --- | --- | --- |
| AC-40（macOS の接続） | 確認済み | ポップアップ表示、エラー非表示、Swarm の認証完了・接続、`window.close()`、再接続、初期位置中央をユーザーが確認 |
| AC-41（iOS の接続） | 一部確認済み | ページシート表示と「閉じる」は確認済み。**認証完了と自動 close は未確認** |
| AC-42（データストア共有） | コード・単体テストのみ | configuration のデータストア引き継ぎと親スクリプト非注入をテスト済み。**実画面の Cookie・localStorage 共有は未確認** |
| AC-43（ナビゲーションポリシーとホスト表示） | コード・単体テストのみ | 生成条件と遷移ポリシーをテスト済み。**ホスト表示の実画面確認は未確認** |
| AC-44（閉じる・後始末） | 一部確認済み | macOS の `window.close()` と iOS の「閉じる」は確認済み。**macOS の × / Esc、iOS のスワイプ、アカウント削除・メインウィンドウ終了・シーン破棄・アプリ終了時の後始末は未確認** |
| AC-45（複数・ネスト・タブ切替） | 一部確認済み | 上限・複数セッションのロジックは単体テスト済み。**実操作での複数・ネスト、macOS のタブ切替中の維持は未確認** |

## 7. 未確認事項のまとめ

- macOS：タイトルバーの × と Esc 単独での閉じ、タブ切替中の維持、アカウント削除時の全閉じ、アプリ終了後に残らないこと、複数ポップアップ・ネストの実操作。
- iOS：認証完了と自動 close、スワイプ閉じ、バックグラウンド → 復帰での維持、ネスト、シーン破棄。
- 両方：実画面でのデータストア共有（Cookie・localStorage）、ホスト表示の個別確認。
- これらは実施済みとして扱わない。

## 8. 実行コマンド

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
```
