# AirQuickApp

[English](README.md) | 日本語

AirQuickApp は、未脱獄の iPhone / iPad 向け Quick Share 互換アプリです。Android の Quick Share とファイルや写真・動画を送受信できます。画面は Compose Multiplatform + Material 3 Expressive、通信・ファイル操作・効果音は Swift で実装し、脱獄 tweak の [AirQuick](https://github.com/yyyywaiwai/AirQuickTweak) と同じ通信コアを使っています。

このアプリは Google の公式アプリではありません。Google アカウント連携と QR コード共有には対応していません。

| 項目 | 設定 |
|---|---|
| アプリ名 | AirQuickApp |
| Bundle ID | `com.yyyywaiwai.AirQuickApp` |
| iOS | 16.0 以降 |
| バージョン | 0.1.3（build 10） |
| 対象 | arm64、arm64 Simulator のみ（x86_64 Simulator は対象外） |
| 表示言語 | 英語（既定）、日本語、簡体字中国語。iOS の言語設定に従い、アプリ独自の切り替えはありません |
| 外観 | iOS のライト／ダークモードに追従 |

## 通信のしかた

近くの端末を BLE で探します。転送は同じ LAN で通信できる場合はその LAN を使い、使えない場合は Android 側の転送用 Wi-Fi ネットワークを使います。Wi-Fi への参加確認と、受信時の確認コードの照合・承認は別の操作です。

## 使い方

1. 両方の端末で Bluetooth と Wi-Fi をオンにし、このアプリの Bluetooth とローカルネットワークへのアクセスを許可します。
2. 受信する端末で「受信」を開きます。Android の Quick Share を使う場合は、相手から見つけられるようにします。
3. 送信する端末で「送信」→「ファイルを選択」または「写真・動画を選択」を開き、送信する項目を選んでから送信先を選びます。
4. Android が作る転送用ネットワークへの参加確認が表示された場合は、必要に応じて許可します。この OS の確認は、ファイルの受信承認とは別です。
5. 受信側で両端末の確認コードを照合し、「承認する」を押します。受信後のファイルは、保存先に応じて「写真」、アプリの「ダウンロード」、ファイルアプリから開けます。

### ほかのアプリから送信

共有拡張が iOS の共有シートに現れ、ファイル・画像・動画（最大 1,024 件）をそのまま送信先へ送れます。先に AirQuickApp を開く必要はありません。

### 写真・動画

「写真・動画を選択」は iOS 標準の写真ピッカーを開き、選んだ項目だけをアプリ内にコピーします。写真ライブラリの読み取り権限は要求しません。上限は 1,024 件・合計 4 GiB で、64 MiB の空き容量を残します。受信した写真・動画は既定では写真ライブラリへ保存します（追加のみの権限）。「写真・動画の保存先」設定でアプリ内に残すこともできます。保存できなかった項目はダウンロードに残ります。

### バックグラウンド転送

送信の開始や受信の承認はアプリを開いた状態で行い、その後は iOS が許可する間、バックグラウンドでも転送を続けます。iOS 26 以降ではシステムの進捗表示から転送を停止できます。それ以前の iOS では実行時間が限られます。バックグラウンドでは新しい端末や受信リクエストを探しません。

### 設定

「設定」ではデバイス名（制御文字を除く UTF-8 の 1〜100 バイト。Quick Share の広告名に使います）、写真・動画の保存先、「ライセンス」を変更・確認できます。「ダウンロード」画面はアプリ内に保存したファイルの一覧、「ログ」画面はログの絞り込みとエクスポートができます。

## 制限

- LAN 経路は、ネットワーク上で端末間通信とマルチキャストが許可されている必要があります。
- Android 側の Quick Share の実装・設定によっては発見や転送ができない場合があります。
- バックグラウンドでの常時受信待機と、アプリの強制終了後の継続・自動再開は対象外です。
- iOS 16 の実機と、大容量・長時間の転送は実機未検証です。これ以前の build で iPad Air M2 と Xiaomi 14（Android 16）による検証を行っています。

## インストール

App Store 版はありません。Xcode でビルドし、自分の Apple Developer team で署名してインストールします。アプリは `com.apple.developer.networking.HotspotConfiguration` entitlement と App Group `group.com.yyyywaiwai.AirQuickApp` を使うため、両方の App ID で App Groups と Hotspot Configuration の capability を有効にする必要があります。

プロジェクトには作者の識別子が入っています。別の team で署名する場合、次のファイルを編集します。

- `iosApp/project.yml` — `DEVELOPMENT_TEAM`（自分の team ID）と、`AirQuickApp` / `AirQuickShareExtension` 両 target の `PRODUCT_BUNDLE_IDENTIFIER`（Bundle ID は一意である必要があるため、`com.example.AirQuickApp`・`com.example.AirQuickApp.ShareExtension` のように自分のものに変えます）。
- `iosApp/AirQuickApp/AirQuickApp.entitlements` と `iosApp/AirQuickShareExtension/AirQuickShareExtension.entitlements` — App Group の `group.com.yyyywaiwai.AirQuickApp` を自分のアカウントで登録した App Group に変えます。
- `AirQuickCore/Sources/AirQuickCore/EndpointInfo.swift` — `AQAppGroupIdentifier` を同じ App Group に変えます。アプリと共有拡張はこの App Group を通じて設定を共有します。このファイルは `AirQuickCore` submodule の中にあります。

background task の識別子は `PRODUCT_BUNDLE_IDENTIFIER` に従います。Swift ソースに残る `com.yyyywaiwai.AirQuickApp` はログの表示名です。

## ビルド

必要なもの: Xcode、XcodeGen、JDK 21（`JAVA_HOME`。省略時は macOS に登録された JDK 21、なければ Android Studio 同梱の JBR）、Gradle / Kotlin / SwiftPM と固定した Google Nearby ソースを取得できるネットワーク。

```sh
git clone --recursive https://github.com/yyyywaiwai/AirQuickApp.git
cd AirQuickApp
./scripts/generate-project.sh
```

`iosApp/AirQuickApp.xcodeproj` を開き、scheme に `AirQuickApp`、実行先に iPhone・iPad または arm64 Simulator を選んでビルドします。Compose の `Shared.framework` は Xcode のビルド中に自動生成されます。

CLI からの Simulator 向けビルド:

```sh
./scripts/build.sh
```

実機向けビルド（追加の引数は `xcodebuild` に渡されます）:

```sh
DESTINATION='generic/platform=iOS' ./scripts/build.sh \
  DEVELOPMENT_TEAM=YOUR_TEAM_ID 'CODE_SIGN_IDENTITY=Apple Development' \
  CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates \
  -derivedDataPath .build/airquick-app/DerivedData
```

## テスト

```sh
./scripts/test.sh                # ホスト試験。サムネイル試験には ffmpeg が必要
./AirQuickCore/scripts/test.sh   # 通信コアの試験
```

## 関連リポジトリ

- [AirQuickCore](https://github.com/yyyywaiwai/AirQuickCore) — 共通の Quick Share 通信コア（このリポジトリでは `AirQuickCore` submodule として使用）。
- [AirQuickTweak](https://github.com/yyyywaiwai/AirQuickTweak) — 同じ通信コアを純正 AirDrop UI に組み込む、脱獄環境向け tweak。
- [AirQuick-research](https://github.com/yyyywaiwai/AirQuick-research) — 調査メモと実機検証の記録。

## 依存コードのライセンス

アプリ内の「設定」→「ライセンス」に依存ライブラリの通知を表示しています。通信コアについては [THIRD_PARTY_NOTICES.md](https://github.com/yyyywaiwai/AirQuickCore/blob/main/THIRD_PARTY_NOTICES.md) を参照してください。Quick Share と AirDrop はそれぞれの所有者の商標であり、このプロジェクトは Google および Apple とは無関係です。
