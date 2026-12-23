# Phase 6 Plan — Full Cross-Platform Expansion: Android (Including Foldables), Windows & Linux

**Goal**: Bring **Tamalock** (`com.aokazenozomi.tamalock`) to full production parity across **all 6 platforms** — preserving **iOS / iPadOS / iPhone Duo** and **macOS** while adding **Android (phones, tablets, Galaxy Z Fold / Pixel Fold)**, **Windows (10/11 x64 & ARM64)**, and **Linux (X11 & Wayland, x64 & ARM64)** — reusing the entire Dart PQ v2 vault core, Flutter Liquid Glass UI, `media_kit`, and standalone workspace packages with **100% `.tamalock` v2 vault portability** and **zero plaintext on disk**.

---

## 1. Locked-In Architectural & Product Decisions

| # | Area | Decision |
| --- | --- | --- |
| 1 | **Cross-OS Sync & Storage** | Built-in **iCloud** on Apple + a single generic **`Synced Folder`** option on Android, Windows, and Linux (works with Syncthing, OneDrive, Nextcloud, or iCloud Drive for Windows — zero third-party cloud SDKs). |
| 2 | **Media, PDF, CBR/CB7 & HEIC Parity** | Full format parity on non-Apple platforms via **`pdfrx`** (PDFium in-memory), **`libarchive`/`unarr` FFI** (CBR/CB7 in-memory), and **`libheif` / Windows WIC** fallback so iPhone `.heic`/`.heif` photos render cleanly on Windows & Linux. Apple continues using `PDFKit` + Swift readers. |
| 3 | **OS Share & Files Integration** | **Phase 6 Core**: Android Share Target (`ACTION_SEND` / `ACTION_SEND_MULTIPLE`) + Android SAF `DocumentsProvider`, plus Windows & Linux drag-and-drop and "Save to Tamalock" right-click actions. **Phase 6B (Deferred)**: Windows `CfApi` virtual Explorer drive and Linux `FUSE3` virtual mount. |
| 4 | **Linux Unlock Security Policy** | **Strict presence only**: password-only by default on Linux; biometric unlock enabled **only** when hardware fingerprint (`fprintd` / `polkit`) verifies live user presence. Never silently unwrap vault keys from a session-unlocked `libsecret` keyring (`libsecret` stores non-sensitive box labels / `fprintd`-gated seed only). |
| 5 | **Screen-Capture Privacy** | **Default ON** with a Security Settings toggle (**`Block Screenshots & Capture`**) on supported OSes (`FLAG_SECURE` on Android, `WDA_EXCLUDEFROMCAPTURE` on Windows); opaque obsidian background/Recents privacy guard always stays active even if toggled off. |
| 6 | **Argon2id Unlock Speed** | **Native C Argon2id (`phc-winner-argon2`) via `dart:ffi` + `Isolate.run`** bundled alongside native archive/HEIF C libraries (with pure-Dart `cryptography` fallback), verified byte-for-byte against `test/vectors/pq_vault_vectors.json`. |
| 7 | **Windows & Linux Window Chrome** | **Native dark/light OS titlebars** for v1 (`DWMWA_USE_IMMERSIVE_DARK_MODE` on Windows, standard GTK/Wayland titlebar on Linux) — zero custom snap-layout/CSD quirks across window managers, with full edge-to-edge Liquid Glass inside the viewport. |
| 8 | **Vision / Live Text / Subject Lift** | Cleanly hidden on Android/Windows/Linux during Phase 6 (`visionIsSupported == false`); unified cross-platform OCR, Furigana & translation ship together in **Phase 4B** (`keigosub` + ONNX) with zero Play Services lock-in. |
| 9 | **Rollout Sequence** | **6.0 (Core Refactor)** → **6.1 (Shared Native FFI & Readers)** → **6.2 (Parallel Wave A: Android + Windows + Linux scaffolds, core bridges & 6-platform CI)** → **6.3 (Parallel Wave B: Android Share/SAF/Foldables, Desktop actions, Packaging & Visual Audits)** → **Phase 6B (Windows `CfApi` + Linux `FUSE3`)**. |

---

## 2. Platform Capability Matrix

| Capability | iOS / iPadOS / macOS (Done) | Android (Phones, Tablets, Foldables) | Windows (10/11, x64 & ARM64) | Linux (X11 & Wayland, x64 & ARM64) |
| --- | --- | --- | --- | --- |
| **Vault Core & Crypto** | Dart PQ v2 + Swift mirror (`TamalockCore`) | Dart PQ v2 + `tamalock_native_ffi` C Argon2id (Isolate) | Dart PQ v2 + `tamalock_native_ffi` C Argon2id (Isolate) + Win32 `MoveFileExW` | Dart PQ v2 + `tamalock_native_ffi` C Argon2id (Isolate) + `0600`/`0700` POSIX perms |
| **Biometric / Hardware Key Slot** | Secure Enclave Keychain (`biometryCurrentSet`) | Android Keystore (`StrongBox` / TEE) + `BiometricPrompt.CryptoObject` (`setInvalidatedByBiometricEnrollment`) | Windows Hello (`UserConsentVerifier`) + TPM CNG (`MS_PLATFORM_CRYPTO_PROVIDER`) / user-scoped DPAPI | Password-only default; hardware `fprintd` / `polkit` presence gate when available (`libsecret` labels only) |
| **Liquid Glass Renderer** | Impeller Metal (`premium` + Flutter GPU) | Impeller Vulkan (`premium` + `EnableFlutterGPU`) | `liquid_glass_widgets` `standard` (HLSL/ANGLE) + `FakeGlass` scrubbers | `liquid_glass_widgets` `standard` (SkSL) + `FakeGlass` scrubbers |
| **Privacy & Auto-Lock** | Opaque `PrivacyOverlay` + Background/Fold auto-lock | `FLAG_SECURE` (default ON toggle) + opaque resume guard + `Lock on Fold` (`Sensor.TYPE_HINGE_ANGLE` + width drop) | `WDA_EXCLUDEFROMCAPTURE` (default ON toggle) + `Win+L` (`WM_WTSSESSION_CHANGE`) auto-lock | D-Bus `login1`/`ScreenSaver` auto-lock + opaque guard on minimize |
| **Cloud / Folder Sync** | Built-in `iCloud` | Generic `Synced Folder` (SAF tree / Syncthing / Nextcloud) + live CRDT watch | Generic `Synced Folder` (auto-suggests `iCloud Drive for Windows` if present, OneDrive, Syncthing) + live CRDT watch | Generic `Synced Folder` (Syncthing, Nextcloud, rclone, NAS mount) + live CRDT watch |
| **Photo / Video Thumbnails** | Swift `ImageIO` + `AVAssetImageGenerator` | `BitmapFactory`/`ExifInterface` + `MediaMetadataRetriever` | WIC + Media Foundation (`libheif` fallback for HEIC) | `GdkPixbuf` (`libheif` fallback for HEIC) + headless `libmpv` |
| **PDF / CBZ / CBR / CB7** | Dart CBZ + Apple `PDFKit` + Swift RAR/7z | Dart CBZ + `pdfrx` (PDFium RAM) + `tamalock_native_ffi` (`libarchive`/`unarr` RAM) | Dart CBZ + `pdfrx` (PDFium RAM) + `tamalock_native_ffi` (`libarchive`/`unarr` RAM) | Dart CBZ + `pdfrx` (PDFium RAM) + `tamalock_native_ffi` (`libarchive`/`unarr` RAM) |
| **Playback & Now Playing** | `media_kit` + `MPNowPlayingInfoCenter` | `media_kit` + foreground `MediaSession` (redacted by default) | `media_kit` + WinRT `SMTC` (redacted by default) | `media_kit` + Session D-Bus `MPRIS2` (redacted by default) |
| **OS Share & Files Integration** | Native SwiftUI ShareExt + `NSFileProviderReplicatedExtension` | `ShareReceiverActivity` (`ACTION_SEND`/`ACTION_SEND_MULTIPLE`) + SAF `TamalockDocumentsProvider` (`createReliablePipe`) | OLE `IDropTarget` + Explorer "Save to Tamalock" (`CfApi` virtual drive in Phase 6B) | GTK `gtk_drag_dest_set` + `.desktop` "Save to Tamalock" (`FUSE3` mount in Phase 6B) |
| **Packaging** | App Store / TestFlight / macOS `.app` | Signed AAB + APK | Signed MSIX + portable `.zip` | Flatpak (XDG Desktop Portals) + AppImage |

---

## 3. Milestones

### Milestone 6.0 — Cross-Platform Core, Bridge Contract & Shared Hardening
- **Generalize Platform Bridge (`lib/data/services/tamalock_platform_bridge.dart`)**:
  - Rename `ApplePlatformBridge` → `TamalockPlatformBridge` across `lib/` and `test/`, preserving `'com.aokazenozomi.tamalock/platform'` and `'com.aokazenozomi.tamalock/desktop_drop'` channel names (zero breaking changes to Swift bridges).
  - Extend `BiometryKind` (`fingerprint`, `faceUnlock`, `biometric`, `windowsHello`), add `CloudSyncKind` (`icloud`, `syncedFolder`, `none`), and expose structured `VaultCapabilities` (`supportsPhotoLibrary`, `supportsDeletePhotoOriginals`, `supportsFoldPostures`, `supportsScreenCaptureBlock`, `supportsVisionOverlay`, `supportsNativePageLift`).
  - Add `pickSyncedFolder()`, `setBlockScreenCapture(bool)`, and incoming `'hingeFolded'` event.
- **Synced Folder & Live CRDT Watch**:
  - Add `StorageMode.syncedFolder('synced_folder')`, generalize `BundlePaths` with `syncedRootDir`, and add debounced `Directory.watch` on unlocked synced box `meta/` directories to merge external `.tmm` ops live.
- **Windows Atomic Write & Path Normalization**:
  - Replace non-atomic delete-before-rename in `BundlePaths.atomicWrite` with Win32 `MoveFileExW(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)` via `dart:ffi`.
  - Normalize case-insensitive Windows drive/separator path prefix checks in `LocalVaultRepository` and enforce `0700`/`0600` POSIX permissions on staging directories.
- **Fold Continuity Bug Fix & UI Capability Gating**:
  - Fix `FoldContinuityObserver` so tall folded covers (e.g., Galaxy Z Fold 6 `344×832dp`) trigger `Lock on Fold` via width-drop transition (`wasUnfolded && !fold.isHalfOpened && mq.size.width < 500`) + native `'hingeFolded'` event.
  - Add `GlassIcon.fingerprint`, `GlassIcon.windowsHello`, and `GlassIcon.folderSync` to `packages/adaptive_fold_kit/lib/icons/glass_icons.dart`.
  - Add `AppPreferences.blockScreenCapture` (default `true`) and wire `Block Screenshots & Capture` in `Settings → Security` when supported.
  - Gate `Photo Library`, `Delete Originals After Import`, `Lock on Fold`, and `iCloud`/`Synced Folder` rows on `VaultCapabilities`; update `AppTheme.localDeviceLabel`; bind `DesktopDropService` on macOS, Windows, and Linux.

### Milestone 6.1 — Shared Native FFI & Cross-Platform Readers
- **New Workspace Package `packages/tamalock_native_ffi/`** (zero `tamalock` imports):
  - **C Argon2id (`phc-winner-argon2`)** via `dart:ffi` + `Isolate.run` (with pure-Dart fallback), verified byte-for-byte against `test/vectors/pq_vault_vectors.json`.
  - **ML-KEM-1024 Isolate offload** inside `PqCrypto`.
  - **CBR (RAR/RAR5) & CB7 (7z)** in-memory reader via `libarchive`/`unarr` custom read callbacks (**zero plaintext temp files**, matching `256 MiB` session / `32 MiB` page / `10,000` page limits).
  - **HEIC / HEIF** in-memory decoder via `libheif` for Windows (fallback when WIC HEIF codec is absent) and Linux.
- **In-Memory PDF Renderer (`pdfrx` / PDFium)**:
  - Wire `PdfDocument.openData(bytes)` on Android, Windows, and Linux for `openComicSession`, `readComicPage`, `closeComicSession`, and `importStagedFile` cover thumbnails (keeping Apple `PDFKit` on iOS/macOS).

### Milestone 6.2 — Parallel Wave A: Android, Windows & Linux Scaffolds, Core Bridges & 6-Platform CI
Execute all 4 tracks in parallel once 6.0 and 6.1 are green:
- **Track A (`android/`)**: Kotlin DSL Gradle (`minSdk 29`, `targetSdk 36`, `EnableImpeller` + `EnableFlutterGPU`, `allowBackup="false"`, localhost-only `127.0.0.1` cleartext config), `AndroidPlatformBridge.kt`, `BiometricKeyBridge.kt` (StrongBox/TEE + `BiometricPrompt.CryptoObject`), `PrivacyGuard.kt` (`FLAG_SECURE` + `Sensor.TYPE_HINGE_ANGLE`), `MediaPickerBridge.kt` (`PickMultipleVisualMedia`, `ACTION_OPEN_DOCUMENT`, `ACTION_OPEN_DOCUMENT_TREE`, `MediaStore.createTrashRequest`, `BitmapFactory`/`MediaMetadataRetriever`), `ShareExportBridge.kt`, `MediaSessionService.kt`.
- **Track B (`windows/`)**: C++/WinRT + CMake, native dark/light DWM titlebar (`DWMWA_USE_IMMERSIVE_DARK_MODE`), `windows_platform_bridge.cpp`, `windows_hello_store.cpp` (`UserConsentVerifier` + TPM CNG/DPAPI), `windows_privacy_guard.cpp` (`WDA_EXCLUDEFROMCAPTURE` + `WM_WTSSESSION_CHANGE` `Win+L` lock), `windows_drop_target.cpp` (OLE `IDropTarget`), `windows_file_dialogs.cpp` (`IFileOpenDialog`/`IFileSaveDialog`), `windows_media_metadata.cpp` (WIC + Media Foundation), `windows_smtc_bridge.cpp` (SMTC).
- **Track C (`linux/`)**: C++/GTK3 + CMake, native GTK/Wayland titlebar, `linux_platform_bridge.cc`, `linux_secret_store.cc` (`libsecret` labels + `fprintd`/`polkit`-only biometric presence), `linux_file_portals.cc` (`GtkFileChooserNative` / XDG Desktop Portals), `linux_drop_target.cc` (`gtk_drag_dest_set`), `linux_privacy_guard.cc` (D-Bus `login1`/`ScreenSaver` auto-lock), `linux_media_metadata.cc` (`GdkPixbuf` + headless `libmpv`), `linux_mpris_bridge.cc` (`MPRIS2`).
- **Track D (`.github/workflows/ci.yml` + `test/cross_platform_portability_test.dart`)**: 3-OS CI matrix (`macos-latest`, `ubuntu-latest`, `windows-latest`) running analyzer, unit/crypto tests, Swift tests, Gradle tests, golden `.tamalock` v2 cross-platform portability round-trip, and release builds for all 6 platforms.

### Milestone 6.3 — Parallel Wave B: OS Integrations, Foldables, Packaging & Visual Audits
- **Android**:
  - `ShareReceiverActivity.kt` (`ACTION_SEND` / `ACTION_SEND_MULTIPLE` hosting lightweight Flutter `shareSheetMain` with the approved `38pt` smoked-crystal 2-step `Save to Tamalock` UI streaming directly from `ContentResolver.openInputStream`).
  - `TamalockDocumentsProvider.kt` (SAF Files integration backed by RAM-only `AndroidSessionKeyHolder`, `EXTRA_AUTHENTICATION_INTENT` when locked, `ParcelFileDescriptor.createReliablePipe()` streaming with zero disk plaintext).
  - Foldable 4-posture verification (Folded Cover, Flat Unfolded, Tabletop, Book Pose + `Lock on Fold`) + `adb shell` zero-plaintext audit + signed AAB/APK.
- **Windows**:
  - Explorer right-click `Save to Tamalock` (`desktop4:FileExplorerContextMenus` + named-pipe IPC).
  - Light + Dark Liquid Glass visual audit (D3D11/ANGLE) + signed MSIX & portable `.zip`.
- **Linux**:
  - `.desktop` `Save to Tamalock` action (UNIX socket IPC).
  - Light + Dark Liquid Glass visual audit (Wayland + X11) + Flathub-ready Flatpak (XDG Portal sandbox) & AppImage.

### Phase 6B (Deferred Follow-Up) — Desktop Virtual Filesystem Mounts
- **Windows Cloud Files API (`CfApi`)** virtual Explorer sync root (MSIX identity, dehydrate/evict on Lock).
- **Linux `FUSE3`** in-memory virtual mount (`$XDG_RUNTIME_DIR/tamalock/<box>`, unmount on Lock/exit).

---

## 4. Verification & Exit Criteria

- [ ] Cross-platform golden `.tamalock` v2 portability test passes on macOS, Linux, Windows, and Android: unlock, HEIC/JPEG photos, FLAC/MKV with dual subtitles & A–B clips, CBZ/PDF/CBR/CB7 with page bookmarks, and bi-directional CRDT `.tmm` sync merge with zero conflict loss.
- [ ] Native C Argon2id passes `test/vectors/pq_vault_vectors.json` byte-for-byte with `<250ms` unlock off the UI thread.
- [ ] Android foldable emulator verifies all 4 postures + `Lock on Fold` (including tall cover screens) + `FLAG_SECURE` + `ShareReceiverActivity` + SAF `DocumentsProvider` with zero plaintext files on disk (`adb shell` audit).
- [ ] Windows (`Win+L` lock, `WDA_EXCLUDEFROMCAPTURE`, Windows Hello, drag-and-drop, MSIX) and Linux (`login1` lock, XDG Portals, drag-and-drop, `MPRIS2`, Flatpak/AppImage) pass Light + Dark Liquid Glass visual audits.
- [ ] All 3 GitHub Actions runners (`macos`, `ubuntu`, `windows`) are green across analyzer, tests, and all 6 platform builds.
