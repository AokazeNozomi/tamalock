# Phase 4 Plan — Native Apple VisionKit (4A, Ready Now) & Deferred KeigoSub Intelligence (4B)

**Scope Split**: Features that overlap with **`keigosub`** (audio/video transcription, subtitle translation, manga bubble detection/OCR/inpainting/translation, and AI provider translation orchestration) are intentionally deferred to **Phase 4B** so Tamalock reuses KeigoSub's stateless pipeline without duplicating work. **Phase 4A** ships the non-overlapping, Apple-native **VisionKit** interactivity (`Lasso` Subject Lift, Horizontal Live Text, and Dictionary Look Up) right away.

---

## Part 4A (Ready Now) — Native Apple VisionKit: `Lasso` Subject Lift, Live Text & Dictionary Look Up

### 1. Package Placement (MANDATORY — Reusable Liquid Glass Primitives Live in `packages/`)
- **`packages/liquid_glass_kit/lib/components/vision_action_platter.dart`** (exported from `liquid_glass_kit.dart`):
  - `VisionActionPlatter`: Domain-neutral `44pt` grouped `[Lasso | Live Text]` Liquid Glass platter (`LiquidGlassPlatter` + two `LiquidGlassPlatterButton`s using `GlassIcon.lasso` and `GlassIcon.liveText`), supporting `clear`/`regular` modes, active sapphire tinting (`lassoActive`, `liveTextActive`), `visibility` handoff, and `AnimatedLiquidGlassVisibility` compatibility.
  - Consumed directly by **both** `PhotoViewerView` (replacing its inline platter) and `MangaReaderView` (via `AdaptiveMangaReader.bottomRightOverlay`).
  - Unit & widget tests in `packages/liquid_glass_kit/test/liquid_glass_kit_test.dart` (Light + Dark parity, active toggle semantics, zero `tamalock` imports).
- **`packages/manga_reader_kit/lib/adaptive_manga_reader.dart`**:
  - Add optional `Widget? bottomRightOverlay` parameter to `AdaptiveMangaReader`.
  - Positioned bottom-right above the Book-Leaf Scrubber in Flat/Book Pose (`bottom: viewPadding.bottom + 72, right: 14`) and inside the top reader pane in Tabletop (`bottom: 12, right: 14`), animated via `AnimatedLiquidGlassVisibility(visible: _hudVisible || forceOverlayVisible, ...)` so there are **zero** bottom-left buttons and full WWDC25 visual quiet.
  - Unit & widget tests in `packages/manga_reader_kit/test/manga_reader_kit_test.dart`.

### 2. Native Apple VisionKit Overlay Bridge (iOS/iPadOS 17+ & macOS 14+)
- **iOS/iPadOS** (`ios/Runner/VisionKitOverlayController.swift`, registered via `ApplePlatformBridge.swift`):
  - Hosts a transparent native `UIImageView` + `ImageAnalysisInteraction` (from Apple `VisionKit`, `ImageAnalyzer`) pinned over the exact Flutter image `Rect` reported in logical window points (`x, y, width, height`).
  - Receives decrypted image bytes **strictly in RAM** over the `com.aokazenozomi.tamalock/platform` method channel — **zero plaintext files written to disk**.
  - Supports two modes matching user-approved mocks:
    - **`subjectLift` (`Lasso`)**: Configures `preferredInteractionTypes = [.imageSubject]`, triggers Apple's native VisionKit **Subject Highlight** (illuminating liftable subjects with Apple's native shimmer — zero custom cutout UI); press-and-hold invokes Apple's native sticker/copy/share lift (`Copy | Add Sticker | Share`).
    - **`liveText` (`Live Text`)**: Configures `preferredInteractionTypes = [.textSelection, .dataDetectors]`, enabling native text selection handles, `Copy`, `Translate`, and native iOS Dictionary Look Up (`UIReferenceLibraryViewController`).
  - Automatically tears down and zeroes/releases the in-memory `UIImage` on dismiss, page change, pinch-zoom start, orientation/fold change, or box lock (`Lock` / `Lock All` / `Lock on Fold`).
  - Clean capability check (`ImageAnalyzer.isSupported`) so Simulator / unsupported hardware returns a structured `unsupported` status cleanly rather than crashing.
- **macOS** (`macos/Runner/VisionKitOverlayMac.swift`, registered via `ApplePlatformBridgeMac.swift`):
  - Uses macOS `ImageAnalysisOverlayView` + `ImageAnalyzer` (`[.textSelection, .imageSubject, .dataDetectors]`) anchored to the Flutter window's `NSView` bounds (converting top-left Flutter coordinates to AppKit bottom-left coordinates cleanly), supporting native macOS Look Up (`showDefinition`) and subject copy.
- **Dart Service Contract** (`lib/data/services/apple_platform_bridge.dart`):
  - `Future<bool> isVisionKitSupported()`
  - `Future<VisionKitResult> presentVisionKitOverlay({required Uint8List imageBytes, required Rect bounds, required VisionKitMode mode})`
  - `Future<void> dismissVisionKitOverlay()`
  - `Future<bool> showNativeDictionaryLookup(String term)` (iOS `UIReferenceLibraryViewController` / macOS dictionary popup — reusable later in Phase 4B too).

### 3. Feature Wiring (`lib/ui/features/{photo_viewer,manga_reader}`)
- **Photo Viewer** ([photo_viewer_view.dart](../../lib/ui/features/photo_viewer/views/photo_viewer_view.dart) & [photo_viewer_view_model.dart](../../lib/ui/features/photo_viewer/view_models/photo_viewer_view_model.dart)):
  - Replace the inline `[Lasso | Live Text]` platter in both Flat and Fold-Split layouts with `VisionActionPlatter` from `package:liquid_glass_kit`.
  - Measure the live photo canvas `GlobalKey` rect, pass the already-decrypted RAM bytes to `ApplePlatformBridge.presentVisionKitOverlay`, toggle active state cleanly, and auto-dismiss on swipe/index change or dispose/lock.
- **Manga Reader** ([manga_reader_view.dart](../../lib/ui/features/manga_reader/views/manga_reader_view.dart) & [manga_reader_view_model.dart](../../lib/ui/features/manga_reader/view_models/manga_reader_view_model.dart)):
  - Pass `VisionActionPlatter` into `AdaptiveMangaReader.bottomRightOverlay`.
  - Decode the active page (or single pressed page in double-page spread) strictly in RAM from `EncryptedCbzReader` / `PDFKit` / Swift comic session, present VisionKit overlay over the exact page stage rect, and auto-dismiss on page turn, layout toggle, or box lock.
  - Retire [subject_lasso_explorer.dart](../../lib/mockup/subject_lasso_explorer.dart) once live VisionKit screenshots are approved.

### 4A Verification & Exit Criteria
- [ ] `VisionActionPlatter` lives in `packages/liquid_glass_kit` with unit/widget tests (`0` `tamalock` imports); `AdaptiveMangaReader.bottomRightOverlay` tested in `packages/manga_reader_kit`.
- [ ] On physical iOS/iPadOS/macOS hardware, tapping `Lasso` highlights liftable subjects natively on both encrypted Photos and Manga pages; tapping `Live Text` selects text and opens native Look Up / Copy.
- [ ] Switching pages, zooming, or locking a box immediately dismisses the native overlay and releases RAM image buffers (zero plaintext temp files).
- [ ] Live Impeller + Flutter GPU screenshots (Photo Viewer & Manga Reader in Flat, Tabletop, and Book Pose, Light + Dark) presented via `html_render` and explicitly approved before commit.
- [ ] `flutter analyze && flutter test` passes across root + all 3 packages, plus iOS & macOS builds succeed.

---

## Part 4B (Deferred — KeigoSub Integration)

Deferred until **`keigosub`** (`AokazeNozomi/keigosub`, MIT) exposes stateless RAM-only endpoints (zero `DATA_DIR` plaintext writes):
- **Settings — `Translation & Subtitles`** (`Mode: On-Device | KeigoSub | AI`, `Translate To`, `Save Subtitles in Box`, Keychain API key via `showLiquidGlassModalSheet`, one-time privacy notice; retires [settings_intelligence_explorer.dart](../../lib/mockup/settings_intelligence_explorer.dart)).
- **Audio & Video `More Languages…`** (auto-Transcribe / Translate via KeigoSub stateless `/api/v1/stateless/transcribe` & `/translate-subtitles`, plus Apple On-Device Speech & Apple `Translation` on iOS 18+/macOS 15+).
- **Vertical Japanese (`縦書き`) Manga OCR, Furigana & In-Bubble Translation** (via KeigoSub stateless `/api/v1/stateless/manga-page` + Apple `CFStringTokenizer` offline Furigana + interactive multi-column vertical selection; retires [manga_ocr_translate_mock.dart](../../lib/mockup/manga_ocr_translate_mock.dart)).
