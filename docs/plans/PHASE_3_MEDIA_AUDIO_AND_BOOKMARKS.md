# Phase 3 Plan — Encrypted Audio Player, Clip & Page Bookmarks, Dual Subtitles & Manga/Photo Reader Upgrades

**Goal**: Deliver the complete cross-platform encrypted media playback and reading suite in strict **3-Layer MVVM + Repository** architecture (`lib/ui/features/{audio_player,video_player,manga_reader,photo_viewer}`), consuming `package:liquid_glass_media` and `package:manga_reader_kit`, with **zero plaintext temp files**, **iOS/iPadOS/iPhone Duo Fold Postures + macOS parity**, and **live screenshot approval** at completion.

---

## 1. Locked-In Phase 3 Decisions

1. **Comic/Manga Archive Engine**:
   - **CBZ / ZIP**: Pure-Dart random-access ZIP reader (`lib/core/archive/encrypted_cbz_reader.dart`) operating directly over `ChunkedCipherV2` encrypted byte-range reads (zero plaintext temp files on disk!), parsing EOCD/Central Directory, nested chapter folders, `ComicInfo.xml`, and image dimensions lazily with a bounded 14-page RAM LRU cache.
   - **PDF**: Native Apple `PDFKit` on both **iOS/iPadOS & macOS** via `ApplePlatformBridge` (`pdfOpenFromBytes` / `pdfRenderPage`) operating strictly on in-memory `Data` buffers (zero temp files).
   - **CBR / CB7**: Existing Swift bridge on Apple (`NativeComicSessionService`, extended to macOS if available; pure-Dart/FFI cross-platform expansion deferred to Phase 6).
2. **Background Audio & Lock-Screen Privacy**:
   - Support background audio playback (`UIBackgroundModes: audio` on iOS/iPadOS + `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` on iOS & macOS via `ApplePlatformBridge`).
   - **Redacted by default**: Lock Screen / Control Center displays generic `"Tamalock Audio"` with monochrome padlock artwork unless the user enables **`Settings → Security → Show Media Info on Lock Screen`** (persisted in `AppPreferences`, default `false`).
   - Locking the active box (or `Lock All` / `Lock on Fold`) immediately pauses playback, clears `MPNowPlayingInfoCenter`, tears down the loopback server, and wipes RAM buffers.
3. **Native Tap-and-Hold Page Context Menu (Swift `UIContextMenuInteraction` + Smoked-Crystal Desktop Menu)**:
   - On iOS/iPadOS, `ApplePlatformBridge.swift` hosts a native `UIContextMenuInteraction` that snapshots and lifts **only** the pressed single-page `CGRect` with genuine Apple spring physics + SF-Symbol `UIMenu` (zero Rust/Cargokit overhead, zero swipe/pinch interference); on macOS/desktop, right-click & long-press open the pointer-anchored smoked-crystal `showLiquidGlassContextMenu`.
   - In double-page mode displaying two split portrait images side-by-side, **each portrait page owns its own `ContextMenuWidget`** so holding lifts **only that single page**; wide spreads lift as one spread.
   - Strictly 3 actions: **`Bookmark Page`**, **`Set as Wide Spread`** (shown in double-page mode only), and **`Export Page…`** (zero duplicate `Copy`/`Translate`).
4. **Manga Reader Settings Persistence Scope**:
   - **App-wide global defaults** in `PreferencesRepository` (`AppPreferences`): `mangaPagesGridColumns` (`4 ↔ 6 ↔ 8`, default `6`), `readerPillarbox`, `readerBackdrop`, `readerPageFilter`, `readerCropBorders`, `readerPageTurn`, `readerTapZonePreset`, `readerInvertTapZones`, `readerAlwaysShowPageNumber`.
   - **Per-book CRDT overrides** in encrypted `meta/<device>.tmm`: current `pageIndex`, `readingDirection`, `layoutMode`, `offsetFirstPage`, `PageBookmark`s, and per-page `WideSpreadOverride`s (new CRDT LWW table in `VaultIndexInMemory` + `MetadataLog`).
5. **Embedded Audio Artwork & Real Peak Waveforms**:
   - Pure-Dart/native metadata extraction on import parses embedded album art (`ID3` APIC, MP4 `covr`, FLAC `PICTURE`, Vorbis/Opus `METADATA_BLOCK_PICTURE`) into encrypted `thumbs/<uuid>.tmt` and stores duration + 96-bar normalized peak waveform amplitudes in encrypted item metadata (with lazy fallback for existing items).
6. **Zero `part` Files, Zero `Widget _build*` Helpers, & Mandatory Live Screenshot Review**:
   - All new features follow `lib/ui/features/<feature>/{view_models,views}` with constructor-injected Repositories/Use Cases and immutable state snapshots.
   - Before committing Phase 3, capture and present live Impeller + Flutter GPU screenshots across **iPhone Duo Fold Postures (Folded Cover, Unfolded Portrait, Tabletop, Book Pose)**, **iPad Pro**, and **Light & Dark** modes for explicit user approval.

---

## 2. Feature & Architecture Breakdown

### Milestone 3.1 — CRDT Data Layer Extensions, Audio Metadata & Archive Engine
- **CRDT & Repository Extensions**:
  - Add `WideSpreadOverride` LWW table to [metadata_log.dart](../../lib/core/vault/metadata_log.dart), [vault_index.dart](../../lib/core/vault/vault_index.dart), and [tamalock_bundle_store.dart](../../lib/core/storage/tamalock_bundle_store.dart).
  - Expose `listPageBookmarks`, `upsertPageBookmark`, `deletePageBookmark`, `listClipBookmarks`, `upsertClipBookmark`, `deleteClipBookmark`, `wideSpreadPagesForItem`, `setWideSpreadOverride`, `listSubtitlesForItem`, and `importSubtitleTrack` on [vault_repository.dart](../../lib/data/repositories/vault_repository.dart), [local_vault_repository.dart](../../lib/data/repositories/local_vault_repository.dart), and [mock_vault_repository.dart](../../lib/data/repositories/mock_vault_repository.dart) (with realistic seeded audio, video clips, sidecar `.lrc`/`.ass` subs, and multi-page comic chapters in `MockVaultRepository` for live preview & tests).
  - Extend [app_preferences.dart](../../lib/domain/models/app_preferences.dart) & [preferences_repository.dart](../../lib/data/repositories/preferences_repository.dart) with `showMediaInfoOnLockScreen` (`false` default) and global LG1 reader defaults.
- **Pure-Dart Random-Access Encrypted CBZ/ZIP Reader** (`lib/reader/encrypted_cbz_reader.dart`):
  - Reads ZIP EOCD + Central Directory via `VaultRepository.readItemRange(...)` (zero full-archive RAM copy, zero temp files!), decompresses individual pages on demand (`zlib` deflate / store), extracts chapter TOC from nested directories / `ComicInfo.xml`, and parses JPEG/PNG/WebP/GIF headers for natural page dimensions.
- **Native Apple PDFKit + Now Playing Bridge**:
  - Add `pdfOpenFromBytes` / `pdfRenderPage` / `pdfClose` and `updateNowPlaying` / `clearNowPlaying` (+ `MPRemoteCommandCenter` callbacks) to [ApplePlatformBridge.swift](../../ios/Runner/ApplePlatformBridge.swift) and [ApplePlatformBridgeMac.swift](../../macos/Runner/ApplePlatformBridgeMac.swift), plus `UIBackgroundModes: audio` in `ios/Runner/Info.plist`.
- **Audio Artwork & Waveform Extractor** (`lib/core/media/audio_metadata_extractor.dart`):
  - Pure-Dart header parser for `ID3v2` (APIC), `FLAC` (`PICTURE` + `STREAMINFO`), `MP4`/`M4A` (`covr`), and `OGG`/`Opus` (`METADATA_BLOCK_PICTURE`) + compact 96-bar waveform sampler.

### Milestone 3.2 — Encrypted Audio Player (1B Studio Crystal Dock + Fold Splits)
- New MVVM feature `lib/ui/features/audio_player/`:
  - `view_models/audio_player_view_model.dart`: Manages `media_kit` `Player` streaming from `EncryptedMediaLoopbackServer`, `SubtitleParser` primary (`①`) + secondary (`②`) synced cues (`.lrc`/`.srt`/`.vtt`/`.ass`), `ClipBookmark` CRUD + `A–B` loop enforcement (`<100 ms`), playback speed (`0.5×`–`2.0×`), and redacted/visible `NowPlaying` sync.
  - `views/audio_player_view.dart`: Composes `AudioStudioDock`, `SyncedLyricsView`, `DualCaptionsMenu`, and `MediaSplitDeck` from `package:liquid_glass_media`:
    - **Wide (`>= 780pt` & aspect `>= 1.15` / Book Pose / iPad / macOS)**: Approved 1B Studio 2-pane stage (hero artwork + title + Saved Clips left; centered dual-line synced transcript right; cleanly split across vertical hinge in Book Pose) above full-width crystal waveform + dead-center (`Stack`-aligned) transport dock + `1×` speed pill.
    - **Compact (`< 780pt` / Phone / Duo Cover & Portrait)**: Stacked artwork + centered lyrics above compact Studio Crystal Dock.
    - **Tabletop (Horizontal Half-Fold)**: HIG top-left Close `[✕]` + artwork & centered lyrics above hinge; switchable `[Clips | Transcript]` + `[Bookmark | Captions | Mute]` + dead-center crystal waveform dock below hinge.
    - **Selected-Clip-Only Progress Highlight**: Only the active/selected clip renders on the waveform bar.
- Wire `VaultItemKind.audio` in [workspace_view.dart](../../lib/ui/features/workspace/views/workspace_view.dart) to open `AudioPlayerView`, and upgrade Masonry Audio Tiles (`1:1`, artwork/waveform fallback, duration pill, subtle captions badge, up to 6 columns on iPad).

### Milestone 3.3 — Video Player Upgrade (Dual `libmpv` Subtitles, Clip Bookmarks & Fold Splits)
- Migrate monolithic `lib/screens/video_player_screen.dart` (`739` lines) into lean MVVM `lib/ui/features/video_player/`:
  - `view_models/video_player_view_model.dart`: Drives `media_kit` (`libmpv` + `libass`) with **dual subtitle tracks** (`--sid` primary bottom + `--secondary-sid` secondary top via `NativePlayer.setProperty`), sidecar/imported `.ass`/`.ssa`/`.srt`/`.vtt` encryption into `subs/<uuid>.tms`, `ClipBookmark` persistence + `A–B` looping, and `More Languages…` hook for Phase 4.
  - `views/video_player_view.dart`: Consumes `DualCaptionsMenu` (zero-tab `①`/`②`), `LiquidGlassVideoScrubber` (highlighting **only the selected clip** + borderless `A–B Looping` indicator), and `MediaSplitDeck` (`[Clips | Transcript]`, zero filmstrip):
    - **Flat Fullscreen**: Edge-to-edge video, HIG top-left Close `[✕]`, top-right `[Bookmark | Captions | Mute]` morph platter, bottom `LiquidGlassVideoScrubber`.
    - **Tabletop & Book Pose**: Clean video + HIG top-left Close `[✕]` on primary half; switchable `[Clips | Transcript]` + `[Bookmark | Captions | Mute]` + dead-center crystal transport dock on secondary half.

### Milestone 3.4 — Manga Reader Upgrade (`super_context_menu`, `manga_reader_kit` & Fold Splits)
- Upgrade `packages/manga_reader_kit`:
  - Integrate **`super_context_menu`** inside `MangaPageContextMenu` so each individual portrait page in double-page mode lifts independently with native `UIContextMenuInteraction` (`Bookmark Page`, `Set as Wide Spread` in double-page mode only, `Export Page…`), while wide spreads lift as one.
  - Ensure `AdaptiveMangaReader` supports app-wide persisted `pagesGridColumns` (`4 ↔ 6 ↔ 8`, pinch-to-zoom) and Tabletop `[Chapters | Bookmarks | Pages]` (`Chapters` spoiler-free default).
- Migrate monolithic `lib/screens/manga_reader_screen.dart` (`1,191` lines) into lean MVVM `lib/ui/features/manga_reader/`:
  - `view_models/manga_reader_view_model.dart`: Connects `EncryptedArchiveComicSource` (pure-Dart CBZ + native Apple PDFKit + Swift CBR/CB7), global `ReaderSettingsController` defaults (`PreferencesRepository`), and per-book CRDT progress / `PageBookmark`s / `WideSpreadOverride`s (`VaultRepository`).
  - `views/manga_reader_view.dart`: Thin wrapper mounting `AdaptiveMangaReader` from `package:manga_reader_kit` + Phase 4 intelligence slot hooks (`[Translate / Furigana ⌄]` + `[Lasso | Live Text]`).

### Milestone 3.5 — Photo Viewer Upgrade (Tabletop & Book Pose + MVVM)
- Migrate `lib/screens/photo_viewer_screen.dart` (`409` lines) into lean MVVM `lib/ui/features/photo_viewer/`:
  - `view_models/photo_viewer_view_model.dart`: Bounded in-memory photo cache, EXIF & Collections lookup, share/export, delete.
  - `views/photo_viewer_view.dart`:
    - **Flat**: Edge-to-edge `InteractiveViewer` photo, HIG top-left Back `[<]`, top-right `[Info | Share | Trash]` platter with morphed EXIF/Collections inspector, bottom-right `[Lasso | Live Text]` slot ready for Phase 4.
    - **Tabletop & Book Pose**: Clean propped/left-pane photo + HIG top-left Back `[<]` & top-right `[Share | Trash]`; lower/right pane renders `.insetGrouped` EXIF Details & Collections + `[Lasso | Live Text]` + `< Previous | N / Total | Next >` bar (zero filmstrip).
- Add **`Show Media Info on Lock Screen`** toggle to `Settings → Security` ([settings_sections.dart](../../lib/ui/features/settings/views/settings_sections.dart)).
- Retire obsolete Phase 3 mocks (`audio_player_explorer.dart`, `video_bookmarks_explorer.dart`, `mock_video_player_sheet.dart`, `fold_states_explorer.dart`, `fold_states_remaining_explorer.dart`) and legacy monolithic screens (`lib/screens/{photo_viewer,video_player,manga_reader}_screen.dart`).

---

## 3. Verification & Visual Approval Gate

1. **Automated Tests**:
   - Pure-Dart CBZ reader tests (nested folders, `ComicInfo.xml`, random-access encrypted range reads, zero temp files).
   - Audio metadata extractor tests (`ID3`, `FLAC`, `MP4` artwork + waveform bars).
   - CRDT `WideSpreadOverride`, `PageBookmark`, `ClipBookmark`, and `SubtitleTrack` persistence & merge tests.
   - ViewModel unit tests for `AudioPlayerViewModel`, `VideoPlayerViewModel`, `MangaReaderViewModel`, `PhotoViewerViewModel` (`A–B` loop logic, selected-clip-only highlight, dual subtitle selection, `4↔6↔8` grid persistence, redacted Now Playing).
   - Widget tests covering Flat, Tabletop, and Book-Pose layouts for Audio, Video, Manga, and Photo viewers in Light & Dark modes.
   - `flutter analyze` (0 issues across root + all 3 packages) · `flutter test` · `swift test` · `flutter build ios --simulator --no-codesign` · `flutter build macos --debug`.
2. **Mandatory Live Screenshot Review**:
   - Capture live Impeller + Flutter GPU screenshots across **iPhone Duo (Folded Cover, Unfolded Portrait, Tabletop, Book Pose)** + **iPad Pro** + **Light/Dark** for **Audio Player**, **Video Player**, **Manga Reader**, and **Photo Viewer**, and present via `html_render` for explicit user approval before committing.
