# AGENTS.md — Tamalock Engineering & Design Standards

This file defines the locked-in design system, rejected traps, package boundaries, and verification workflow for **Tamalock** (`com.aokazenozomi.tamalock`, Flutter + Swift + Kotlin + C++/Win32/GTK3 across iOS/iPadOS 17+, macOS 14+, Android, Windows, and Linux).

---

## 1. Visual Language: Apple iOS 26 / iPadOS 26 Liquid Glass

Every screen, control, overlay, and HUD MUST obey all seven WWDC25 Session 219 principles without exception:

1. **Strict Layer Separation (Navigation vs. Content)**: Liquid Glass belongs **only to the floating navigation and control layer** (sidebars, toolbars, segmented bars, popovers, media HUDs, alerts) — **never** to lists, settings cards, media tiles, or static form walls. Content scrolls full-bleed underneath floating chrome.
2. **Real Lensing, Not Matte Frosted Blur**: Preserve refractive bevel lensing, directional specular Fresnel rim highlights, and subtle chromatic edge dispersion (`-0.04` to `-0.08`). Never over-tint or stack heavy dark washes that turn glass into matte plastic.
3. **Never Stack Glass on Glass**: Each floating container is **one** optical glass surface. Enforce `surfaceStyle: GlassSurfaceStyle.solid` on `GlassGroupedSection` and `InheritedGlassSurfaceStyle(surfaceStyle: GlassSurfaceStyle.solid)` inside sheets, sidebars, docks, and popovers.
4. **Fluid Morphing & Tactile Physicality**: Controls morph directly into their menus/popovers from the originating button, neighboring controls share a single glass layer/group (`GlassButtonGroup`), and dragged scrubber/switch thumbs transform into clear refractive lenses. Never wrap glass surfaces in `Opacity` or `AnimatedOpacity` — use `GlassMaterialize` / `LiquidGlassVisibility` optical visibility transitions.
5. **Concentricity & Continuous Capsule Geometry**: Every nested shape obeys `innerRadius = outerRadius - padding`, using continuous superellipses, circles, and full capsules.
6. **Adaptive Legibility & Restrained Color**: Glass and borderless titles adapt cleanly across both **Light and Dark** themes over dark and bright media. Scroll-edge feathering (`GlassScrollEdgeEffect`) is invisible at scroll offset `0`. Keep chrome mostly achromatic; reserve translucent sapphire selectively for primary CTAs and active states (zero neon glow).
7. **Restraint & Visual Quiet**: Never wrap plain titles, counters, or passive labels in unnecessary glass pills. Keep toolbars minimal and grouped by function.

---

## 2. Rejected Design Traps (Do Not Repeat)

1. **No HTML mocks**: All UI iteration happens directly in real Flutter widgets running on a simulator or desktop target.
2. **No plain `+` icons** anywhere in primary chrome (and no `New`, `Add`, `Import` text labels beside toolbar icons).
3. **No harsh solid-white (`#E5E5EA`) sticker pills**, neon/glowing blue orbs, flat muddy matte plastic, yellow/brass buttons, or colored status badges on monochrome chrome.
4. **No bottom content toolbars and no sidebar bottom Settings/Lock All footer bars** (`Settings` lives with `sidebarLeft` top-left; `Lock All` lives in the `newKey` menu).
5. **No redundant labels or filler copy**: Use standard labels (`Photo Library`, `Files`, `New Folder`), omit redundant micro-labels (`BOXES`, `1 Unlocked`), and delete helper text that merely restates its heading.
6. **No rejected icon metaphors**: Avoid shipping cubes, download trays, `folder.badge.plus`, `doc.badge.plus`, `rectangle.stack.badge.plus`, `archivebox`, `paperclip`, `square.and.pencil`, or sun-like thin-spoke gears.
7. **No full-screen grid vault home** on wide screens (use the floating split-view sidebar at `>= 840pt` and direct active-box + floating bottom dock below `840pt`).
8. **No legacy matte modal sheets, redundant `✕` close buttons on swipe-dismissible sheets, or cover leakage**: Never reveal locked box covers, even blurred.
9. **No key-file creation UI and no third-party cloud SDK UI**: Use native password autofill (`AutofillHints.newPassword` / `AutofillHints.password`). Storage supports built-in `iCloud` on Apple and a single generic `Synced Folder` on Android, Windows, and Linux alongside local storage.
10. **No static dark top scrim boxes at scroll offset 0**: Scroll-edge darkening fades in strictly while scrolling.
11. **No muddy dark matte troughs, boxy inner rectangles, or hard divider hairlines inside Liquid Glass popovers**: Nested controls use airy translucent frosted capsules/circles (`AdaptiveGlassColors.trackFill` + `selectedFill`) separated by clean whitespace.

---

## 3. Package Placement & Production Invariants

- **Design System & Package Placement (Mandatory)**: Use **`liquid_glass_suite`** powered directly by **`liquid_glass_renderer: ^1.0.0-dev.3`** (initialized via `LiquidGlass.precache()`, wrapped via `GlassTheme` with dual selectable `GlassOpticalProfile.clear` / `GlassOpticalProfile.regular` profiles, re-exporting `liquid_glass_renderer` unaliased with zero `as lgr` collisions) together with `adaptive_fold_kit`, `liquid_glass_media`, and `manga_reader_kit` from [`AokazeNozomi/liquid_glass_suite`](https://github.com/AokazeNozomi/liquid_glass_suite) (see [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md)). Never hand-roll glass containers, switches, popovers, modal sheets, menus, or dialogs inside `lib/features/`.
  - `liquid_glass_suite`: standard Liquid Glass primitives, controls, inputs, overlays, and motion (`GlassTheme`, `GlassOpticalProfile`, `GlassPresets`, `GlassLayer`, `GlassContainer`, `GlassButton`, `GlassIconButton`, `GlassButtonGroup`, `GlassMenu`, `GlassPullDownButton`, `GlassPopover`, `GlassContextMenu`, `GlassModalSheet`, `GlassDialog`, `showGlassConfirmationDialog`, `GlassSegmentedControl`, `GlassSwitch`, `GlassSlider`, `GlassSearchBar`, `GlassTextField`, `GlassPasswordField`, `GlassPicker`, `GlassGroupedSection`, `GlassListTile`, `GlassMaterialize`, `GlassScrollEdgeEffect`, `InheritedGlassSurfaceStyle`), re-exporting `liquid_glass_renderer` unaliased.
  - `adaptive_fold_kit`: domain-neutral fold/adaptive layout, theme tokens & shared non-glass primitives (`AdaptiveLayoutSpec`, `AdaptiveGlassColors`, `FoldPostureGeometry`, `HingeSplitDeckLayout`, `StudioAdaptiveBackdrop`, `GlassIcon`, `GlassTitlePill`, `GlassPinchColumnZoom`, `GlassDropZone`, `GlassEmptyState`, `GlassFloatingProgressPill`, `MinimalistMasonryGrid`, `FannedFolderCard`, `GlassSelectionHalo`, `VisionActionControl`, `showFoldAwareGlassModal`, `showGlassConfirmDialog`, `showGlassTextPromptDialog`).
  - `liquid_glass_media`: domain-neutral audio/video playback chrome (`AudioStudioCrystalDock`, `CompactVideoTransportDock`, `MediaTransportRow`, `MediaDockWingPill`, `LiquidGlassVideoScrubber`, `SyncedLyricsView`, `DualCaptionsMenu`, `ClipBookmarksPopoverContent`, `MediaActionPlatter`, `MediaSplitDeck`).
  - `manga_reader_kit`: domain-neutral comic/manga reader widgets (`AdaptiveMangaReader`, `ReaderTitlePill`, `ReaderSettingsPopoverContent`, `TabletopReaderDeck`, `PageOverlaySlot`, `MangaPageContextMenuHost`, `SpreadLayoutEngine`).
  - `lib/features/`: strictly Tamalock domain wiring (ViewModels, repositories, vault-specific forms, platform bridges).
- **Standalone External UI Kits**: `liquid_glass_suite`, `adaptive_fold_kit`, `liquid_glass_media`, and `manga_reader_kit` live in the standalone [`AokazeNozomi/liquid_glass_suite`](https://github.com/AokazeNozomi/liquid_glass_suite) repository (consumed as pinned git dependencies) and must have zero `tamalock` imports, zero `part` files, zero sprawling `Widget _build*` helpers, and full Light + Dark Liquid Glass parity.
- **Dart Core + Minimal Swift Mirror**: Dart (`lib/core/`) owns the primary vault core and media/archive parsing; `ios/Packages/TamalockCore` mirrors only crypto + `.tamalock` I/O + encrypted metadata (`<25 MB` RAM for extensions), verified across Dart, Swift, and Kotlin by `test/vectors/pq_vault_vectors.json`.
- **Hybrid PQ Vault & Zero-Plaintext**: `Argon2id` + `ML-KEM-1024/X25519` + `HKDF-SHA-512` + 64 KiB `AES-256-GCM` (`TML2`). Never write plaintext filenames, paths, collections, bookmarks, or EXIF to disk or synced folders; wipe RAM indexes and keys on Lock / Lock on Fold.

---

## 4. Iteration & Verification Workflow

- Run `flutter run -d <SIMULATOR_UDID> --enable-flutter-gpu` on an iOS 18+/26+ Simulator for live Metal Impeller Liquid Glass verification, using Hot Reload (`r`) / Hot Restart (`R`).
- Proactively flag any request that conflicts with the 7 WWDC25 Liquid Glass principles or Section 2 Rejected Traps, explaining the conflict and offering a compliant alternative.
- Run the **Mandatory 7-Principle Pre-Review Audit Checklist** in [`docs/agent/design-tokens-layout-and-audit.md`](docs/agent/design-tokens-layout-and-audit.md) before presenting UI changes.
- Before committing, run `flutter analyze && flutter test` (and `swift test --package-path ios/Packages/TamalockCore` when touching vault crypto or Apple native code).

---

## Reference Docs

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — Post-quantum `.tamalock` v2 cryptographic format, media streaming, and 6-platform architecture
- [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md) — Liquid Glass package catalog, Light + Dark tokens, breakpoints, and microcopy rules
- [`docs/agent/design-tokens-layout-and-audit.md`](docs/agent/design-tokens-layout-and-audit.md) — Icon placement, workspace layout spec, and the Mandatory 7-Principle Pre-Review Audit Checklist
