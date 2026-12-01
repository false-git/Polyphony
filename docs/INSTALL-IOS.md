# Polyphony iOS 版の実機インストール手順

対象: iPhone / iPad（iOS 27 以降）  
プロジェクト: `Polyphony.xcodeproj`  
ターゲット / スキーム: `PolyphonyIOS`

## 1. 用意するもの

- macOS と Xcode 27
- iPhone または iPad（iOS 27 以降）
- Apple ID（無料の Apple ID でも可）
- USB ケーブル、または Xcode のワイヤレス接続

## 2. 初回のみ: Apple Development 証明書を作成する

無料の Apple ID でも実機にインストールできますが、初回は署名用の **Apple Development 証明書** が必要です。Xcode が自動で用意できない場合は、次の手順で作成します。

1. **Xcode > Settings > Accounts** を開く
2. Apple ID が無ければ左下の **＋** で追加し、サインインする
3. 左の一覧から自分の Apple ID を選ぶ
4. 右下の **Manage Certificates…** をクリック
5. 左下の **＋** → **Apple Development** を選ぶ
6. キーチェーンの許可ダイアログが出たら **許可**
7. 一覧に「Apple Development: …」が表示されたら閉じる

- 「You already have a current Development certificate or a pending certificate request.」と表示される場合は、**すでに証明書がある**状態です。新しく作る必要はありません
- 証明書は通常 1 年間有効です。7 日ごとに作り直す必要はありません（7 日で切れるのはプロビジョニングプロファイルです）
- 証明書が無いと「The executable is not codesigned.」で止まることがあります

## 3. Xcode で Team を選ぶ

1. Xcode で `Polyphony.xcodeproj` を開く
2. 左のプロジェクトナビゲータでプロジェクトを選ぶ
3. 「TARGETS」から `PolyphonyIOS` を選ぶ
4. 「Signing & Capabilities」を開く
5. 「Automatically manage signing」を有効にする
6. 「Team」で自分の Apple ID の Team を選ぶ
7. Bundle Identifier が `net.wizard-limit.polyphony.ios` であることを確認する
8. 「Build Settings」で `Code Signing Identity` が **Apple Development** になっていることを確認する
9. 必要なら接続した iPhone / iPad を登録する

`DEVELOPMENT_TEAM` はリポジトリ上では空にしてあります。Team は各自の Xcode で選択してください。
`xcodegen generate` を実行すると Team の選択が空に戻るため、その場合は選び直してください。

## 4. 実機でビルド・実行する

1. iPhone / iPad を Mac に接続する
2. デバイスのロックを解除し、「このコンピュータを信頼」を許可する
3. iPhone / iPad の「設定 > プライバシーとセキュリティ > デベロッパモード」を有効にする
4. Xcode の実行先で自分の iPhone / iPad を選ぶ
5. スキーム `PolyphonyIOS` を選ぶ
6. Run（⌘R）を実行する

初回起動時に「信頼されていないデベロッパ」と表示された場合は、iPhone / iPad の「設定 > 一般 > VPNとデバイス管理」で開発元を信頼してください。

## 5. 無料 Apple ID の注意

- 無料の Apple ID で署名したアプリは **7 日間**で期限切れになります
- 期限が切れたら、Mac と iPhone / iPad を接続し、Xcode から再度 Run して再インストールしてください
- アプリを削除しない限り、通常は再インストール後もアプリ内データは残ります（保証はしません）
- 有料の Apple Developer Program を使う場合は、Team を切り替えてください

## 6. iPad で使う場合

- 同じ `PolyphonyIOS` を iPad にインストールできます
- iPhone / iPad は同じ Universal アプリです
- iPad では同じ画面が広がって表示されます。Split View 等の専用 UI はありません

## 7. ビルドの確認（署名なし）

Xcode を使わずビルドだけ確認する場合:

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj \
  -scheme PolyphonyIOS \
  -destination 'generic/platform=iOS' \
  -derivedDataPath .build/ios \
  CODE_SIGNING_ALLOWED=NO build
```

## 8. データについて

- iOS 版と macOS 版は Bundle ID が異なるため、アカウント・Cookie・最終 URL は共有されません
- Muse アカウントはアカウントごとの WebKit データストアに保存されます
- ブラウザタブは iOS の `WKWebsiteDataStore.default()` を共有します
- 外部への同期は行いません

## 9. うまくいかない場合

- Bundle ID が使用できないと言われた場合: このリポジトリの固定 Bundle ID `net.wizard-limit.polyphony.ios` を確認してください
- デバイスが表示されない場合: USB 接続、信頼設定、Developer Mode、Xcode の Devices and Simulators を確認してください
- 署名エラーが出る場合: 「Signing & Capabilities」の Team と Bundle Identifier を確認してください
- 「The executable is not codesigned.」と出る場合: セクション 2 の Apple Development 証明書があること、Team が選ばれていること、Build Settings の Code Signing Identity が **Apple Development** になっていることを確認してください
- iOS の対応バージョンは 27.0 以降です
