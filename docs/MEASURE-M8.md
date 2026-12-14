# M8 実測メモ：Polyphony

- 計測日：2026-12-14
- 対象：`m8` ブランチ（M8-1〜M8-3 完了時点）
- 環境：macOS 27.2.1（arm64）、Xcode 27.2、Swift 6.4.2 / SwiftUI + WKWebView。iOS は `generic/platform=iOS` のビルドのみ。個人パス・ホスト名・共有名は書かない
- ビルド・テスト：
  - macOS: `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build` → `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
  - iOS: `xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`
- 数値：実測値のみを書く。未確認の項目は「未確認」と明記し、実施済みとして扱わない。

## 1. 結果の要約

| 項目 | 結果 |
| --- | --- |
| macOS build | 成功 |
| macOS 単体テスト | 179 件 / 0 失敗（既存 176 ＋ 新規 3） |
| iOS build | 成功 |
| M8-2 で追加した単体テスト | 3 件（`MuseScrollAnchorStyleTests`） |
| 再現操作 10 回の巻き戻し消失 | ユーザー確認済み（2026-12-14） |
| 通常スクロールの違和感 | なし（ユーザー確認、2026-12-14） |
| Enter 改行 / Ctrl+Enter 送信 | 従来どおり（ユーザー確認、2026-12-14） |
| 原因 | WebKit の scroll anchoring。対象コンテナの `overflow-anchor: none` で抑止 |
| 適用対象 | macOS の Muse アカウントタブ、`#hatch-chat-scroll` のみ |
| 実機 Inspector での computed 値確認 | 未確認（隔離 WebKit 検証では `none` を実測） |
| ブラウザタブ・iOS の実操作での非影響確認 | 未確認（注入条件のコード確認と iOS build まで） |

## 2. 原因の実測

### 2.1 切り分け

診断用の一時ビルド（`POLYPHONY_*` 環境変数、未コミット）で確認した。診断コードはコミットしていない。

| 確認 | 結果 |
| --- | --- |
| 5 本の user script をすべて無効化（`POLYPHONY_SCRIPTS_OFF=all`） | 再現する |
| Safari 相当の UA（`POLYPHONY_SAFARI_UA=1`） | 再現する |
| 戻る／進むジェスチャ無効（`POLYPHONY_NO_BACK_GESTURE=1`） | 再現する |
| PageDown（キーボード） | 再現しない |
| 2 本指の連続スクロール | 再現する |
| `overflow-anchor: none` を全体に適用（`POLYPHONY_ANCHOR_OFF=1`） | 再現しない |
| 自動再生の停止（`POLYPHONY_NO_AUTOPLAY=1`） | 未確認（原因の判定には不要と判断） |

### 2.2 数値ログ

`POLYPHONY_SCROLL_DIAG=1` の数値ログ 200 サンプルを分析した。

- 下方向へスクロールしている最中に、`nestedTop` がほぼ同一の位置（約 -10100〜-10170）で `dNested` が **-177〜-284** と上へ戻る事象が繰り返し発生した。直前のサンプルは **+182**、**+50** など正方向だった。
- 戻る事象が起きた各サンプルで、共通して **add=2 / rem=3 / addH=311** の DOM 変化があった。
- `nestedH` は **16108 で一定**。行の追加と削除が同時に起き、合計の高さは変わっていない。
- `docScrollTop`、`nestedScrollTop`、`nestedRectTop` に分けて記録した結果、症状は nested 側の `dNested` に現れた。

### 2.3 隔離した WebKit 検証

リポジトリ外の一時コード（未コミット）で、対象コンテナに相当する要素の上へ 200px のコンテンツを挿入した。

| 条件 | `scrollTop` | computed `overflow-anchor` |
| --- | --- | --- |
| 既定（anchoring 有効） | 250 → 450 | `auto` |
| `overflow-anchor: none` を対象に適用 | 250 → 250 | `none` |

anchoring 有効時だけ `scrollTop` が 200 増え、表示位置が保たれるよう補正されることを確認した。Muse のタイムラインでは行の入れ替えがこの補正を誘発し、連続スクロール中に「同じ位置へ戻される」ように見えていた。

### 2.4 対象要素の特定

`meta role=nested` の実測値：

| 項目 | 値 |
| --- | --- |
| `id` | `hatch-chat-scroll` |
| `className` | `flex`、`flex-col`、`overflow-hidden` |
| computed `overflow-y` | `auto` |
| `scrollHeight` / `clientHeight` | 6459 / 857 |
| ページ内の一意性 | 一意（ユーザー確認） |
| computed `overflow-anchor` | `auto` |

- サイドバーなどのスクロール領域は `overflow-y-auto` を持つ別要素で、`#hatch-chat-scroll` とは別。
- `.scrollbar-hide.flex-1.overflow-y-auto` に一致する要素はタイムラインではない。
- 以上の理由から、セレクタは `#hatch-chat-scroll` の 1 つとした。

## 3. 実装

### 3.1 変更内容

- `Polyphony/MuseScrollAnchorStyle.swift` を追加した。
  - セレクタ：`#hatch-chat-scroll`
  - CSS：`#hatch-chat-scroll { overflow-anchor: none; }`（`*` と `!important` は使わない）
  - 冪等マーカー：`<style id="polyphony-scroll-anchor-style">`
  - 既に同じ id の要素があれば何もしない。
  - `<style>` は `document.documentElement` に追加する。
- `Polyphony/WebViewModel.swift` で、`mode == .museAccount` かつ `#if os(macOS)` の分岐にだけ user script を追加した。
  - 注入タイミング：`.atDocumentEnd`
  - `forMainFrameOnly: true`
  - ブラウザタブ、ポップアップ、iOS には注入しない。
- 要素の出現待ちはしない。CSS は後から現れる要素にも適用される。
- セレクタに一致する要素が無い場合は、CSS が適用されないだけでエラーにしない。
- 診断用の `POLYPHONY_*` フラグと一時変更はコミットしていない。

### 3.2 既存テストの扱い

- `BrowserSessionStoreTests.testModesInjectExpectedScripts` は、Muse モードの user script 数を 5 と固定していた。独立した user script を 1 本追加したため、macOS の期待値だけ 6 に更新し、理由コメントを追記した（2026-12-14、ユーザー指示）。
- 他の既存テストのアサーションは変更していない。テストの弱体化は行っていない。

## 4. 単体テストで確認済みの項目

### 4.1 `MuseScrollAnchorStyleTests`（3 件）

| 項目 | 確認内容 |
| --- | --- |
| セレクタ | `#hatch-chat-scroll` のみ。カンマ・空白を含まない |
| CSS | `#hatch-chat-scroll { overflow-anchor: none; }` と一致し、`*` と `!important` を含まない |
| 注入コード | 冪等マーカーを 2 回参照し、`document.documentElement.appendChild(style)` を使い、CSS を `style.textContent` に設定する |

### 4.2 既存テスト

- 既存 176 件はすべて成功した。
- 新規 3 件と合わせて 179 件、0 失敗。

## 5. 自動確認

### 5.1 macOS

```text
** BUILD SUCCEEDED **
	 Executed 179 tests, with 0 failures (0 unexpected) in 2.514 (2.557) seconds
** TEST SUCCEEDED **
```

### 5.2 iOS

```text
** BUILD SUCCEEDED **
```

- iOS の単体テストターゲットは設けていないため、テスト件数はない。
- iOS には user script を注入しない。ビルド成功までを自動確認とした。

## 6. 手動確認の結果（macOS）

2026-12-14 のユーザー確認を反映する。確認済みと明記していない項目は未確認として扱い、実施済みにしない。

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| タイムラインを上へ戻したあと最新方向へ連続スクロールする再現操作 10 回で、引っかかり・上への戻りが起きない | 確認済み | ユーザー（2026-12-14） |
| 通常のスクロールで違和感がない | 確認済み（違和感なし） | ユーザー（2026-12-14） |
| Enter は改行、Ctrl+Enter は送信のまま | 確認済み（従来どおり） | ユーザー（2026-12-14） |
| 対象要素の computed `overflow-anchor` が `none` になる（実機 Inspector） | 未確認（隔離 WebKit 検証では `none`） | — |
| ブラウザタブのスクロール・表示に影響しない | 未確認（注入は `mode == .museAccount` に限定。コード確認まで） | — |
| iOS のスクロール・表示に影響しない | 未確認（`#if os(macOS)` の内側で、注入しない。ビルド成功まで） | — |

## 7. AC-51 の状況

| AC | 状態 | 根拠・未確認の理由 |
| --- | --- | --- |
| AC-51（スクロール巻き戻し抑止） | 一部確認済み | 再現操作 10 回で巻き戻しが消えたこと、通常スクロールに違和感がないこと、Enter 改行 / Ctrl+Enter 送信が従来どおりであることをユーザー確認済み（2026-12-14）。適用範囲はコードで確認し、macOS 179 件のテストと iOS build が成功。実機 Inspector の computed 値、ブラウザタブ・iOS の実操作での非影響は未確認 |

## 8. 残課題

- Muse の DOM 変更で `#hatch-chat-scroll` が一致しなくなると、抑止が効かず症状が再発する。再発時は、ページ内に `id=hatch-chat-scroll` のスクロール要素が残っているか、`<style id="polyphony-scroll-anchor-style">` が注入されているかを確認し、必要ならセレクタを見直す。診断用の一時ビルドはコミットしていないため、再計測時は `docs/PLAN-M8.md` §4 の項目を再実装する。
- anchoring を無効化したため、タイムラインの表示中に上方のコンテンツの高さが変わった場合、従来のような位置補正は働かない。通常スクロールでは違和感がないことを確認済み（2026-12-14）だが、画像・動画の読み込みが遅い状況での位置ずれは個別に確認していない。
- iOS は今回の対象外。iOS で同じ症状が再現するかは確認していない。
- 実機 Inspector での computed 値の確認は未実施。

## 9. 実行コマンド

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
xcodebuild -project Polyphony.xcodeproj -scheme PolyphonyIOS -destination "generic/platform=iOS" -derivedDataPath .build-ios CODE_SIGNING_ALLOWED=NO build
```

- 最終確認では、iOS の derivedData を `.build-ios` に分けて実行した。`.build-ios/` はコミットしていない（作業後に削除）。
