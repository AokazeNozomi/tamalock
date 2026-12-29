# Tamalock Architecture & Cruft Refactor Plan

**Baseline:** `main` @ `2b22e5d` (`v0.5.3+10`, Flutter `3.50.3` / Dart `3.14.3`)
**Branch:** `refactor/architecture-cleanup`
**Scope:** One PR with atomic commits per slice (`Pass 0` through `Pass 3C`)
**Estimated active time:** `~13–18 hours` (implementation, verification, and multi-pass `fresh-context-review`; excludes planning time and user-wait time)

---

## Preserved Invariants (Non-Negotiable)

- **Zero-plaintext storage (`AGENTS.md §3`):** Never write plaintext filenames, paths, media, subtitles, keys, or collections to disk or synced folders. Never use `readAsBytes` / `writeAsBytes` / `.copy(` in `lib/`. Keep zero-plaintext `.tamalock` v2 CRDT bundles (**no SQLite/Drift on disk**).
- **Hybrid PQ crypto core & native FFI:** Keep `lib/core/crypto/*` (FIPS 203 ML-KEM-1024 + `TML2` vectors verified via `test/vectors/pq_vault_vectors.json`), `packages/tamalock_native_ffi`, `NativeFileHandles` TOCTOU-free file I/O (`O_NOFOLLOW | O_EXCL` / Win32 `CREATE_NEW | FILE_FLAG_OPEN_REPARSE_POINT`), `EncryptedMediaLoopbackServer`, and `trickplay_pack.dart` (`.tpt`). The only addition in `lib/core/crypto/` is generalizing `ChunkedCipherV2._encryptFileInternal` to support `encryptFromReaderWithHash` for RAM-only cross-box re-encryption.
- **WWDC25 Liquid Glass 7 principles (`AGENTS.md §1–2`):** Keep external `liquid_glass_suite`, `adaptive_fold_kit`, `liquid_glass_media`, and `manga_reader_kit` packages untouched.
- **Direct-to-target placement:** Land new and migrated files directly in `lib/core/`, `lib/platform/`, `lib/features/`, and `lib/app/` — no temporary staging or double-churn.
- **Tests-first (red -> green):** Write failing regression tests for every bug fix before implementing; finish with `fresh-context-review` until zero blocking issues remain.

---

## Locked Design Decisions

1. **Routing (`auto_route` + `auto_route_generator`):**
   - `@AutoRouterConfig()` route table in `lib/app/app_router.dart` with committed `app_router.gr.dart`.
   - `BoxUnlockedGuard` serves strictly as an **entry guard**. Live mid-session lockout is owned by one Riverpod `RouterLockoutEffect` calling `appRouter.removeWhere(...)` strictly for routes whose `BoxRouteScope` intersects the locked box (never popping unrelated routes above a viewer).
   - `BoxModalLockoutObserver extends AutoRouterObserver` + unified `showBoxScopedModal` / `showBoxScopedDialog` closes all 5 previously unguarded box-scoped modals/dialogs on lock.
   - `PhotoViewerRoute` and `MediaGalleryRoute` use `CustomRoute(opaque: false, barrierColor: Colors.transparent)` — eliminating duplicated `ModalRoute.of(context)?.animation` `AnimatedBuilder` hacks.
   - Unified responsive `WorkspaceRoute` <-> `Settings`: renders Settings beside the floating sidebar when `spec.usesSidebar || fold.isBookHalfOpened` and full-screen with a back button when narrow; `⌘,` is idempotent (never stacks duplicate routes or strands embedded Settings on resize).
2. **Scope:** All phases **Pass 0 – Pass 3C** (including native bridge consolidation, Pigeon wiring, Apple extension slimming, C++ JSON deletion, and `slang` i18n) ship in **one PR** with atomic per-slice commits.
3. **Synthetic fallbacks removed:**
   - Replace silent `SyntheticMangaPageCard` fallback on missing/failed comic pages with an explicit page-load error tile + Retry action.
   - Remove hash-based fake sine-wave audio waveform generator (`item.id.hashCode`); show clean progress scrubber when real waveform peaks are absent.
4. **Folder reorganization:**
   - Move directly to `lib/core/` (pure Dart, zero `package:flutter`), `lib/platform/` (Pigeon clients + OS media/drop/staging), `lib/features/` (MVC feature folders + Riverpod notifiers), and `lib/app/` (`app_router.dart`, `app_shell.dart`, `error_formatter.dart`, `theme.dart`).
   - Delete `lib/ui/core/`, stray `lib/reader/`, `lib/domain/`, and `lib/data/` grab-bags and all upward/cross-layer imports.
5. **No manual data processing:**
   - **`dart_mappable` + `dart_mappable_builder`:** Replace ~1,102L of hand-written `fromJson`/`toJson`/`fromMap`/`toMap`/`copyWith`/`clear*` flags/`fromWire` across `AppPreferences`, `BoxLabels`, `VaultManifestV2`, `EncryptedMetadataLog`, all 15 `VaultMetaOp` subclasses, `VaultItem`, `BoxSummary`, `VaultCapabilities`, `SubtitleStyle`, and controller states (retaining thin post-decode bounds/UUID validation for security).
   - **`pigeon` (`^30.0.5`):** Generate typed Dart + Swift + Kotlin + Windows C++ + Linux GObject across 6 focused APIs (`VaultEnvironmentApi`, `BiometricKeystoreApi`, `MediaImportApi`, `SystemIntegrationApi`, `AppleMediaApi`, `@FlutterApi() NativeHostEventsApi`), eliminating the 795L monolithic `TamalockPlatformBridge`, global static `_handlersByChannelName`, manual `Map<dynamic, dynamic>` casts, Apple-only stubs on non-Apple runners, and 3 dead handlers (`visionIsSupported`, `showDictionaryLookup`, `setIosDragRegions`). Dart continues zeroizing `Uint8List` key/seed buffers immediately after Pigeon calls.
   - **`shared_preferences` (`SharedPreferencesAsync` + `dart_mappable`):** Store `AppPreferences` across all 6 platforms with one-time migration from legacy `prefs.json` / native prefs, removing `getPrefs`/`setPref` and custom `prefs.json` I/O from all native runners (Windows/Linux `exportBundle` receives its authorized synced root cleanly via Pigeon).
   - **`flutter_secure_storage` (`dart_mappable`):** Store `BoxLabels` on Windows (Credential Manager/DPAPI) and Linux (`libsecret`) with one-time legacy migration, deleting ~850–950L of hand-rolled C++ JSON & custom prefs/labels storage across Windows & Linux. Apple App Group Keychain and Android `SharedPreferences` remain synced via Pigeon `SystemIntegrationApi` for native FileProvider/Share/DocumentsProvider extensions.
   - **Maintained format parsers (RAM-only / zero-plaintext safe):**
     - `audio_metadata_extractor.dart` (633L) -> `audio_metadata_reader` (isolate-run on pre-encryption staged `File` after symlink check) + ~35L waveform peak sampler.
     - `offline_document_sanitizer.dart` (715L) -> `package:html` + `package:xml` real DOM tree sanitizer (~120L, RAM-only).
     - `subtitle_parser.dart` + `lib/reader/subtitles/` (1,214L) -> `package:subtitle` (SRT/WebVTT) + `package:html` (HTML spans); check `dart_ass` in Pass 0 and keep RAM-only ASS/LRC only if `dart_ass` requires disk paths.
     - `EncryptedCbzReader` (592L) -> `package:xml` for `ComicInfo.xml` + `image_size_getter` (`MemoryInput`) for header dimensions; keep async random-access encrypted ZIP streaming because `package:archive`'s `InputStream` is synchronous.
6. **Apple `TamalockCore` slimming:**
   - Lift ~550L duplicated iOS/macOS Swift code into `TamalockAppleBridge`.
   - Register `nextTrackCommand` / `previousTrackCommand` on iOS & macOS.
   - Move `ComicArchiveSession` / `ComicSessionRegistry` + `UnrarKit` + `SWCompression` out of extension-linked `TamalockCore` into Runner-only `TamalockAppleBridge` (keeping the existing zero-dependency streaming ZIP + PDFKit cover extractor in `TamalockCore` so `<25 MB` Apple extensions stay lean).
   - Move the 5 unused-in-app `VaultManager.swift` admin methods (`createBox`, `changePassword`, `setBiometricEnabled`, `deleteBox`, `importEncryptedArchive`) into a test-only Swift support target while keeping all 11 `TamalockCoreTests` passing.

---

## Phased Slice Overview

| Pass | Slice | Changes (Direct to Target Layout) | Depends on |
|---|---|---|---|
| **0** | **0** Dependency & Generator Gate | Add & resolve `dart_mappable`, `riverpod_generator`, `auto_route_generator`, `slang_build_runner`, `pigeon`, `shared_preferences`, `flutter_secure_storage`, `audio_metadata_reader`, `html`, `xml`, `subtitle`, `image_size_getter`, `flutter_localizations`, `path`, `meta`, `build_runner` on Dart `3.14.3`; verify `build_runner`, `pigeon`, `flutter analyze`, `flutter test`; audit `dart_ass` RAM-parse support & `audio_metadata_reader` API | none |
| **1** | **1A** Core/Data Bugs, Dead Code & Crypto Seam | Fix `writeTrickplay` & `deleteItems`/`deleteFolder` lock-boundary races; `UpsertItemOp.fromRecord`; remove `package:flutter` from core storage; delete dead `writeItemFile`, `copyDirectoryRecursive`, `createExclusivePrivateFile`, redundant `isLink` pre-checks; add `ChunkedCipherV2.encryptFromReaderWithHash` + `VaultBlobRepository.writeItemFromReaderWithHash`; fix `ComicReaderSessionManager` 3 bugs; fix `VaultMetadataSyncCoordinator` case/async leaks; fix `LocalVaultRepository` null-bangs & subtitle cap; fix `EncryptedMediaSession` `libmpv` leak & `VideoController` orphan; guard `main.dart` init | 0 |
| **1** | **1B** UI Bugs & Synthetic Fallbacks | Render `errorMessage` in workspace, box browser, and audio player; cancel leaked drag session on `loadThumbnail` throw; close `BoxSettingsView` on external box delete; `playQueue` progress flush + O(1) track check + safe post-frame `artworkBytes` zeroization; remove hash-based fake waveform; replace `SyntheticMangaPageCard` fallback with error + Retry tile; `ShareTargetViewModel` `_isSaving` reset; cache/zeroize inline SVG & Vision bytes; fix `_PhotoImageContent.build` LRU mutation; instance-scoped `_NativePageContextMenuRegistry`; fix `'Lock Box'` / `'Tamalock 2.0'`; `_disposed` guards in `WorkspaceViewModel` & `SettingsViewModel`; pass `fold: fold` in `workspace_view.dart:334` | 0 — parallel-safe with 1A |
| **2** | **2A** Pure-Dart `lib/core/` Models, Parsers & Storage Split | Create `@MappableClass()` models in `lib/core/models/` (zero Flutter/UI imports, wire-compatible vectors); replace custom audio/HTML/SVG/subtitle/XML/image-size parsers in `lib/core/media/`; decompose `TamalockBundleStore` (2,374L) into `BoxLockCoordinator`, `BoxLifecycleStore`, `BoxItemStore`, `BoxMetadataMutator`, `BoxSidecarStore` & fold `AtomicFileIo` facade | 1A, 1B |
| **2** | **2B** Pigeon Schemas, `shared_preferences` & `flutter_secure_storage` | Define `pigeons/*.dart` & generate Dart + Swift + Kotlin + Windows C++ + Linux GObject bindings; build `lib/platform/` thin typed clients; migrate `AppPreferences` to `shared_preferences` + `dart_mappable` (legacy migration) and Windows/Linux `BoxLabels` to `flutter_secure_storage` + `dart_mappable` (legacy migration) | 2A |
| **2** | **2C** Riverpod 3 & Narrow Vault Providers | Expose `@Riverpod(keepAlive: true)` providers directly over `lib/core/storage/` + the 4 real `lib/features/vault/` orchestrators; delete `AppDependencies`, `LockVaultUseCase` dual wiring, and 1,569L `MockVaultRepository` (migrate all 15 test suites to narrow fakes / real temp-dir store); migrate feature controllers & views directly into `lib/features/*` (`MediaTransportBinding`, `MediaClipStore`, `ZeroizingLruByteCache`, shared biometric unlock & box menu; decompose `BoxBrowserView` & `VaultAudioPlaybackController`) | 2B |
| **2** | **2D** `auto_route` & Route-Scoped Lockout | Build `lib/app/app_router.dart` (`@AutoRouterConfig`): `BoxUnlockedGuard` (entry) + `RouterLockoutEffect` (`appRouter.removeWhere` per `BoxRouteScope`) + `BoxModalLockoutObserver` + `showBoxScopedModal`/`showBoxScopedDialog` (closes all 5 unguarded dialogs); `CustomRoute(opaque: false)` Hero viewers; unified responsive `Workspace`<->`Settings` layout (`⌘,` idempotent); clean `MediaGalleryView`; delete `lib/ui/core/`, `lib/domain/`, `lib/data/`, `lib/reader/` | 2C |
| **2** | **2E** Declarative RAM-Only Work Layer | Build `lib/features/work/` (`VaultWork`: `ImportStagedFiles`, `TransferItemsBetweenBoxes` over `encryptFromReaderWithHash` with zero temp files + preserved EXIF/bookmarks/progress, `SaveSharedItems`) queued per box & auto-aborted on lock; keep `VaultExternalDragExporter` independent (OS-pull) sharing `ImportStagingCleaner` & lock-abort | 2D |
| **3** | **3A** Native Pigeon Wiring, C++ JSON Removal & Apple Slimming | Wire iOS/macOS Swift, Android Kotlin, Windows C++, and Linux GObject runners to Pigeon; delete all ~850–950L of hand-rolled C++ JSON & custom prefs/labels from Windows & Linux; lift ~550L shared Apple code into `TamalockAppleBridge`; add `next/previousTrackCommand`; move `ComicArchiveSession`/`UnrarKit`/`SWCompression` to Runner-only `TamalockAppleBridge`; move 5 unused `VaultManager.swift` admin helpers to Swift test support | 2E — parallel-safe with 3B |
| **3** | **3B** `slang` Per-Feature Localization | Add per-feature `*.i18n.json` (English baseline) + `lib/app/error_formatter.dart` + `TranslationProvider` replacing all hardcoded UI/dialog/error/sort/snackbar strings | 2E — parallel-safe with 3A |
| **3** | **3C** Verification, Live UI Check & Fresh Review | Full `dart format`, `flutter analyze`, `flutter test`, `tamalock_native_ffi` `dart test`, `swift test`, macOS + iOS Simulator debug builds & live 7-Principle Liquid Glass visual check, static invariant checks, and multi-pass `fresh-context-review` to 0 blocking issues | 3A, 3B |

---

## Per-Pass Verification Gates

- **Pass 0:** `flutter pub get && dart run build_runner build --delete-conflicting-outputs && dart run pigeon --version && flutter analyze && flutter test`
- **Pass 1:** `dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test && (cd packages/tamalock_native_ffi && dart test)`
- **Pass 2 (per sub-slice):** Scoped `build_runner` + `flutter analyze` + `flutter test` on affected tests; `ProviderContainer.test(...)` controller tests, widget rebuild-isolation test for 1s audio ticks, lockout modal tests for all 5 previously unguarded sites, resize & repeated `⌘,` tests, dual concurrent import/transfer tests, zero-temp-file spy test.
- **Pass 3 (final gate):**
  - `dart format --output=none --set-exit-if-changed lib test`
  - `flutter analyze` (0 issues)
  - `flutter test` (all green)
  - `(cd packages/tamalock_native_ffi && dart test)`
  - `swift test --package-path ios/Packages/TamalockCore`
  - `flutter build macos --debug` + iOS Simulator debug build & live visual verification against `docs/agent/design-tokens-layout-and-audit.md`
  - Static invariant checks: zero `package:flutter` in `lib/core/`; zero `readAsBytes`/`writeAsBytes`/`.copy(` in `lib/`; zero `ChangeNotifier`/`_safeNotify`/`VaultLockoutGuard`/`BoxDialogLockoutGuard`/`AppDependencies`/`MockVaultRepository`; zero dead MethodChannel handlers (`visionIsSupported`, `showDictionaryLookup`, `setIosDragRegions`); zero `UnrarKit`/`SWCompression` in extension-linked `TamalockCore`.
  - Multi-pass `fresh-context-review` until 0 blocking issues remain.
  - Android, Windows, and Linux native runner builds verified via GitHub Actions 6-Platform CI on PR push.

---

## Target Directory Structure (`lib/`)

```text
lib/
  main.dart                         thin entrypoint -> ProviderScope + TranslationProvider + TamalockApp
  core/                             pure Dart (zero package:flutter, zero Riverpod)
    models/                         @MappableClass shared models (vault, preferences, labels, work, media, subtitles)
    crypto/                         UNCHANGED crypto core (+ ChunkedCipherV2.encryptFromReaderWithHash)
    storage/                        BoxLockCoordinator, BoxLifecycleStore, BoxItemStore, BoxMetadataMutator, BoxSidecarStore, VaultBlobRepository, VaultMetadataStore, VaultKeySlotManager, BiometricSeedStore, NativeFileHandles, BundlePaths, ExportFilenameSanitizer
    vault/                          metadata_log, vault_index
    media/                          audio metadata/waveform helpers, trickplay_pack, encrypted_cbz_reader, subtitle parsing, offline_document_sanitizer
    cache/                          zeroizing_lru_cache
  platform/                         Pigeon-generated APIs + thin OS clients + cross_platform_pdf_reader, cross_platform_image_decoder, encrypted_media_server, trickplay_sprite_generator, import_staging_cleaner, desktop_drop_service, share_target_service, vault_external_drag_exporter
  features/                         one folder per feature (model / repository / controller / view / *.i18n.json)
    vault/                          narrow Riverpod providers + BoxCatalogController, VaultMetadataSyncCoordinator, ComicReaderSessionManager, StagedMediaMetadataEnricher
    work/                           sealed VaultWork + RAM-only queued WorkRunner & WorkController
    settings/
    workspace/
    box_auth/
    box_browser/
    box_settings/
    media_playback/                 MediaTransportBinding, MediaClipStore, EncryptedMediaSession, audio_player, video_player
    photo_viewer/
    media_gallery/
    manga_reader/
    file_viewer/
    share_target/
  app/                              where features meet (nothing imports app/)
    app_router.dart                 @AutoRouterConfig + BoxUnlockedGuard + RouterLockoutEffect + BoxModalLockoutObserver
    app_shell.dart                  TamalockApp, theme, fold continuity observer, lock effects
    error_formatter.dart            typed error -> slang localized copy
    theme.dart
```
