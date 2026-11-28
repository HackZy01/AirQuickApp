# AirQuickApp

English | [日本語](README.ja.md)

AirQuickApp is a Quick Share compatible app for non-jailbroken iPhone and iPad: send and receive files, photos and videos with Android devices running Quick Share. The UI is Compose Multiplatform + Material 3 Expressive; transport, file handling and sounds are Swift, sharing the transport core with the [AirQuick](https://github.com/yyyywaiwai/AirQuickTweak) jailbreak tweak.

This is not an official Google app. Google account integration and QR code sharing are not supported.

| Item | Value |
|---|---|
| App name | AirQuickApp |
| Bundle ID | `com.yyyywaiwai.AirQuickApp` |
| iOS | 16.0 or later |
| Version | 0.1.3 (build 10) |
| Devices | arm64; arm64 Simulator only (no x86_64 Simulator) |
| Languages | English (default), Japanese, Simplified Chinese — follows the iOS language; no in-app switch |
| Appearance | Light/dark follows iOS |

## How it connects

The app finds nearby devices over BLE. Transfers use the same LAN when available; otherwise they use the Android device's transfer Wi-Fi network. Joining that Wi-Fi network is a separate iOS prompt from checking the confirmation code and accepting the transfer.

## Usage

1. Turn on Bluetooth and Wi-Fi on both devices, and allow the app to use Bluetooth and the local network.
2. On the receiving device, open **Receive**. For Android Quick Share, make the device discoverable to others.
3. On the sending device, open **Send** → **Select files** or **Select photos and videos**, pick the items, then pick the destination device.
4. If iOS asks to join the Android device's transfer network, allow it as needed. This OS prompt is separate from accepting the received files.
5. On the receiver, compare the confirmation codes shown on both devices and tap **Accept**. Received files open from Photos, the app's **Downloads**, or the Files app, depending on the destination.

### Sending from other apps

The share extension appears in the iOS share sheet for files, images and videos (up to 1,024 items), so you can send from other apps without opening AirQuickApp first.

### Photos and videos

**Select photos and videos** opens the standard iOS photo picker; only the items you pick are copied into the app, and no photo library read permission is requested. Limits: 1,024 items / 4 GiB total, keeping 64 MiB free. Received photos and videos go to the photo library by default (add-only permission) or stay in the app — see the **Save photos and videos to** setting. Items that could not be saved stay in Downloads.

### Background transfers

Start sending or accept a receive request while the app is open, and the transfer continues in the background while iOS allows. On iOS 26 and later, a system task shows progress and lets you stop the transfer; earlier versions get limited background time. New devices and receive requests are not discovered in the background.

### Settings

**Settings** offers the device name (1–100 UTF-8 bytes, no control characters; used for Quick Share advertisement), the save destination for received photos and videos, and open-source **Licenses**. The **Downloads** screen lists files saved in the app; the **Logs** screen can filter and export app logs.

## Limitations

- The LAN path needs device-to-device traffic and multicast to be allowed on the network.
- Discovery and transfer can fail depending on the Android device's Quick Share implementation and settings.
- No always-on background reception and no resume after the app is force-quit.
- iOS 16 devices and large or long transfers have not been verified on real hardware. Earlier builds were verified on an iPad Air M2 with a Xiaomi 14 (Android 16).

## Install

There is no App Store release: build the app with Xcode and sign it with your own Apple Developer team. The app uses the `com.apple.developer.networking.HotspotConfiguration` entitlement and the App Group `group.com.yyyywaiwai.AirQuickApp`, so your account needs the App Groups and Hotspot Configuration capabilities enabled on both App IDs.

The project files carry the author's identifiers. With a different Apple team you must edit:

- `iosApp/project.yml` — `DEVELOPMENT_TEAM` (your team ID) and `PRODUCT_BUNDLE_IDENTIFIER` of the `AirQuickApp` and `AirQuickShareExtension` targets (bundle IDs are globally unique, so pick your own, e.g. `com.example.AirQuickApp` and `com.example.AirQuickApp.ShareExtension`).
- `iosApp/AirQuickApp/AirQuickApp.entitlements` and `iosApp/AirQuickShareExtension/AirQuickShareExtension.entitlements` — the App Group `group.com.yyyywaiwai.AirQuickApp` → an App Group registered under your account.
- `AirQuickCore/Sources/AirQuickCore/EndpointInfo.swift` — `AQAppGroupIdentifier` → the same App Group. The app and the share extension share their settings through it. This file is in the `AirQuickCore` submodule.

The permitted background-task identifier follows `PRODUCT_BUNDLE_IDENTIFIER`, and the remaining `com.yyyywaiwai.AirQuickApp` strings in the Swift sources are log labels.

## Build

Prerequisites: Xcode, XcodeGen, JDK 21 (`JAVA_HOME`; falls back to a JDK 21 registered with macOS, else Android Studio's bundled JBR), and network access for Gradle/Kotlin, SwiftPM and the pinned Google Nearby source.

```sh
git clone --recursive https://github.com/yyyywaiwai/AirQuickApp.git
cd AirQuickApp
./scripts/generate-project.sh
```

Then open `iosApp/AirQuickApp.xcodeproj`, choose the `AirQuickApp` scheme and an iPhone, iPad or arm64 Simulator, and build. The Compose `Shared.framework` is built automatically during the Xcode build.

CLI build for the Simulator:

```sh
./scripts/build.sh
```

Device build (extra arguments are passed to `xcodebuild`):

```sh
DESTINATION='generic/platform=iOS' ./scripts/build.sh \
  DEVELOPMENT_TEAM=YOUR_TEAM_ID 'CODE_SIGN_IDENTITY=Apple Development' \
  CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates \
  -derivedDataPath .build/airquick-app/DerivedData
```

## Tests

```sh
./scripts/test.sh          # host tests; the thumbnail test needs ffmpeg
./AirQuickCore/scripts/test.sh   # transport core tests
```

## Related repositories

- [AirQuickCore](https://github.com/yyyywaiwai/AirQuickCore) — the shared Quick Share transport core (used here as the `AirQuickCore` submodule).
- [AirQuickTweak](https://github.com/yyyywaiwai/AirQuickTweak) — the same transport inside the stock AirDrop UI for jailbroken iOS.
- [AirQuick-research](https://github.com/yyyywaiwai/AirQuick-research) — research notes and device validation reports.

## Third-party notices

The in-app Settings → Licenses screen lists the dependency notices, and [THIRD_PARTY_NOTICES.md](https://github.com/yyyywaiwai/AirQuickCore/blob/main/THIRD_PARTY_NOTICES.md) covers the transport core. Quick Share and AirDrop are trademarks of their respective owners; this project is not affiliated with Google or Apple.
