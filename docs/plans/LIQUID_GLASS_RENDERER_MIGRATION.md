# Migration Plan: `liquid_glass_widgets` → `packages/liquid_glass_kit` (`liquid_glass_renderer: ^1.0.0-dev.3`)

## Locked-In Decisions
1. **Separate Workspace Packages**: Create `packages/liquid_glass_kit` (pure `liquid_glass_renderer`-backed primitives, animations, controls, and overlays) alongside `packages/adaptive_fold_kit` (fold/adaptive layout engine, icons, backdrops, masonry, fold-aware modal wrappers). Zero `tamalock` imports in any package.
2. **Dual Optical Profiles (`GlassOpticalProfile`)**:
   - `GlassOpticalProfile.clear`: Smoked-crystal dark / luminous-crystal light `LiquidGlassSettings.ios27Clear` + `LiquidGlassAppearance.ios27Clear` across all floating chrome (restoring the `lock_box_app` aesthetic).
   - `GlassOpticalProfile.regular`: `LiquidGlassSettings.ios27Regular` + `LiquidGlassAppearance.ios27Regular` for standard floating bars, sidebars, popovers, and sheets, with `ios27Clear` reserved for media/reader HUDs and clear refractive lenses.
   - Live switchable in **Settings → General → Glass Style** (`Clear` | `Regular`) so both profiles can be evaluated directly on hardware/simulators.
3. **Single Engine**: Remove `liquid_glass_widgets` completely; `packages/liquid_glass_kit` re-exports `liquid_glass_renderer: ^1.0.0-dev.3` unaliased (no `as lgr` collisions) and preserves all `liquid_glass_widgets` animations and interaction physics (MIT-attributed in `packages/liquid_glass_kit/NOTICE`).

## Milestones
0. **Scaffold `packages/liquid_glass_kit` Core & Motion** *(Done)*: Theme/presets (`clear` & `regular`), `GlassLayer`, `LiquidMorphPhysics` / `GlassMorphController`, `GlassMaterialize` (via native `LiquidGlassVisibility`), `GlassScrollEdgeEffect`, `GlassContainer`, `GlassButton` / `GlassIconButton` / `GlassButtonGroup` (`LiquidStretch` + `GlassGlow`), and tests.
1. **Interactive Controls, Overlays & Solid Form Widgets** *(Done)*: `GlassSegmentedControl`, `GlassSwitch`, `GlassSlider`, `GlassMenu` / `GlassPullDownButton`, `GlassPopover`, `GlassContextMenu`, `GlassModalSheet`, `GlassDialog` / `showGlassConfirmationDialog`, `GlassSearchBar`, `GlassTextField` / `GlassPasswordField` / `GlassPicker`, `GlassGroupedSection` / `GlassListTile`, and widget tests.
2. **Migrate Workspace Kits** *(Done)*: Switch `adaptive_fold_kit`, `liquid_glass_media`, and `manga_reader_kit` from `liquid_glass_widgets` to `liquid_glass_kit`, remove `as lgr` aliasing, and pass standalone `flutter analyze && flutter test`.
3. **Migrate Tamalock App & Add Live Glass Style Toggle** *(Done)*: Wire `GlassTheme` + `AppPreferences.glassOpticalProfile` + Settings toggle, migrate all `lib/ui/` views, remove `liquid_glass_widgets` from root `pubspec.yaml`, verify zero remaining references and passing tests.
4. **Docs Update & Live Impeller Dual-Profile Verification** *(Done)*: Updated `AGENTS.md`, `docs/DESIGN_SYSTEM.md`, and `docs/agent/design-tokens-layout-and-audit.md`; passed `flutter analyze` (0 issues), all 148 Dart tests across root + 4 workspace kits, 11/11 Swift tests, and live iPadOS Metal Impeller (`FLTEnableFlutterGPU`) verification across both `Clear` and `Regular` profiles in Light & Dark modes.
