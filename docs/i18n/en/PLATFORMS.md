# Platforms and installation

**We recommend the Android phone app for everyday use.** Android phones are the only devices on which we’ve tested functionality, interface layout and interactions. Windows and iOS still lack some Android features.

## Android

Android 7.0+. Choose the APK for your device. Most Android phones and tablets use `arm64-v8a`.

## Windows

For Windows, choose the x64 or ARM64 installer or portable ZIP for your device. Portable ZIPs can be extracted and run directly. Files marked `unsigned` are not signed. Windows backups include reading notes, Tavern assets and conversations. Site sessions are optional. Keep the original file and check the restored passages and conversations.

## Web

The web version is currently a demo. We don’t recommend it as your primary client for everyday use. You can [host it yourself](../../../clients/web/DEPLOYMENT.md) for one user. Remote access requires HTTPS and an instance credential. Clients do not sync automatically. Web supports JSON and `.parkbak`. The shared .parkbak sections carry collections, history, progress, notes, subscription targets, Tavern resources and conversations, shared settings and optional site sessions. Check the restore report for platform-specific items. Check collections and progress after import; save downloaded media separately.

## iOS

iOS 15 or later is required. Sign the IPA before installation. Files marked `unsigned` need to be re-signed. Installation depends on the provisioning profile. Use the same bundle ID and signing identity when upgrading to retain access to data and Keychain items. There is no in-app installation of updates.

iOS may suspend long downloads, recordings or translations in the background. Keep the app open for long tasks. Subscription checks are scheduled by the system; force-quitting can stop them. Offline HLS stays as a playlist with segments. HTML games require iOS 17 or later for isolated saves. Flash is unsupported; virtual keys may not reach cross-origin frames. The app lock hides the app-switcher preview. Screenshot blocking, volume-key page turns and manual refresh-rate selection are unavailable. Some sites may require verification that cannot be completed on iOS; playback and downloads depend on supported formats.
