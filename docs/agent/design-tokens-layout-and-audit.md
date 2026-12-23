# Tamalock Design Tokens, Iconography, Layout & Pre-Review Audit

Extracted verbatim from root `AGENTS.md`. Read before implementing or reviewing UI screens, icons, workspace layout, or optical presets.

### Design Library & Tokens

- **Single Source of Truth**: Reuse every token, glass primitive, morphing menu controller, dialog, scroll-edge fade, content card, and icon from **`lib/design_system/design_system.dart`** (documented in **`docs/DESIGN_SYSTEM.md`**). Never reimplement one-off glass containers, Material dialogs, switches, scrubbers, or scroll-edge gradients in individual screens.
- **iOS 17.0+ Parity (`liquid_glass_renderer`)**: All Liquid Glass chrome (`lib/widgets/liquid_glass.dart`) is powered by [`liquid_glass_renderer`](https://pub.dev/packages/liquid_glass_renderer) (`1.0.0-dev.3`, Impeller + Flutter GPU via `FLTEnableFlutterGPU` in `ios/Runner/Info.plist`, `LiquidGlass.precache()` in `lib/main.dart`) across **iOS 17–26+ physical devices** (and iOS 18+/26+ Simulators; Apple's older iOS 17.0 Simulator caps Metal constant buffers at 14, so use an iOS 18+/26+ Simulator for live GPU previews).
- **Optical Presets (`TamalockGlassPresets` in `lib/widgets/liquid_glass.dart`)**:
  - Uses `LiquidGlassSettings.ios27Clear` (`glintLuminance: 2.34`, `glintFaceGain: 3.58`, `transmittance: 0.954`) paired with smoked-crystal tinting (`0x66101218` regular, `0x4A1D202A` elevated, `0x8C08090D` recessed input, `0x5A242730` media HUD, `0x880A84FF` translucent sapphire) and subtle negative dispersion (`-0.04` to `-0.08`).
- **Color Tokens (`lib/theme/app_theme.dart`)**:
  - Ambient Backdrop: `StudioGraphiteBackdrop` (`#0E1015` → `#07080B` → `#030305`) over `#000000` canvas.
  - Translucent Selected Blue Glass (integrated Face ID toggle — **Option D**): `#380A84FF` fill + `0.75px` `#66409CFF` rim + `#5EB0FF` icon.
  - Primary Translucent Sapphire Glass Capsule (`Create Box` / `Add Box`): `LiquidGlassAppearance.ios27Clear(tint: Color(0x880A84FF))` + white label.
  - Restrained Native Link Accent: `#409CFF` (borderless `View Contents` link).
  - Text hierarchy: `#F5F5F7` primary, `#8E8E93` secondary, `#636366` tertiary.
  - Destructive / error text only: `#FF453A` (restrained, never glowing).

---

## 2. Approved Iconography (`lib/widgets/tamalock_icons.dart`)

All chrome icons are SF-Symbol-proportioned custom vector `CustomPainter` icons. Never use text labels on toolbar icons and never fall back to generic `+` icons.

| Action | Approved Icon | Placement |
| --- | --- | --- |
| Collapse / Expand Sidebar + Settings | `TamalockIcon.sidebarLeft` + `TamalockIcon.gear` | Combined `40pt` pill top-left inside the **open** sidebar; standalone `sidebarLeft` `44pt` circle top-left of content header **only** when collapsed. |
| Boxes & Lock Menu (`New Box`, `Open Existing…`, `Lock All`) | `TamalockIcon.newKey` (**N3** horizontal key) | Top-right `40pt` circle inside floating sidebar; morphs a smoked-crystal `LiquidGlassMenuSurface` directly over the button containing `New Box`, `Open Existing…`, and (when unlocked boxes exist) `Lock All` with open count. |
| Import & New Folder Menu | `TamalockIcon.photoLibrary` (`photo.on.rectangle.angled`) | Far-trailing `44pt` standalone circular glass button in content header after a spacer; morphs a `LiquidGlassMenuSurface` directly over the button with **`Photo Library`**, **`Files`**, and **`New Folder`** (all targeting the currently open nested folder). |
| Filter / Sort, Search, More | `TamalockIcon.filterSort`, `search`, `ellipsis` | Grouped together in one `44pt` `LiquidGlassPlatter` before the spacer. |
| Video Captions & Audio | `TamalockIcon.captions` (`captions.bubble` / `.fill`) + Mute | Grouped in top-right `44pt` `LiquidGlassPlatter` (`[Captions \| Mute]`) in video player; single-surface morph handoff into smoked-crystal Captions Menu (`Off`, embedded tracks, auto-matched sidecar & imported tracks, `Import Subtitles…`). |
| Unlock / Biometrics / Storage | `TamalockIcon.faceId`, `solidLock`, `cloud`, `device`, `folder` | Monochrome white/grey off, Option D translucent sapphire glass (`#380A84FF` / `#5EB0FF`) when selected. |

---

## 3. Approved Main Workspace Layout

- **iPadOS 26 Floating Split-View (`lib/screens/vault_home_screen.dart`)**:
  - Full-bleed detail canvas underneath a floating `28pt`-superellipse smoked-crystal Liquid Glass sidebar (`264pt` wide, `12pt` inset) with animated slide/padding on collapse/expand.
  - Header row inside sidebar: combined `[sidebarLeft | gear]` `40pt` pill on left + `newKey` `40pt` circle on right, followed by bold `25pt` `Tamalock` title (no `BOXES` micro-label, zero bottom footer bar).
  - Clean monochrome `44pt` capsule box rows (`borderRadius: 22`) with outline open/closed padlock and tabular item count when unlocked.
- **Content Pane (`lib/screens/box_browser_screen.dart`)**:
  - **iPad (`width >= 760` — Single-Row Header)**: Optional `sidebarLeft` `44pt` circle (only when sidebar collapsed) + `44pt` `LiquidGlassSegmentedBar` **Collections** pill (`All` + user-created custom collections) with smart overflow handling (surfaces an overflow `⌄` morphing circle when collections exceed available width, or collapses to `All ⌄` in narrow Split-View — zero redundant box title at top since the active box is highlighted in the sidebar; inside nested folders, shows `[<]` + Folder Title & parent breadcrumb) + grouped `44pt` `[Filter/Sort | Search | •••]` Liquid Glass capsule + `10pt` spacer + trailing `44pt` `photoLibrary` circle.
  - **Compact iPhone (`width < 760` — Direct 3B Bottom-Dock Layout)**: Zero dedicated "Boxes" home screen — lands directly in the active box (or Aidoku-style locked gate if all boxes are locked). Single `44pt` top row (`All ⌄` morphing Collections glass pill on left + `[Filter/Sort | Search | •••]` + `[photoLibrary]` on right; switches to `[<]` + Folder Name inside nested folders) paired with a thumb-reachable floating `52pt` bottom Liquid Glass dock (`[Active Box Switcher Capsule]` morphing seamlessly upward into the box list + `New Box` / `Open Existing…` / `Lock All`, plus detached `52pt` `gear` Settings circle).
  - **Content Grid**: **Minimalist Masonry** (MyMind / Eagle style) with `16pt` continuous corners — fanned stacked folder cards with top-right count pill (supports arbitrary folder nesting), `2:3` comic covers with Aidoku-style bottom scrim title + thin reading progress bar, borderless native-aspect photos and videos with zero filenames and capsule duration badges on videos only.

---

### Mandatory 7-Principle Pre-Review Audit Checklist

Before presenting ANY screen, modal, menu, or redesign to the user for review, audit every modified and touched widget against all seven WWDC25 Liquid Glass principles and fix every violation first:

1. **Layer Separation**: Is content scrolling full-bleed underneath floating chrome (no `Column` boxing headers above scroll views)? Is Liquid Glass strictly absent from content cards, lists, and form walls?
2. **Real Lensing**: Are all glass surfaces using `ios27Clear` + luminous smoked-crystal tinting (`<= 0x68` alpha for floating popovers/chrome, never `> 0x78` muddy dark plastic) with real refraction and negative dispersion? Are nested tracks using airy translucent white glass washes (`0x14–0x18FFFFFF`) instead of muddy black troughs (`0x30000000`)? Are there **zero** leftover Material `AlertDialog`, `PopupMenuButton`, `showModalBottomSheet`, or solid-white sticker chips?
3. **Zero Glass-on-Glass**: Does every floating container have at most ONE `LiquidGlass` surface, with nested controls using translucent fills (`NestedGlassCircleButton`, `LiquidGlassMenuItem`, `LiquidGlassSegmentedBar(nested: true)`) — reserving `LiquidGlass.withOwnLayer(settings: activeLens)` strictly for temporary pressed/dragged interactive thumbs/loupes?
4. **Fluid Morphing & Tactile Physicality**:
   - Do all menus/popovers morph bidirectionally directly out of and back into their originating button's exact `Rect` (`LiquidGlassMorphMenuController`, zero detached gap), **handing off the originating button/platter (`visibility: 0` while morphed)** so ONE continuous glass surface transforms into the menu rather than layering a second glass sheet on top of a still-visible button?
   - Do neighboring controls share ONE `LiquidGlassLayer` + `LiquidGlassBlendGroup`?
   - Do interactive glass surfaces respond with `LiquidStretch` + `GlassGlow`, and do ALL switches, scrubbers, and nested segmented/capsule selectors glide smoothly and bloom into clear refractive lenses on touch/drag?
   - Are there **zero** `Opacity` or `AnimatedOpacity` widgets wrapping any `LiquidGlass` (always animate `LiquidGlassAppearance(..., visibility: t)` instead)?
5. **Concentricity & Continuous Geometry**: Does every nested corner obey `innerRadius = outerRadius - padding` (e.g., `38 - 16 = 22` on dialogs, `34 - 12 = 22` on Reader Settings, `26 - 8 = 18` on menus, `22 - 5 = 17` on platters)? Are continuous superellipses, circles, and **true full capsules (`borderRadius: 999`)** used everywhere — zero semi-square `11–14pt` inner control boxes?
6. **Adaptive Legibility & Restrained Color**: Do borderless titles, counters, and HUDs adapt luminance/shadows over both pure black and bright white backgrounds (e.g. Paper White reader backdrop)? Does scroll-edge feathering start at `opacity == 0` at scroll offset `0`? Are SF-Symbol-proportioned `TamalockIcon` glyphs used consistently?
7. **Restraint & Visual Quiet**: Are titles and counters cleanly borderless (no unnecessary glass pills)? Are hard divider hairlines avoided inside popovers in favor of calm spacing and concentric grouping? Are duplicate controls removed, toolbars minimal, and scale-dependent frost/shadow mass applied?
