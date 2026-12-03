# YGNTV Windows Desktop Migration

This branch keeps the existing Flutter routes, screen hierarchy, API service contracts, playback progress model, offline-library UI, and Android implementation. Windows is added as a desktop target rather than creating a separate application workflow.

## Implemented

- Added `media_kit`, `media_kit_video`, `media_kit_libs_android_video`, and `media_kit_libs_windows_video`.
- Replaced `video_player` in `lib/screens/video_player_screen.dart` with `Player`, `VideoController`, and `Video`.
- Preserved protected stream headers, local-file playback, automatic resume, 15-second progress persistence, completion persistence, speed controls, and the existing visual control overlay.
- Added desktop keyboard controls: `Space` play/pause, left/right arrows seek 10 seconds, `F` fullscreen, `M` mute, and `Esc` exit fullscreen/back.
- Added responsive poster-grid breakpoints to catalog and search screens.
- Added `window_manager` initialization with the `Yangon TV` title, 1280x800 initial size, and 1024x720 minimum size.
- Added a file-backed Dart desktop download store so the existing offline library and notification polling continue to work without Android `DownloadManager`.
- Added a standard Flutter Windows runner scaffold and best-effort `SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE)` protection in `windows/runner/main.cpp`.
- Kept Android MethodChannels unchanged for Android devices.


### OAuth callback compatibility

Windows and Android continue to use the existing `yangontv://oauth/complete` callback scheme. The Windows client does not introduce a localhost callback, so the existing backend and Google OAuth redirect configuration remain compatible with both platforms. The backend device payload distinguishes Windows with `platform=windows_desktop` while Android continues to send `platform=android_mobile`.

## Android-only code inventory and Windows replacements

`MainActivity.kt` defines two channels:

1. `org.ygntv.customer/download` implements Android `DownloadManager` operations: `enqueue`, `list`, `dismiss`, and `delete`. Windows now routes these calls through `DesktopDownloadStore`, which streams the protected MP4 with the same headers, stores progress in the application-support directory, and returns the same status-map shape consumed by `TvDownloadProgress`.
2. `org.ygntv.customer/app_update` downloads and verifies an official APK, checks Android unknown-source permission, and launches the APK installer. This behavior is inherently Android-specific. The Windows service now refuses APK installation with a clear error. A signed MSIX/EXE manifest and installer flow must be added to the backend before Windows self-update can be enabled.

The existing `flutter_secure_storage`, `device_info_plus`, `package_info_plus`, `image_picker`, `url_launcher`, `app_links`, and `flutter_web_auth_2` dependencies have Windows-capable implementations or desktop behavior. Device registration now sends `windows_desktop` and uses the Windows computer name. `google_mlkit_text_recognition` remains Android/iOS-only; Windows skips OCR and retains the editable filename-based receipt suggestion.

## Build requirements

Build the Windows target on a Windows machine with Visual Studio and the **Desktop development with C++** workload installed. From the repository root:

```powershell
flutter clean
flutter pub get
flutter config --enable-windows-desktop
flutter run -d windows
flutter build windows --release
```

The current sandbox is Linux and does not contain Flutter or the Visual Studio Windows toolchain, so a native Windows executable cannot be produced here. The repository includes a GitHub Actions workflow that performs the Windows release build on `windows-latest` after the new repository is pushed.

## Remaining product decision

The existing server update manifest is explicitly an Android `customer-test` APK manifest. To make the update screen fully functional on Windows, publish a Windows-specific manifest with a signed MSIX or EXE, verify its SHA-256 in Dart, and add a Windows installer launch step. This is a backend/release-artifact change, not a Flutter UI migration issue.
