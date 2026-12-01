# Polyphony iOS 版の実機インストール手順

対象: iPhone / iPad（iOS 27 以降）  
プロジェクト: `Polyphony.xcodeproj`  
ターゲット / スキーム: `PolyphonyIOS`

## 1. 用意するもの

- macOS と Xcode 27
- iPhone または iPad（iOS 27 以降）
- Apple ID（無料の Apple ID でも可）
- USB ケーブル、または Xcode のワイヤレス接続

## 2. Xcode で Team を選ぶ

1. Xcode で `Polyphony.xcodeproj` を開く
2. 左のプロジェクトナビゲータでプロジェクトを選ぶ
3. 「TARGETS」から `PolyphonyIOS` を選ぶ
4. 「Signing & Capabilities」を開く
5. 「Automatically manage signing」を有効にする
6. 「Team」で自分の Apple ID の Team を選ぶ
7. Bundle Identifier が `net.wizard-limit.polyphony.ios` であることを確認する
8. 必要なら接続した iPhone / iPad を登録する

`DEVELOPMENT_TEAM` はリポジトリ上では空にしてあります。Team は各自の Xcode で選択してください。

## 3. 実機でビルド・実行する

1. iPhone / iPad を Mac に接続する
2. デバイスのロックを解除し、「このコンピュータを信頼」を許可する
3. iPhone / iPad の「設定 > プライバシーとセキュリティ > デベロッパモード」を有効にする
4. Xcode の実行先で自分の iPhone / iPad を選ぶ
5. スキーム `PolyphonyIOS` を選ぶ
6. Run（⌘R）を実行する

初回起動時に「信頼されていないデベロッパ」と表示された場合は、iPhone / iPad の「設定 > 一般 > VPNとデバイス管理」で開発元を信頼してください。

## 4. 無料 Apple ID の注意

- 無料の Apple ID で署名したアプリは **7 日間**で期限切れになります
- 期限が切れたら、Mac と iPhone / iPad を接続し、Xcode から再度 Run して再インストールしてください
- アプリを削除しない限り、通常は再インストール後もアプリ内データは残ります（保証はしません）
- 有料の Apple Developer Program を使う場合は、Team を切り替えてください

## 5. iPad で使う場合

- 同じ `PolyphonyIOS` を iPad にインストールできます
- iPhone / iPad は同じ Universal アプリです
- iPad では同じ画面が広がって表示されます。Split View 等の専用 UI はありません

## 6. ビルドの確認（署名なし）

Xcode を使わずビルドだけ確認する場合:

```sh
xcodegen generate
xcodebuild -project Polyphony.xcodeproj \
  -scheme PolyphonyIOS \
  -destination 'generic/platform=iOS' \
  -derivedDataPath .build/ios \
  CODE_SIGNING_ALLOWED=NO build
```

## 7. データについて

- iOS 版と macOS 版は Bundle ID が異なるため、アカウント・Cookie・最終 URL は共有されません
- Muse アカウントはアカウントごとの WebKit データストアに保存されます
- ブラウザタブは iOS の `WKWebsiteDataStore.default()` を共有します
- 外部への同期は行いません

## 8. うまくいかない場合

- Bundle ID が使用できないと言われた場合: このリポジトリの固定 Bundle ID `net.wizard-limit.polyphony.ios` を確認してください
- デバイスが表示されない場合: USB 接続、信頼設定、Developer Mode、Xcode の Devices and Simulators を確認してください
- 署名エラーが出る場合: 「Signing & Capabilities」の Team と Bundle Identifier を確認してください
- iOS の対応バージョンは 27.0 以降です
