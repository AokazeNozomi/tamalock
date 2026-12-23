# Tamalock Locked-In Production Architecture & Phased Plans

Extracted verbatim from root `AGENTS.md`. See also `docs/plans/README.md`.

## 8. Locked-In Production Architecture & Phased Plans (`docs/plans/`)

All architectural decisions below are user-approved and govern production implementation across Phases 0–6 (see `docs/plans/README.md` for the full roadmap):

0. **Reusable Standalone Widget Libraries (`packages/liquid_glass_kit`, `packages/liquid_glass_media`, `packages/manga_reader_kit` — Phase 0)**:
   - Monorepo Dart workspace inside `tamalock/packages/` (zero imports from `tamalock`, reusable via Git `path:` by Tamalock, the Manga App, and the Backup Converter), built on `package:material_ui` and re-exporting `liquid_glass_renderer` types cleanly.
   - **Full Light + Dark Liquid Glass parity** via `GlassThemeExtension` + brightness-aware `GlassPresets` (visually verified in the standalone `example/` Gallery app on Metal Impeller before completing Phase 0).
   - **`packages/liquid_glass_kit/`**: Core Liquid Glass chrome, Light+Dark tokens/presets, morphing menus, modals, `.insetGrouped` cards, switches, forms, adaptive/fold engine (`AdaptiveLayoutSpec` + `FoldPostureGeometry`), masonry/multi-select, domain-neutral `GlassIcons`, and Manga/Converter utilities (`GlassDropZone`, `GlassStepProgressCard`, `GlassEmptyState`, `GlassSearchBar`, `GlassActionSheet`, `FloatingProgressPill`, `MorphedNestedTreePicker`).
   - **`packages/liquid_glass_media/`**: `LiquidGlassVideoScrubber` (selected-clip-only span), 1B Studio Audio Crystal Dock & waveform, `SyncedLyricsView`, Zero-Tab D1 `DualCaptionsMenu`, and Tabletop/Book-Pose `[Clips | Transcript]` `MediaSplitDeck`.
   - **`packages/manga_reader_kit/`**: Pluggable `ComicPageSource`, `SpreadLayoutEngine`, Book-Leaf scrubbers, `ReaderSettingsPopover`, `[Title ⌄]` Bookmarks pill, Tabletop `[Chapters | Bookmarks | Pages]` (6-col pinch 4–8), single-page `super_context_menu`, and OCR/Furigana overlay slots.
1. **Dart Core + Minimal Swift Mirror (Enforced by Cross-Language Golden Test Vectors)**:
   - The Flutter app owns the primary **Dart vault core** (`lib/core/`) plus all archive/media parsing (`CBZ`/`CBR`/`CB7`/`PDF`, audio/video, subtitles).
   - A minimal **Swift mirror** (`ios/Packages/TamalockCore`, shared by iOS & macOS) implements **only** Vault Crypto + `.tamalock` Bundle I/O + Encrypted Metadata for memory-capped native Share and FileProvider extensions (`<25 MB` RAM).
   - Deterministic JSON/hex golden test vectors (`test/vectors/pq_vault_vectors.json`) run in **both** `flutter test` and `swift test` to guarantee byte-for-byte parity.
2. **Full Hybrid Post-Quantum Vault Format (Zero Legacy Format, Zero Plaintext Names)**:
   - `Argon2id` password slot + `ML-KEM-1024 + X25519` hybrid key-wrapping slots (biometrics & future sync/sharing) + `HKDF-SHA-512` subkeys + 64 KiB chunked `AES-256-GCM`.
   - Directory-bundle `.tamalock` package (`manifest.tml`, `items/<uuid>.tmi`, `thumbs/<uuid>.tmt`, `subs/<uuid>.tms`, `meta/<device-uuid>.tmm`) using per-device encrypted CRDT/LWW metadata logs for conflict-free iCloud Drive sync.
   - **Strict Zero-Plaintext Invariant**: File names, folder names, nested folder paths, collections, chapters, bookmarks, clip labels, and EXIF are **never** stored in plaintext on disk or in iCloud paths. Search indexes and unlocked FileProvider item trees live strictly in RAM and are wiped on Lock / Lock on Fold.
3. **Platform Rollout**:
   - **Phases 1–5**: **iOS / iPadOS / iPhone Duo + macOS together** (including native SwiftUI Liquid Glass Share Extensions + FileProvider / Finder integration on both iOS and macOS).
   - **Phase 6**: **Android (including Z Fold / Pixel Fold), Windows, and Linux**.
4. **On-Device & AI Intelligence Pipelines**:
   - **Transcription**: Downloadable local `whisper.cpp` (Metal/CoreML on Apple, CPU/GPU cross-platform) in On-Device Mode + Whisper-compatible API in AI Mode.
   - **Vertical Japanese (`縦書き`) Manga OCR, Furigana & Translation**: Downloadable On-Device Manga Pack (`comic-text-detector` + `manga-ocr` CoreML/ONNX + offline `JMdict` Furigana + Apple `Translation`), paired with native Apple VisionKit for Subject Lifting (`Lasso`), horizontal Live Text, and Dictionary Look Up.
   - **AI Mode Payloads**: Supports benchmarking both **cropped speech bubbles** and **full-page context** (with one-time privacy notice and EXIF/filename stripping) to evaluate cost vs translation quality.
