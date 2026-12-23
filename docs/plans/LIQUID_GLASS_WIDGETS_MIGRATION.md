# Migration Plan: `packages/liquid_glass_kit` → `liquid_glass_widgets`

## Goal
Replace Tamalock's hand-rolled `packages/liquid_glass_kit` (38 files, 9,336 LOC) with the maintained **`liquid_glass_widgets: ^1.32.0`** package ([sdegenaar/liquid_glass_widgets](https://github.com/sdegenaar/liquid_glass_widgets)), keeping `liquid_glass_renderer` scoped (`as lgr`) only where custom scrub/magnifier lenses genuinely require it.

## Locked-In Decisions
- **Style Preset**: `const GlassThemeData.ios27()` wrapped via `LiquidGlassWidgets.wrap(adaptiveQuality: true, respectSystemAccessibility: true, brightnessResolver: Theme.maybeBrightnessOf, ...)`, initialized via `await LiquidGlassWidgets.initialize()` in `main.dart`.
- **Shared Non-Glass Primitives**: Extracted into a small standalone workspace package **`packages/adaptive_fold_kit`** (`FoldPostureGeometry`, `HingeSplitDeckLayout`, `AdaptiveLayoutSpec`, `GlassPinchColumnZoom`, `GlassIcon`, `StudioAdaptiveBackdrop`, and `showFoldAwareGlassModal`) so `liquid_glass_media` and `manga_reader_kit` remain standalone with zero `tamalock` imports and zero hand-rolled glass controls.
- **No Symbol Collisions**: Never import `liquid_glass_widgets` and `liquid_glass_renderer` unaliased in the same file. Import `liquid_glass_renderer` strictly as `as lgr` where needed.
- **No Glass-on-Glass**: Use `surfaceStyle: GlassSurfaceStyle.solid` on `GlassGroupedSection` / list cards and `InheritedGlassSurfaceStyle(surfaceStyle: GlassSurfaceStyle.solid, ...)` inside `GlassModalSheet`.

## Milestones
0. **Dependency Probe & Bootstrap** *(Done)*: Add `liquid_glass_widgets: ^1.32.0`, scaffold `packages/adaptive_fold_kit`, wire `LiquidGlassWidgets.initialize()` / `.wrap()`, and verify clean macOS + iOS simulator builds.
1. **Settings, Box Settings, Auth & Modals** *(Done)*: Migrate `settings`, `box_settings`, `box_auth`, `compact_boxes_sheet`, and `first_run_welcome_view`.
2. **Workspace, Floating Sidebar & Box Browser** *(Done)*: Migrate `workspace_view`, `vault_sidebar`, `browser_top_bar`, `box_browser_view`, `browser_item_cards`, `browser_selection_dock`; move single-caller browser/workspace widgets into `lib/ui/`.
3. **`packages/liquid_glass_media` + Audio, Video & Photo Viewers** *(Done)*: Migrate `liquid_glass_media` and `audio_player`, `video_player`, `photo_viewer`.
4. **`packages/manga_reader_kit` + Manga Reader** *(Done)*: Migrate `manga_reader_kit` and `manga_reader_view`.
5. **Delete `packages/liquid_glass_kit` & Finalize Docs** *(Done)*: Remove `packages/liquid_glass_kit` + `example/`, delete legacy shims, update `AGENTS.md` and `docs/DESIGN_SYSTEM.md`, run full analyze + Dart/Swift tests + macOS & iOS builds + live Impeller screenshot verification.
