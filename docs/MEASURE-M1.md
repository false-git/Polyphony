# M1 実測メモ：Polyphony

- 計測日：2026-11-30
- 対象：`m1` ブランチ（M1-1〜M1-3 完了時点）
- 環境：macOS 27.2.1（arm64）、Xcode 27.2、Swift 6 / SwiftUI + WKWebView。個人パス・ホスト名・共有名は書かない
- ビルド・テスト：`xcodegen generate && xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build` → `xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test`
- 1回の実行条件：
  - 起動時間：ウォームアップ 1 回＋5 回。起動要求から Polyphony のウィンドウが画面に現れるまで。ネットワーク待ちは含まない
  - メモリ：起動 30 秒後にアプリプロセスの RSS を 3 回。WebKit の子プロセスは含まない
  - Cookie：ログインと再起動後のデータストアを読み取り専用で集計。値・Cookie 名は出力・記録しない
- 数値：実測値のみを書く。目標値との比較で「目標内」「未達」を判定する

## 1. 結果の要約

| 項目 | 実測 | 目標 | 判定 |
| --- | --- | --- | --- |
| 起動時間（中央値） | 336ms | 1.5 秒以内 | 目標内 |
| 起動時間（最小〜最大） | 316〜357ms | — | — |
| メモリ（アプリ本体、中央値） | 112,976KB（約 110.3MiB） | M2 の実測後に設定 | 参考値 |
| ビルド | 成功 | 成功 | 達成 |
| 単体テスト | 9 件 / 0 失敗 | 全件成功 | 達成 |
| ログイン後の Cookie | 16 件 / 4 ドメイン | — | 記録 |
| localStorage / IndexedDB | 0 ファイル / 0B | — | 記録 |

## 2. 実測ログ

### 2.1 ビルド・テスト

```text
** BUILD SUCCEEDED **
Test Suite 'AccountStoreTests' passed: Executed 4 tests, with 0 failures
Test Suite 'URLPolicyTests' passed: Executed 5 tests, with 0 failures
Test Suite 'All tests' passed: Executed 9 tests, with 0 failures
** TEST SUCCEEDED **
```

Xcode 環境由来の無関係な警告（CoreDevice プラグイン、CoreSimulator の版不一致）は出るが、ビルド・テストの成否には影響していない。

### 2.2 起動時間

起動要求からウィンドウ表示まで（ms）。

```text
ウォームアップ: 332
1回目: 336
2回目: 338
3回目: 334
4回目: 357
5回目: 316
中央値: 336
```

### 2.3 メモリ

起動 30 秒後、アプリプロセスの RSS（KB）。

```text
1回目: 113,200
2回目: 112,976
3回目: 112,928
中央値: 112,976（約 110.3MiB）
```

### 2.4 Cookie とストレージ

ログインおよび計測用の再起動後、アカウントのデータストアを読み取り専用で集計した。

```text
total=16 domains=4
auth.meta.com total=2 secure=2 httpOnly=2 session=0 future=2 expired=0
facebook.com total=3 secure=3 httpOnly=3 session=0 future=3 expired=0
instagram.com total=1 secure=1 httpOnly=1 session=0 future=1 expired=0
muse.ai total=10 secure=10 httpOnly=6 session=0 future=10 expired=0
```

- すべて有効期限を持つ永続 Cookie。`session=0`（有効期限なしの Cookie は 0 件）。
- localStorage と IndexedDB はファイル 0 件、合計 0B。
- ログイン直後の集計は 17 件（`muse.ai` 11 件）。計測用の再起動後は 16 件（`muse.ai` 10 件）。差分 1 件の内訳は未特定。ログイン維持はユーザー確認済み。

## 3. スパイク結果（M1-3）

認証コード・電話番号・メールアドレス・Cookie の名前と値は記録しない。ドメイン名・有無・件数までにする。

| 項目 | 結果 | 確認方法 |
| --- | --- | --- |
| ログイン方式（SMS コード） | **成功**（電話番号 + SMS コード。ユーザー実施） | 実アカウント・ユーザー確認（2026-11-30） |
| ログイン方式（メールコード） | **成功**（アカウント 2、2026-11-30 ユーザー実施。M2 期間の追記） | 実アカウント・ユーザー確認 |
| 再起動後のログイン維持 | **維持**。コードの再送は不要だった | 終了 → 起動（ユーザー確認、2026-11-30） |
| セッションの保持方式 | **永続 Cookie**。Cookie 16 件 / 4 ドメイン、すべて有効期限あり。`muse.ai` 10 件（Secure 10、HttpOnly 6）。localStorage / IndexedDB は空 | データストアの読み取り専用調査 |
| 認証ドメインの連鎖 | `muse.ai` → `auth.muse.ai` → `www.facebook.com` → `www.instagram.com` → `auth.meta.com` → `auth.muse.ai` → `muse.ai`（ログイン画面の表示時）。ログイン後の Cookie ドメインも `auth.meta.com` / `facebook.com` / `instagram.com` / `muse.ai` の 4 つ | ナビゲーションログと Cookie のドメイン集計 |
| SMS ログインに追加のドメインが必要か | 上記 4 ドメインで完走。追加ドメインは不要と判断 | 同上 |
| Muse ページ由来の第三者通信 | `doubleclick.net` / `snapchat.com` / `tapad.com` / `x-marketing.fbthirdpartypixel.com` などのサブフレームを観測。Polyphony 自身の送信ではない | M1-1〜M1-3 のナビゲーションログ。詳細は M3 の通信観測で整理 |

## 4. 未確認事項

| 項目 | 未確認の理由 | 確認方法・確認先 |
| --- | --- | --- |
| 外部リンクの実クリックによるブラウザ起動 | 遷移ポリシーは単体テスト済み。実操作は未実施 | 手動確認（ユーザー） |
| 複数アカウント間のデータ分離 | M2 の範囲 | M2 の受け入れ確認 |
| メモリの合否基準 | 上限は M2 の実測後に決める | M2 |
| VoiceOver・キーボード操作 | M3 の範囲 | M3 |
| Polyphony 自身の通信観測 | M3 の範囲 | M3 のプロキシ等による観測 |
| Cookie 1 件減の内訳 | ログイン直後 17 件 → 再起動後 16 件。原因は未特定 | M2 以降で必要に応じて確認 |

## 5. 手動確認の結果

| 確認項目 | 結果 | 確認者・日付 |
| --- | --- | --- |
| Muse のログイン画面表示（電話番号／メールアドレス入力） | OK | ユーザー・2026-11-30 |
| SMS コード方式でのログイン | OK | ユーザー・2026-11-30 |
| メールコード方式でのログイン（アカウント 2） | OK | ユーザー・2026-11-30 |
| 再起動後のログイン維持 | OK | ユーザー・2026-11-30 |
| 再起動後の認証コード再送 | 不要 | ユーザー・2026-11-30 |
| 外部リンクの実クリック | 未確認 | — |

## 6. 実行コマンド

```sh
xcodegen generate && xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -configuration Debug -derivedDataPath .build build
xcodebuild -project Polyphony.xcodeproj -scheme Polyphony -destination 'platform=macOS' -derivedDataPath .build test
```

起動時間は、起動要求から `Polyphony` のウィンドウが `CGWindowListCopyWindowInfo` に現れるまでをミリ秒で記録した。メモリは `ps -o rss=` でアプリプロセスの RSS を取得した。
