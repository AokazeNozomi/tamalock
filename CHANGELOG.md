# Changelog

All notable changes to **Tamalock** are documented in this file.
Release descriptions in GitHub Releases are generated automatically from matching sections here via `.github/scripts/generate_release_body.py`.

## [0.6.1]

- **iOS & macOS Files App Integration**: Fixed the File Provider UI extension point (`com.apple.fileprovider-actionsui`), aligned all 6 Apple extension bundle versions (`CFBundleShortVersionString` / `CFBundleVersion`) with the host app (`Generated.xcconfig` wired into iOS extension targets), and hardened `FileProviderDomainSync` so registered box domains persist across app restarts, surface errors via `OSLog`, and reliably clear stale cached contents on lock/reboot via opaque UUID-only dirty markers
- **iOS & macOS Share Sheet Integration**: Replaced narrow Share Extension activation rules with a `SUBQUERY` rule supporting files, images, videos, audio, PDFs, Live Photos, plain text, and URLs; fixed `StreamingShareImporter` handling of `public.file-url` items, offline URL/text note staging, symlink/error propagation, and bounded memory fallbacks; and added `com.apple.security.files.user-selected.read-only` to macOS Share Extension entitlements
- **Sideloaded / Re-Signed Apple Builds**: Added `AppleContainerIdentity` runtime resolution of App Group and Keychain Access Group identifiers (`ALTAppGroups`, embedded provisioning profiles, and document-group fallbacks) so extensions share vault/session containers cleanly on re-signed iOS builds
- **Android Files App (SAF)**: Advertised `Root.FLAG_SUPPORTS_IS_CHILD` and implemented cycle-safe, locked-box-safe `isChildDocument` validation in `TamalockDocumentsProvider` with unit test coverage

## [0.6.0]

- **Architecture Overhaul**: Migrated state management to Riverpod 3 (`@riverpod`), navigation to typed `auto_route` with box-lockout guards, core models to `dart_mappable`, localization to per-feature `slang`, and native bridges to typed Pigeon APIs
- **Native Modularization & Unified Crypto**: Unified canonical C11 Argon2id across Dart FFI and Apple SwiftPM, modularized Apple (`SharedRunner`), Android Kotlin, Windows C++, and Linux C++ platform bridges, and replaced `openComicSession` with memory-bounded `openComicArchive`
- **Content Viewing & UX Upgrades**: Added standalone wide **New Collection** toolbar button, aligned 11-format comic/archive image support (including GIF, AVIF, HEIC, and TIFF), live playback timestamps in the Clip Bookmarks popover (`liquid_glass_suite` `52b9d6fc`), wall-clock sleep timer badge, and RAM-loopback encrypted subtitle streaming (zero disk writes)
- **Reliability & Security Hardening**: Fixed multi-box work queue FIFO & unwind serialization, `MpvTrackBridge` serialized subtitle loading & `secondary-sid` reset, video delete rollback & feedback, `IoWorker` isolate lifecycle, WebVTT cue-ID parsing, Windows/Linux staging & dispatcher atomicity, and expanded Dart, Swift (real CB7/CBR), Android, and portable C++17 test suites

## [0.5.3]

- Added whole-box SHA-256 duplicate import prevention across Dart and Swift `TamalockCore`, with lazy legacy hash backfill, duplicate skip SnackBar notices, sidecar/subtitle preservation on cross-box moves, and zero-plaintext storage
- Fixed iOS/iPadOS single-image drags lifting the entire screen and blocking drag-to-subfolder moves by removing the root-view `UIDragInteraction` hijack and centering bounded drag card previews
- Added direct external file/image drop-in on iOS/iPadOS (`UIDropInteraction`), upgraded macOS drop-in for `NSFilePromiseReceiver` (Photos.app) and raw images, and added locked-box drop fallback to **Save to Tamalock** (with obscured-route drop suppression and ephemeral staging cleanup)
- Added cross-platform clipboard paste (**Paste** in the import menu and `Cmd+V` / `Ctrl+V`) across iOS/iPadOS, macOS, Android, Windows, and Linux for copied files and images (strictly ignoring plain clipboard text)
- Sped up CI and Release pipelines via a shared reusable `_platform-pipeline.yml`, parallel Linux/Android jobs, a single `macos-latest` runner, dependency caching, and Node 24 pinned actions

## [0.5.2]

- Fixed black flashes during photo open Hero animations by sharing a canonical `720px` `VaultThumbnailImageProvider` across masonry tiles, Hero shuttles, and `PhotoViewerView`, keeping a single `gaplessPlayback` `Image` element across thumbnail-to-full-resolution handoffs, and matching `BoxFit.cover` during Hero flight
- Automated GitHub Release descriptions from `CHANGELOG.md` (with annotated tag and git commit history fallbacks) so every release lists what changed

## [0.5.1]

- Added directional slide transitions when opening and exiting folders in the box browser
- Upgraded photo opening with full-size aspect-ratio Hero transitions, a non-sliding fade backdrop, instant cached thumbnails, and crisp 1:1 Retina rendering (plus higher-resolution 720px Apple import thumbnails)
- Fixed yellow debug underline bars briefly appearing on the photo title pill during details popover dismissal
- Automatically trigger Face ID / biometric unlock on **View Contents** when biometric unlock is enabled for a box, falling back to the password sheet on cancel or error
- Fixed two-finger pinch-to-zoom on photos inside swipeable/dismissible viewers
- Fixed **Export Box** on iOS/macOS by registering `.tamalock` package UTIs (`UTExportedTypeDeclarations` / `CFBundleDocumentTypes`), adding swipe-dismiss picker completion guards, and showing an export busy indicator
- Fixed **Box Settings** Back and Delete buttons becoming unresponsive due to a lingering root overlay barrier during route transitions, and updated `liquid_glass_suite` to `dde9368` (iOS 27.2 vibrancy, sidebar, and tab refinements)

## [0.5.0]

- Upgraded photo, mixed media gallery, comic/manga, video, and audio viewers (finger-tracking manga page turns, zoomable viewport, double-tap seek, playback speed/audio track/aspect controls, encrypted trickplay scrubbing, and floating `AudioMiniPlayerBar`)
- Added internal drag-and-drop into folders, breadcrumbs, and collections, cross-box copy/move transfers, and external drag-out across macOS, iOS/iPadOS, Windows, Linux, and Android
- Added an offline, RAM-only Markdown, HTML, SVG, JSON, CSV, and text file viewer with fail-closed sanitization blocking remote network/file fetches
- Hardened single-handle TOCTOU-free POSIX and Win32 atomic file I/O, encrypted buffer zeroization, lock-epoch revocation, and cross-box transfer guards
- Migrated UI kits to external `AokazeNozomi/liquid_glass_suite` packages and completed a 3-pass architecture cleanup and test reorganization

## [0.4.1]

- Pinned the floating sidebar toggle in place across narrow and wide layouts
- Upgraded the search bar to morph cleanly from its pill button with automatic focus and a concentric close orb
- Added hold-and-drag menu item selection and standardized Liquid Glass button menus across the workspace and media viewers

## [0.4.0]

- **Apple iOS 26/27 Liquid Glass Menu & Morphing Parity**: Rebuilt `GlassMenu` and `GlassMorphOverlayFrame` against Apple's native iOS 27.2 SwiftUI/UIKit components—whole-pill in-place morphing for the grouped `[Filter & Sort | Search | •••]` bar (replacing the entire pill cleanly with zero ghost glass), single-body corner-anchored morphing for standalone orbs, `GlassMenuSectionHeader` (`Sort` and `Filter` sections), leading checkmark + icon alignment, `30pt` continuous superellipses, and subtle luminous sheen on prominent sapphire buttons.
- **Auth Form & iPad Fixes**: Fixed inherited `filled: true` double-boxes inside `GlassTextField`, restored the `Show password` / `Hide password` toggle alongside an un-squished concentric `38×38` circular Face ID button in `GlassPasswordField`, and removed the non-interactive `"On This iPad"` storage pill when local-only.
- **Zero-Plaintext Camera Capture**: Added native camera capture (`captureFromCamera`) on iOS/iPadOS (`UIImagePickerController`, photo & video) and Android (`TakePicture` via private `FileProvider`) staging directly into private ephemeral storage—never touching the public Photos/Gallery roll.
- **Redesigned Empty Box & Empty Folder Screen**: Replaced the single `"Import Files"` link with Liquid Glass `Photo Library`, `Camera`, and `Files` action buttons (plus `Camera` in the top-right import menu and `Files` + `New Folder` on desktop).

## [0.3.0]

- Redesigned photo masonry with borderless photography, zoom-responsive gutters & superellipse corners, borderless tabular video durations, softened comic overlays, and top-chrome bleed
- Added **3A Soft Blur** multi-image folder collages (`1`–`4` sort-ordered covers) directly inside the masonry grid with zero glass-on-glass under floating chrome
- Upgraded **Filter & Sort** to a concentric `GlassPopover` with 6 sort modes (`Newest`, `Oldest`, `Name A–Z`, `Name Z–A`, `Size`, and encrypted CRDT **Manual** drag-to-reorder) + wrapped type filter pills
- Fixed `GlassMenu` and `GlassPopover` trigger handoff so originating buttons dissolve cleanly into the SDF metaball morph and spring back with recoil
- Added macOS/desktop trackpad pinch-to-zoom (`PointerPanZoomUpdateEvent`) + selection haptics alongside two-finger touch pinch

## [0.2.0]

- Migrated back to `liquid_glass_renderer` via `packages/liquid_glass_kit` with live selectable **Regular** and **Clear** optical profiles in Settings
- Fixed Face ID / biometric box create & unlock crash on unmodifiable platform byte buffers
- Upgraded folder cards to concentric Liquid Glass preview trays with recursive thumbnail previews
- Polished concentric superellipse geometry across folders, media tiles, duration pills, and floating sidebar

## [0.1.0]

- Initial cross-platform release of Tamalock — offline-first post-quantum encrypted vault (`Argon2id` + `ML-KEM-1024/X25519` + 64 KiB `AES-256-GCM`) with Apple iOS 26/27 Liquid Glass UI across macOS, iOS/iPadOS, Android, Windows, and Linux.
