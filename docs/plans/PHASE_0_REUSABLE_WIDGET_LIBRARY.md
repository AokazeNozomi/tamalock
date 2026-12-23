# Phase 0 Plan — Reusable Widget Libraries (`liquid_glass_kit`, `liquid_glass_media`, `manga_reader_kit`)

**Goal**: Extract, decouple, and harden Tamalock's Apple iOS 26 / iPadOS 26 Liquid Glass design system, adaptive/fold-posture engine, media scrubbers/docks, and manga reader UI into **three standalone, zero-vault-dependency Flutter packages** inside a Dart workspace (`tamalock/packages/`), featuring **full Light + Dark Liquid Glass parity** and ready for direct reuse by **Tamalock**, your **Manga App**, and your **Backup Converter**.

---

## 1. Locked-In Phase 0 Architecture Decisions

| Decision | Locked-In Choice |
| --- | --- |
| **Workspace & Distribution** | Monorepo Dart workspace inside `tamalock/packages/` (`workspace:` in root `pubspec.yaml`), consumed by external apps (Manga App, Backup Converter) via Git `path:` dependency — zero imports from `tamalock` so packages can split to standalone repos anytime. |
| **Package Granularity (3 Packages)** | 1. **`packages/liquid_glass_kit`** — Core Liquid Glass chrome, Light+Dark theming, adaptive/fold engine, settings/modals/forms/trees/masonry, utility primitives, & `GlassIcons`.<br/>2. **`packages/liquid_glass_media`** — Video trickplay scrubber, selected-clip-only markers, Audio Studio Crystal Dock & waveform, Zero-Tab D1 Dual-Track Captions popover, `[Clips \| Transcript]` Tabletop/Book-Pose deck.<br/>3. **`packages/manga_reader_kit`** — Pluggable `ComicPageSource`, `SpreadLayoutEngine`, Book-Leaf scrubbers, `ReaderSettingsPopover`, `[Title ⌄]` Bookmarks pill, Tabletop `[Chapters \| Bookmarks \| Pages]` (6-col pinch 4–8), single-page context menu, & pluggable OCR/Furigana overlay slots. |
| **UI Base Dependency** | `package:material_ui` (`^1.1.0`, aligned with Material moving out of Flutter SDK) + `package:flutter/widgets.dart` where pure Flutter primitives suffice. |
| **Renderer Exposure** | Thinner wrapper — re-export `liquid_glass_renderer` types (`LiquidGlassLayer`, `LiquidGlassBlendGroup`, `LiquidGlassSettings`, `LiquidGlassAppearance`, `LiquidRoundedSuperellipse`, `LiquidOval`) directly in public constructors, paired with Light + Dark `GlassPresets` & `GlassThemeExtension` defaults. |
| **Light + Dark Parity** | **Full Light + Dark Liquid Glass parity in Phase 0** — tuned optical presets for both `Brightness.dark` (smoked crystal over obsidian) and `Brightness.light` (luminous crystal over pure white / alabaster), light + dark `.insetGrouped` cards, customizable accent color via `GlassThemeExtension`, and `MediaQuery.highContrast` / Reduce Transparency fallback. |
| **Manga App & Backup Converter Primitives** | Included directly in Phase 0: `GlassDropZone`, `GlassStepProgressCard`, `GlassEmptyState`, `GlassSearchBar`, `GlassActionSheet`, `FloatingProgressPill`, and `MorphedNestedTreePicker`. |
| **Icon Strategy** | Domain-neutral `GlassIcons` (`CustomPainter` SF-Symbol-proportioned set migrated from `tamalock_icons.dart` + Manga/Converter additions: `book`, `chapters`, `convert`, `download`, `history`, `library`, `source`, `document`), while every interactive widget accepts arbitrary `Widget icon`. |
| **Auto-Morphing API Style** | **Flutter implicit-animation style (`ImplicitlyAnimatedWidget` ergonomics)** — zero `TickerProvider`, `GlobalKey`, or manual `visibility: 0` boilerplate in consuming apps (`AnimatedLiquidGlassContainer`, `AnimatedLiquidGlassVisibility`, `LiquidGlassMorphTrigger`, `AnimatedLiquidGlassSearchBar`, `LiquidGlassMorphSheetTrigger`), with automatic fold-hinge clamping; `LiquidGlassMorphMenuController` remains available for advanced imperative control. |
| **Visual Sign-Off Gate** | Build standalone `packages/liquid_glass_kit/example/` Gallery app and present live **Light + Dark** Metal Impeller simulator captures on iPad & iPhone for explicit user visual approval before marking Phase 0 complete. |

---

## 2. Package Dependency Graph & Directory Layout

```mermaid
flowchart BT
    LGR["liquid_glass_renderer + material_ui"]
    LGK["packages/liquid_glass_kit (Core Glass + Light/Dark + Adaptive/Fold + Forms/Trees/Icons)"]
    LGM["packages/liquid_glass_media (Video Scrubber + Audio Dock + Dual Captions + Clips)"]
    MRK["packages/manga_reader_kit (Spread Engine + Book-Leaf Scrubbers + Reader HUD + Pages Grid)"]

    TAMALOCK["Tamalock"]
    MANGA["Manga App"]
    CONVERTER["Backup Converter"]

    LGK --> LGR
    LGM --> LGK
    MRK --> LGK

    TAMALOCK --> LGK
    TAMALOCK --> LGM
    TAMALOCK --> MRK
    MANGA --> LGK
    MANGA --> MRK
    CONVERTER --> LGK
```

### Detailed File Breakdown

#### A. `packages/liquid_glass_kit/`
```text
packages/liquid_glass_kit/
├── pubspec.yaml                      # resolution: workspace; deps: flutter, material_ui, liquid_glass_renderer
├── README.md                         # Git path dependency guide + Light/Dark setup + WWDC25 rules
├── lib/
│   ├── liquid_glass_kit.dart         # Single public barrel (also re-exports liquid_glass_renderer)
│   ├── theme/
│   │   ├── glass_theme.dart          # GlassThemeData / GlassThemeExtension (light & dark tokens, accent, typography)
│   │   ├── glass_presets.dart        # Brightness-aware GlassPresets (dark smoked-crystal + light luminous crystal)
│   │   └── glass_backdrop.dart       # StudioGraphiteBackdrop (dark) + StudioAlabasterBackdrop (light) + adaptive wrapper
│   ├── primitives/
│   │   ├── glass_surface.dart        # LiquidGlassSurface, LiquidGlassTintedPill, LiquidGlassCircleButton
│   │   ├── animated_glass.dart       # ImplicitlyAnimatedWidget suite: AnimatedLiquidGlassContainer, AnimatedLiquidGlassVisibility (animates appearance.visibility, never Opacity!)
│   │   ├── glass_platter.dart        # LiquidGlassPlatter, LiquidGlassPlatterButton, NestedGlassCircleButton
│   │   ├── segmented_bar.dart        # LiquidGlassSegmentedBar (top-level & nested:true gliding lens)
│   │   ├── capsule_selector.dart     # LiquidGlassCapsuleSelector (nested gliding capsule selector)
│   │   ├── glass_switch.dart         # LiquidGlassSwitch (58×28pt elongated pill thumb + clear drag lens)
│   │   ├── glass_scrubber.dart       # Base LiquidGlassScrubber (continuous slider + refractive thumb)
│   │   ├── morph_menu.dart           # Declarative LiquidGlassMorphTrigger / LiquidGlassMorphButton (auto GlobalKey, TickerProvider, visibility:0 handoff & fold-hinge clamping) + LiquidGlassMorphMenuController, LiquidGlassMenuSurface, LiquidGlassMenuItem
│   │   ├── modal_sheet.dart          # showLiquidGlassModalSheet (38pt, optional anchorKey morph, adaptive bottom/center/hinge-safe) + LiquidGlassMorphSheetTrigger
│   │   ├── glass_dialogs.dart        # showLiquidGlassAlert, showLiquidGlassPrompt, showGlassActionSheet
│   │   ├── scroll_edge_fade.dart     # LiquidGlassScrollEdgeFade (opacity 0 at offset 0)
│   │   └── floating_progress_pill.dart # FloatingProgressPill (non-blocking "Converting 14 of 24…" / "Encrypting…")
│   ├── components/
│   │   ├── inset_grouped_card.dart   # InsetGroupedCard (26pt dark #14151B / light #FFFFFF), InsetGroupedHairline, InsetGroupedRow
│   │   ├── input_capsule.dart        # RecessedInputCapsule (52pt dark/light recessed text/password field + trailing slot)
│   │   ├── sapphire_cta.dart         # GlassPrimaryCta (translucent accent capsule with inline progress state)
│   │   ├── glass_search_bar.dart     # AnimatedLiquidGlassSearchBar (implicit circle button ↔ search capsule morph)
│   │   ├── glass_empty_state.dart    # GlassEmptyState (88pt crystal emblem, title, subtitle, primary CTA, link)
│   │   ├── glass_drop_zone.dart      # GlassDropZone (Backup Converter / desktop drag-and-drop target card)
│   │   ├── step_progress_card.dart   # GlassStepProgressCard (multi-step pipeline/backup conversion card)
│   │   ├── nested_tree_picker.dart   # MorphedNestedTreePicker (collapsible/expandable arbitrary-depth tree + New Folder)
│   │   ├── multi_select_dock.dart    # GlassSelectionHalo + GlassSelectionDock + CheckmarkMultiSelectMenu
│   │   └── minimalist_masonry.dart   # MinimalistMasonryGrid (16pt cards, fanned stacked folder card)
│   ├── adaptive/
│   │   ├── adaptive_spec.dart        # AdaptiveLayoutSpec (compact/medium/expanded, Option B dock <840pt, sidebar >=840pt)
│   │   ├── fold_geometry.dart        # FoldPostureGeometry (flat/tabletop/bookHalfOpened from MediaQuery.displayFeatures)
│   │   ├── adaptive_scaffold.dart    # AdaptiveGlassScaffold (unified Phone/Duo/Fold/iPad/macOS shell + HIG Back/Close)
│   │   └── split_deck_layout.dart    # HingeSplitDeckLayout (Tabletop top/bottom + Book-Pose left/right)
│   └── icons/
│       └── glass_icons.dart          # SF-Symbol-proportioned GlassIcon painters (all Tamalock + Manga + Converter glyphs)
├── example/                          # Standalone Gallery App (Light/Dark toggle, Phone/Duo/Tabletop/Book/iPad switcher)
└── test/                             # Breakpoint, fold-geometry, light/dark token, & widget tests
```

#### B. `packages/liquid_glass_media/`
```text
packages/liquid_glass_media/
├── pubspec.yaml                      # resolution: workspace; deps: flutter, material_ui, liquid_glass_kit
├── README.md
├── lib/
│   ├── liquid_glass_media.dart       # Single public barrel
│   ├── video/
│   │   └── video_scrubber.dart       # LiquidGlassVideoScrubber (10pt resting, trickplay carousel, vertical Half/Fine scrub, selected-clip-only span)
│   ├── audio/
│   │   ├── audio_studio_dock.dart    # 1B Studio Bottom Crystal Dock (waveform + selected-clip highlight + Stack dead-center transport)
│   │   └── synced_lyrics_view.dart   # Vertically & horizontally centered dual-track synced lyrics / transcript view
│   ├── captions/
│   │   └── dual_captions_menu.dart   # Zero-Tab D1 Dual-Track Captions popover (① Primary / ② Secondary + More Languages… + Import)
│   └── clips/
│       ├── clip_bookmark_models.dart # Domain-neutral MediaClipBookmark (point & A–B range)
│       └── media_split_deck.dart     # Shared Tabletop & Book-Pose [Clips | Transcript] split deck (zero filmstrip)
└── test/                             # Scrubber math, selected-clip-only rendering, & D1 badge tests
```

#### C. `packages/manga_reader_kit/`
```text
packages/manga_reader_kit/
├── pubspec.yaml                      # resolution: workspace; deps: flutter, material_ui, liquid_glass_kit, super_context_menu
├── README.md
├── lib/
│   ├── manga_reader_kit.dart         # Single public barrel
│   ├── source/
│   │   └── comic_page_source.dart    # Pluggable ComicPageSource, ComicChapter, ComicBookmark, WideSpreadOverride
│   ├── layout/
│   │   └── spread_layout_engine.dart # SpreadLayoutEngine (RTL/LTR/Vertical, cover offset, wide-spread isolation, Book-Pose gutter)
│   ├── controls/
│   │   ├── book_leaf_scrubber.dart   # LiquidGlassBookLeafScrubber (Book-Leaf Accordion + 700ms hold fine-scrub loupe)
│   │   ├── vertical_leaf_rail.dart   # LiquidGlassVerticalBookLeafRail + D2 Compass Pill
│   │   ├── reader_settings_popover.dart # LG1 Single-Crystal 3-tab (Reading / Display / Controls)
│   │   ├── reader_title_pill.dart    # Symmetric center-morphed [Title ⌄] Bookmarks & Info popover
│   │   ├── tabletop_reader_deck.dart # [Chapters | Bookmarks | Pages] (Chapters spoiler-free default; Pages 6-col pinch 4–8 callback)
│   │   └── page_context_menu.dart    # Single-page double-spread super_context_menu wrapper (Bookmark, Wide Spread, Export)
│   ├── overlays/
│   │   └── page_overlay_slot.dart    # Pluggable vertical-selection, 56% Furigana ruby, in-bubble translation, & VisionKit Lasso slot
│   └── adaptive_manga_reader.dart    # Drop-in AdaptiveMangaReaderScreen (Flat, Tabletop, Book Pose, iPad, macOS)
└── test/                             # Spread engine, Book-Pose gutter, pinch grid 4–8, & RTL/LTR tests
```

---

## 3. Light Mode Optical Specification (Tuned & Visually Verified in Phase 0)

Light Mode MUST obey all 7 WWDC25 Liquid Glass principles (real refraction, zero opaque chalky plastic, zero glass-on-glass, adaptive legibility):

| Surface / Token | Dark Mode (Locked-In) | Light Mode (Phase 0 Target — Visually Verified) |
| --- | --- | --- |
| **Ambient Backdrop** | `StudioGraphiteBackdrop` (`#0E1015` → `#07080B` → `#030305`) | `StudioAlabasterBackdrop` (`#F5F6FA` → `#ECEEF4` → `#E6E9F0`) |
| **Regular Floating Chrome** | `ios27Clear(tint: 0x66101218)`, `dispersion: -0.05` | `ios27Clear(tint: 0x58FFFFFF)`, `dispersion: -0.04`, soft `0x1A000000` lift shadow |
| **Elevated Sheet / Modal (`38pt`)** | `ios27Clear(tint: 0x6E0B0D14)`, `frost: 11.0`, `barrier: 0x78000000` | `ios27Clear(tint: 0x72F7F8FC)`, `frost: 11.0`, `barrier: 0x42000000` |
| **Recessed Input Capsule (`52pt`)** | `0x3A080A10` fill + `0x24FFFFFF` hairline | `0x14000000` fill + `0x18000000` hairline |
| **Primary Translucent Accent CTA** | `0x880A84FF` (customizable via `GlassThemeExtension.accent`) + white text | `0xCC007AFF` (translucent iOS sapphire) + crisp white text |
| **Selected Nested Track / Thumb** | `0x18FFFFFF` track + `0x2AFFFFFF` luminous thumb | `0x10000000` track + `0xD8FFFFFF` pearl-white thumb + subtle `0x14000000` drop shadow |
| **`.insetGrouped` Content Card (`26pt`)** | `#14151B` opaque fill | `#FFFFFF` opaque fill + subtle `0x0D000000` ambient border |
| **Typography** | Primary `#F5F5F7`, Secondary `#8E8E93`, Tertiary `#636366` | Primary `#1C1C1E`, Secondary `#6C6C70`, Tertiary `#8E8E93` |

---

## 4. Step-by-Step Execution Order

1. **Workspace Setup**:
   - Add `workspace:` entries in root `pubspec.yaml` (`packages/liquid_glass_kit`, `packages/liquid_glass_media`, `packages/manga_reader_kit`, `packages/liquid_glass_kit/example`).
   - Add `super_context_menu` to `packages/manga_reader_kit/pubspec.yaml`.
2. **Build `packages/liquid_glass_kit`**:
   - Split the 5,777-line monolith `lib/widgets/liquid_glass.dart` into clean single-responsibility files (`theme/`, `primitives/`, `components/`, `adaptive/`, `icons/`).
   - Build the **implicit-animation auto-morphing layer** (`AnimatedLiquidGlassContainer`, `AnimatedLiquidGlassVisibility`, `LiquidGlassMorphTrigger`, `AnimatedLiquidGlassSearchBar`, `LiquidGlassMorphSheetTrigger`, plus fold-hinge clamping) so consuming apps get automatic WWDC25 morphing with zero controller/key boilerplate.
   - Add Light + Dark `GlassThemeExtension` and brightness-aware `GlassPresets`.
   - Implement the Backup Converter & Manga App utility widgets (`GlassDropZone`, `GlassStepProgressCard`, `GlassEmptyState`, `GlassSearchBar`, `GlassActionSheet`, `FloatingProgressPill`, `MorphedNestedTreePicker`).
   - Implement production `AdaptiveLayoutSpec`, `FoldPostureGeometry`, `AdaptiveGlassScaffold`, and `HingeSplitDeckLayout`.
   - Migrate `tamalock_icons.dart` → `GlassIcons` + add Manga/Converter glyphs.
3. **Build `packages/liquid_glass_media`**:
   - Extract `LiquidGlassVideoScrubber` (enforcing selected-clip-only span highlight), Audio Studio Crystal Dock (with `Stack`-centered transport), `SyncedLyricsView`, Zero-Tab D1 `DualCaptionsMenu`, and `[Clips | Transcript]` `MediaSplitDeck`.
4. **Build `packages/manga_reader_kit`**:
   - Extract `SpreadLayoutEngine`, `LiquidGlassBookLeafScrubber`, `LiquidGlassVerticalBookLeafRail`, `ReaderSettingsPopover`, `ReaderTitlePill`, Tabletop `[Chapters | Bookmarks | Pages]` deck (6-col default + pinch `4 ↔ 6 ↔ 8` callback), and single-page `super_context_menu` wrapper behind pluggable `ComicPageSource`.
5. **Wire Tamalock Back to the Extracted Packages**:
   - Turn `lib/design_system/design_system.dart` into a clean re-export over `package:liquid_glass_kit/liquid_glass_kit.dart` (+ compatibility typedefs `TamalockGlassPresets` / `TamalockIcon` during migration so zero existing Tamalock screens or mocks break).
   - Wire `lib/screens/manga_reader_screen.dart` and `lib/screens/video_player_screen.dart` to consume `manga_reader_kit` and `liquid_glass_media`.
6. **Build Standalone Gallery & Live Light + Dark Visual Verification Gate**:
   - Build `packages/liquid_glass_kit/example/` showcasing Light Mode & Dark Mode side-by-side across core chrome, morphing menus, modals, `.insetGrouped` cards, `GlassDropZone`, `GlassStepProgressCard`, `MorphedNestedTreePicker`, `LiquidGlassVideoScrubber`, Audio Studio Dock, and Manga Tabletop `[Chapters | Bookmarks | Pages]`.
   - Run live on iPad Pro 13-inch & iPhone 17 simulators with Metal Impeller (`--enable-flutter-gpu`), capture Light + Dark screenshots, perform the 7-Principle WWDC25 Audit, and present via `html_render` for **explicit user approval** before finalizing Phase 0.

---

## 5. Verification & Exit Criteria

- [ ] `flutter pub get` resolves the Dart workspace cleanly across root + all 3 packages + example gallery.
- [ ] All 3 packages pass `flutter analyze` and `flutter test` **completely standalone** with zero imports from `tamalock`.
- [ ] `packages/liquid_glass_kit/example` runs cleanly on iOS Simulator and macOS; **Light + Dark Liquid Glass renders are explicitly approved by the user**.
- [ ] Tamalock passes `flutter analyze && flutter test` (all existing tests + new package tests passing) consuming all 3 extracted packages with zero visual regressions.
- [ ] External consumption smoke check: each package's `README.md` includes copy-pasteable `pubspec.yaml` Git `path:` snippets ready for the Manga App and Backup Converter repos.
