# AGENTS.md — Tamalock Design Standards & UI Progress

This file defines the locked-in design system, rejected traps, iteration workflow, and screen-by-screen UI progress for **Tamalock** (`com.aokazenozomi.tamalock`, iOS/iPadOS 17.0+, Flutter + Swift). Every future UI change and screen redesign must follow these rules.

---

## 1. Visual Language: Apple iOS 26 / iPadOS 26 Liquid Glass

### Core Liquid Glass Principles (WWDC25 Session 219 — MANDATORY)

Every screen, control, overlay, and HUD MUST obey all seven principles below without exception:

1. **Strict Layer Separation (Navigation vs. Content)**:
   - Liquid Glass belongs **only to the floating navigation and control layer** (floating sidebars, toolbars, tab/segmented bars, popovers, media HUDs, alerts) — **never** to the content layer (lists, settings cards, media tiles, or static form walls).
   - Content lives edge-to-edge and **scrolls directly underneath** the glass chrome rather than sitting boxed in below opaque headers.
2. **Real Lensing, Not Matte Frosted Blur**:
   - Liquid Glass **bends and refracts** light along curved bevels with directional specular Fresnel rim highlights and delicate chromatic edge dispersion (`dispersion: -0.04` to `-0.08`).
   - Never over-tint or stack heavy dark washes over flat black (`ios27Dark` high `tintAmount`, or high-alpha opaque black tints like `0xA60C0E14`) that kill lensing and turn glass into flat matte plastic.
3. **Never Stack Glass on Glass**:
   - Each floating container is **one** optical `LiquidGlass` surface. Controls nested inside a Liquid Glass sidebar, popover, or platter use subtle translucent fills or clean typography (`NestedGlassCircleButton`, `_SidebarLeadingPill`), never a second nested `LiquidGlass`.
4. **Fluid Morphing & Tactile Physicality**:
   - Controls **morph directly into** their menus and popovers from the originating button.
   - Neighboring controls in a toolbar share ONE `LiquidGlassLayer` + `LiquidGlassBlendGroup` so they blend organically and minimize GPU backdrop readbacks.
   - Touch triggers elastic **stretch, swell, and localized glow** (`LiquidStretch`, `GlassGlow`), and slider/switch thumbs transform into **clear refractive lenses** while dragged.
   - Never wrap `LiquidGlass` in `Opacity`; animate `LiquidGlassAppearance(..., visibility: t)`.
5. **Concentricity & Continuous Capsule Geometry**:
   - Every nested shape obeys mathematical concentricity (`innerRadius = outerRadius - padding`), echoing hardware display curves.
   - Favor **continuous superellipses, circles, and capsules** (`LiquidRoundedSuperellipse`, `LiquidOval`, full pill buttons, elongated pill thumbs on switches and sliders) so specular light wraps cleanly without harsh boxy corners.
6. **Adaptive Legibility & Restrained Color**:
   - Glass adapts to what glides beneath it — shifting shadow depth, luminance, and progressive scroll-edge feathering (invisible at `offset == 0`, fading in smoothly only while scrolling) so glyphs remain sharp over both pure black and bright white media.
   - Keep glass **mostly achromatic/monochrome** so content provides the color; reserve translucent sapphire tint selectively for primary CTAs or active states (zero neon glow).
7. **Restraint & Visual Quiet**:
   - **Never wrap plain titles, counters, or passive labels in unnecessary glass pills** — let titles and counters sit cleanly borderless (with subtle drop shadow over media).
   - Keep toolbars minimal and grouped by function (no redundant quick-toggles for controls already inside settings popovers), using **scale-dependent mass** (crisp, light refraction on small buttons; softer diffusion and deeper lift shadows on large sidebars or popovers).

Optical presets, color tokens, approved iconography, and iPad/iPhone workspace layouts: [`docs/agent/design-tokens-layout-and-audit.md`](docs/agent/design-tokens-layout-and-audit.md) (and `docs/DESIGN_SYSTEM.md`).

---

## 4. Rejected Design Traps (DO NOT REPEAT)

Every item below was explicitly rejected during design review. Do **not** reintroduce any of them:

1. **No HTML mocks going forward**: All UI mocking and iteration happens directly in **real Flutter widgets** running on the iPad/iPhone simulator.
2. **No plain `+` icons** anywhere in primary chrome (never `+`, `New`, `Add`, `Import` text buttons).
3. **No harsh solid-white (`#E5E5EA`) pills/stickers** on dark glass, and **no neon/glowing blue orbs, flat muddy dark-grey matte plastic (`ios27Dark` high `tintAmount`), yellow/brass buttons, or colored status badges** on monochrome chrome.
4. **No bottom content toolbars and no sidebar bottom Settings/Lock All footer bars** (`Settings` lives with `sidebarLeft` top-left; `Lock All` lives in the `newKey` menu).
5. **No redundant labels or AI-slop copy**:
   - No text labels under/beside toolbar icons (`New`, `Import`, `Lock`).
   - Use standard Apple labels (**`Photo Library`**, **`Files`**, **`New Folder`**).
   - No redundant section micro-labels (`BOXES`, `1 Unlocked` status text).
   - No AI-slop helper descriptions that restate labels. Keep copy terse, concrete, and noun-first.
6. **No rejected icon metaphors**: Never use a shipping cube, download tray, `folder.badge.plus`, `doc.badge.plus`, `rectangle.stack.badge.plus`, `archivebox`, `paperclip`, `square.and.pencil`, or a thin-spoke gear that looks like a sun.
7. **No full-screen grid vault home** (Option A vault card grid was rejected in favor of the iPadOS floating split-view sidebar).
8. **No opaque flat blue circles, glossy Aqua blobs, or low-contrast blue text on frosted gray pills**: Keep active tinted glass genuinely translucent with high-contrast glyphs.
9. **No legacy matte modal sheets, no redundant `✕` buttons, & zero cover leakage**: Unified `Boxes`, `Create Box`, and `Unlock Box` modals use the shared floating concentric `38pt` smoked-crystal sheet (`showLiquidGlassModalSheet`, high-legibility `0x3A080A10` nested input capsules, `frost: 11.0`, `tint: 0x6E0B0D14`, `barrierColor: 0x78000000`, swipe-down / scrim tap-to-dismiss, zero `✕` buttons, zero peeking bottom dock, zero glass-on-glass). Never reveal locked box covers even blurred.
10. **Do not rely on verb button labels to convey intent**: Material contrast (recessed dark Password capsule vs. raised smoked Storage Location capsule) and SF-Symbol iconography carry affordance.
11. **No glass-on-glass stacking, no key-file creation UI, and no third-party cloud provider UI**: Key files were dropped (use native `AutofillHints.newPassword` / `AutofillHints.password`). Storage supports `iCloud` and `On This iPad` / `On This iPhone` only.
12. **No static dark top scrim boxes at scroll offset 0**: Scroll-edge darkening must fade in smoothly only as content scrolls beneath the floating chrome so the backdrop stays 100% seamless with zero vertical/horizontal seams.
13. **No muddy dark matte troughs, boxy inner rectangles, or hard divider hairlines inside Liquid Glass popovers**: Never put dark `0x30000000` rectangular grooves, semi-square `11–14pt` inner control boxes, tile-grid walls, or stark horizontal divider lines inside a Liquid Glass sheet. Nested controls MUST use airy translucent frosted **full capsules / circles / concentric superellipses** (`0x14–0x18FFFFFF` track wash + gliding luminous pearl-frosted thumb that blooms into a clear refractive `LiquidGlass` lens on press/drag) separated by clean whitespace.

---

## 5. Fast Iteration Workflow & Mandatory Pre-Review Audit

- Keep a persistent `flutter run -d <SIMULATOR_UDID> --enable-flutter-gpu` daemon running on an iOS 18+/26+ Simulator during UI iteration.
- Apply edits using **Hot Reload (`r`)** or **Hot Restart (`R`)** via `manage_task` (`send_input`) so every visual iteration takes **<1 second** instead of full Xcode rebuilds.
- Use T3 Code `device_open` + `agent-device` for taps/orientation, `device_screenshot` to inspect live captures, and combine multi-screen captures into a single PNG rendered via `html_preview` → `html_render` for user review.
- **Always get explicit final user approval before finalizing, wiring into production screens, or committing any UI design change** — directional feedback during exploration means iterate and show options again until the user explicitly approves.
- **Proactively flag WWDC25 Liquid Glass conflicts to the user**: If a user request, tweak, or preference conflicts with any of the 7 WWDC25 Liquid Glass principles or Section 4 Rejected Traps (e.g., adding dark matte boxes/grooves, tile walls, glass-on-glass stacking, non-capsule boxy corners, hard dividers, or static labels/icons that hurt visual quiet), **explicitly tell the user which principle it violates, why, and offer a Liquid-Glass-compliant way to achieve their goal** instead of silently implementing a compromised design.
- Always commit and push cleanly at each approved screen milestone, and run `flutter analyze && flutter test` before committing.

Run the full **Mandatory 7-Principle Pre-Review Audit Checklist** in [`docs/agent/design-tokens-layout-and-audit.md`](docs/agent/design-tokens-layout-and-audit.md) before presenting any UI change.

---

## High-Level Production Invariants

- **Design System & Package Placement (MANDATORY)**: Use **`liquid_glass_widgets: ^1.32.0`** (`const GlassThemeData.ios27()`, initialized via `LiquidGlassWidgets.initialize()` and wrapped via `LiquidGlassWidgets.wrap(...)`) together with `packages/{adaptive_fold_kit,liquid_glass_media,manga_reader_kit}` (see `docs/DESIGN_SYSTEM.md`). Never hand-roll glass containers, switches, popovers, modal sheets, menus, or dialogs inside `lib/ui/`; keep `liquid_glass_renderer` strictly scoped (`as lgr`) to custom scrub/magnifier lenses (`video_scrubber.dart` and `book_leaf_chrome.dart`). Always enforce zero glass-on-glass via `surfaceStyle: GlassSurfaceStyle.solid` on `GlassGroupedSection` and `InheritedGlassSurfaceStyle(surfaceStyle: GlassSurfaceStyle.solid)` inside sheets, sidebars, docks, and popovers. When planning or building **any new reusable widget**, place it in the right package from day one instead of `lib/ui/`:
  - `liquid_glass_widgets`: standard Liquid Glass primitives (`GlassContainer`, `GlassButton`, `GlassIconButton`, `GlassButtonGroup`, `GlassMenu`, `GlassPopover`, `GlassModalSheet`, `GlassDialog`, `GlassSegmentedControl`, `GlassSwitch`, `GlassSlider`, `GlassTextField`, `GlassGroupedSection`, `GlassListTile`, `GlassNavigationBar`, `GlassMaterialize`, `GlassScrollEdgeEffect`).
  - `packages/adaptive_fold_kit`: domain-neutral fold/adaptive layout, theme tokens & shared non-glass primitives (`AdaptiveLayoutSpec`, `AdaptiveGlassColors`, `FoldPostureGeometry`, `HingeSplitDeckLayout`, `StudioAdaptiveBackdrop`, `GlassIcon`, `GlassTitlePill`, `GlassPinchColumnZoom`, `GlassDropZone`, `GlassEmptyState`, `GlassFloatingProgressPill`, `MinimalistMasonryGrid`, `FannedFolderCard`, `GlassSelectionHalo`, `VisionActionControl`, `showFoldAwareGlassModal`, `showGlassConfirmDialog`, `showGlassTextPromptDialog`).
  - `packages/liquid_glass_media`: domain-neutral audio/video playback chrome (`AudioStudioCrystalDock`, `CompactVideoTransportDock`, `MediaTransportRow`, `MediaDockWingPill`, `LiquidGlassVideoScrubber`, `SyncedLyricsView`, `DualCaptionsMenu`, `ClipBookmarksPopoverContent`, `MediaActionPlatter`, `MediaSplitDeck`).
  - `packages/manga_reader_kit`: domain-neutral comic/manga reader widgets (`AdaptiveMangaReader`, `ReaderTitlePill`, `ReaderSettingsPopoverContent`, `TabletopReaderDeck`, `PageOverlaySlot`, `MangaPageContextMenuHost`, `SpreadLayoutEngine`).
  - `lib/ui/`: strictly Tamalock domain wiring (ViewModels, repositories, vault-specific forms, platform bridges).
- **Standalone Workspace Kits**: `packages/{adaptive_fold_kit,liquid_glass_media,manga_reader_kit}` must have zero `tamalock` imports, zero `part` files, zero `Widget _build*` helpers, and full Light + Dark Liquid Glass parity.
- **Dart Core + Minimal Swift Mirror**: Dart (`lib/core/`) owns vault core and media/archive parsing; `ios/Packages/TamalockCore` mirrors only crypto + `.tamalock` I/O + encrypted metadata (`<25 MB` RAM for extensions), verified by `test/vectors/pq_vault_vectors.json`.
- **Hybrid PQ Vault & Zero-Plaintext**: `Argon2id` + `ML-KEM-1024/X25519` + `HKDF-SHA-512` + 64 KiB `AES-256-GCM` from day one. No plaintext filenames, paths, collections, bookmarks, or EXIF on disk/iCloud; RAM indexes wipe on Lock / Lock on Fold.
- **Rollout**: Phases 1–5 ship iOS/iPadOS/Duo + macOS together; Phase 6 adds Android/Folds, Windows, Linux.

---

## Detailed Reference Docs (Read On Demand)

- [`docs/agent/design-tokens-layout-and-audit.md`](docs/agent/design-tokens-layout-and-audit.md) — Optical presets, color tokens, approved iconography (`TamalockIcon`), iPad/iPhone workspace layout, and the **Mandatory 7-Principle Pre-Review Audit Checklist**
- [`docs/agent/ui-progress.md`](docs/agent/ui-progress.md) — Screen-by-screen UI mocking & redesign status log
- [`docs/agent/planned-requirements.md`](docs/agent/planned-requirements.md) — Approved feature specs (audio, dual captions/translation, VisionKit OCR/Furigana/Lasso, bookmarks, PQ encryption, share/files extensions, batch actions, fold postures)
- [`docs/agent/production-architecture.md`](docs/agent/production-architecture.md) — Locked-in architecture across Phases 0–6 (also see [`docs/plans/README.md`](docs/plans/README.md), [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md), [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md))
