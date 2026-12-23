# Tamalock — Phased Production Implementation Roadmap

This directory contains the execution-ready production plans for **Tamalock** (`com.aokazenozomi.tamalock`), governed by the design system and architectural invariants in [AGENTS.md](../../AGENTS.md) and [DESIGN_SYSTEM.md](../DESIGN_SYSTEM.md).

---

## Phase Dependency Graph

```mermaid
flowchart TD
    P0["Phase 0: Reusable Widget Libraries (liquid_glass_widgets + adaptive_fold_kit + liquid_glass_media + manga_reader_kit)"]
    P1["Phase 1: PQ Vault Core & Zero-Plaintext Bundle (Dart + Swift)"]
    P2["Phase 2: Unified Adaptive UI, Fold States & macOS App"]
    P3["Phase 3: Encrypted Audio, Bookmarks & Media Readers"]
    P4A["Phase 4A: Native Apple VisionKit (Lasso, Live Text, Look Up)"]
    P4B["Phase 4B: KeigoSub Stateless Transcription & Manga OCR"]
    P5["Phase 5: Apple Native Liquid Glass Extensions (iOS + macOS)"]
    P6["Phase 6: Cross-Platform Expansion (Android, Windows, Linux)"]

    P0 --> P2
    P0 --> P3
    P1 --> P2
    P1 --> P3
    P1 --> P5
    P2 --> P3
    P3 --> P4A
    P3 --> P4B
    P2 --> P5
    P4B --> P6
    P5 --> P6
```

---

## Phase Plans

| Phase | Target Platforms | Plan File | Primary Deliverable |
| --- | --- | --- | --- |
| **Phase 0** *(Done & Migrated)* | Cross-Platform Packages (Dart / Flutter) | [LIQUID_GLASS_WIDGETS_MIGRATION.md](LIQUID_GLASS_WIDGETS_MIGRATION.md) | Standard Liquid Glass primitives powered by **`liquid_glass_widgets: ^1.32.0`** (`GlassThemeData.ios27()`) plus three standalone Dart-workspace Flutter packages (`packages/adaptive_fold_kit`, `packages/liquid_glass_media`, `packages/manga_reader_kit`) with full **Light + Dark** parity and `liquid_glass_renderer` scoped strictly to custom scrub/magnifier lenses. |
| **Phase 1** *(Done & Hardened)* | Core (Dart + Swift) | [PHASE_1_PQ_VAULT_CORE.md](PHASE_1_PQ_VAULT_CORE.md) | Full Hybrid Post-Quantum encryption (`Argon2id` + constant-time `ML-KEM-1024/X25519` + chunked `AES-256-GCM`), directory-bundle `.tamalock` v2 with **zero plaintext file/folder names**, conflict-free CRDT metadata logs, RAM-only search, encrypted thumbnails, lock-epoch async safety, and cross-language Dart/Swift golden parity + security regression tests. |
| **Phase 2** *(Done & Approved)* | iOS, iPadOS, iPhone Duo, macOS | [PHASE_2_ADAPTIVE_UI_AND_FOLD_STATES.md](PHASE_2_ADAPTIVE_UI_AND_FOLD_STATES.md) | Single `AdaptiveLayoutSpec` + `FoldPostureGeometry` (centered bottom dock on phones & portrait iPads, collapsible sidebar on landscape/desktop), Tabletop & Book Pose for Browser/Settings/Modals, First-Run Welcome, 100% opaque Privacy Screen, `Lock on Fold`, Box Settings, Multi-Select morphed nested Move/Collections, background import pill, and macOS desktop parity. |
| **Phase 3** *(Done & Approved)* | iOS, iPadOS, iPhone Duo, macOS | [PHASE_3_MEDIA_AUDIO_AND_BOOKMARKS.md](PHASE_3_MEDIA_AUDIO_AND_BOOKMARKS.md) | Encrypted Audio Player (1B Studio Crystal Dock), Zero-Tab D1 Dual Subtitles (`①`/`②`), Video/Audio Clip Bookmarks (selected-clip-only progress highlight), Tabletop `[Clips \| Transcript]` & `[Chapters \| Bookmarks \| Pages]` (6-col pinch 4–8 persisted app-wide), Photo Viewer EXIF splits, pure-Dart CBZ + Apple PDFKit + bounded RAR/7z engine, native iOS `UIContextMenuInteraction` single-page lift, and shared Liquid Glass title app bars with tap-to-hide HUDs. |
| **Phase 4A** *(Done & Hardened)* | iOS, iPadOS, iPhone Duo, macOS | [PHASE_4_INTELLIGENCE_OCR_AND_TRANSCRIPTION.md](PHASE_4_INTELLIGENCE_OCR_AND_TRANSCRIPTION.md) | Non-overlapping native Apple **VisionKit** slice: `VisionActionControl` in `packages/adaptive_fold_kit`, `bottomRightOverlayBuilder` slot in `packages/manga_reader_kit`, and RAM-only native `ImageAnalysisInteraction` / `ImageAnalysisOverlayView` Subject Lift (`Lasso`), Horizontal Live Text, and Dictionary Look Up on Photos and Manga pages. |
| **Phase 5** *(Done & Hardened)* | iOS, iPadOS, iPhone Duo, macOS | [PHASE_5_APPLE_NATIVE_EXTENSIONS.md](PHASE_5_APPLE_NATIVE_EXTENSIONS.md) | Shared `TamalockGlassUI` SwiftUI Liquid Glass package target + `VaultDarwinNotifier` cross-process sync + boot-bound `SharedSessionKeyStore` (`TMSS1`/`TMSS2`) + memory-capped (`<25 MB`) iOS & macOS Share Extensions (RAM-scoped unlock + nested folder tree) + iOS Files / macOS Finder `NSFileProviderReplicatedExtension` with full domain teardown/re-add on lock + App Store `PrivacyInfo.xcprivacy` manifests across Runner, `TamalockCore`, and all 6 extensions. |
| **Phase 4B** *(Deferred — KeigoSub)* | iOS, iPadOS, macOS, Cross-Platform | [PHASE_4_INTELLIGENCE_OCR_AND_TRANSCRIPTION.md](PHASE_4_INTELLIGENCE_OCR_AND_TRANSCRIPTION.md) | Stateless RAM-only `keigosub` integration for Settings `Translation & Subtitles`, Audio/Video `More Languages…` auto-transcribe & translate, and vertical Japanese (`縦書き`) Manga OCR + offline `CFStringTokenizer` Furigana + in-bubble translation. |
| **Phase 6** *(Implemented — Ready for Hardware Audits)* | Android (incl. Foldables), Windows, Linux | [PHASE_6_CROSS_PLATFORM_EXPANSION.md](PHASE_6_CROSS_PLATFORM_EXPANSION.md) | `TamalockPlatformBridge` refactor + generic `Synced Folder` + `packages/tamalock_native_ffi` (C11 Argon2id, in-memory `libarchive` CBR/CB7, `libheif` HEIC) + `pdfrx_engine` (PDFium RAM) + Android (`BiometricPrompt` StrongBox/TEE, `FLAG_SECURE`, hinge-angle `Lock on Fold`, `ShareReceiverActivity`, SAF `TamalockDocumentsProvider`), Windows (`Windows Hello`, `WDA_EXCLUDEFROMCAPTURE`, `Win+L` lock, OLE drop, SMTC, Explorer action, MSIX/zip), and Linux (`fprintd`-gated unlock, XDG Portals, GTK drop, `login1` lock, MPRIS2, Flatpak/AppImage) + 6-platform CI matrix (Windows `CfApi` & Linux `FUSE3` virtual drives deferred to Phase 6B). |

---

## Global Non-Negotiable Invariants (Checked Every Phase)

1. **Zero Plaintext on Disk**: No media bytes, thumbnails, trickplay sprites, subtitles, file names, folder names, collection names, chapter titles, or bookmark labels ever touch disk or iCloud unencrypted.
2. **Cross-Language Parity**: Every change to the `.tamalock` v2 format updates `test/vectors/pq_vault_vectors.json` and must pass in **both** `flutter test` and `swift test`.
3. **WWDC25 Liquid Glass + Apple HIG**: Every production screen passes the 7-Principle Pre-Review Audit (`AGENTS.md` Section 5) and keeps hierarchical Back (`<`) / modal Close (`✕`) anchored at the root window's top-left corner across all orientations and fold postures.
4. **Quality Gates**: Every phase milestone runs `flutter analyze`, `flutter test`, `swift test`, and live simulator/device checks before commit.
