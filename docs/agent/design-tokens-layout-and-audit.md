# Tamalock Workspace Layout, Icon Placement & Pre-Review Audit

Reference supplement to [`AGENTS.md`](../../AGENTS.md) and [`docs/DESIGN_SYSTEM.md`](../DESIGN_SYSTEM.md). Read before implementing or reviewing UI screens, icons, or workspace layouts.

## 1. Approved Icon Placement (`GlassIcon`)

All chrome icons come from `package:adaptive_fold_kit/icons/glass_icons.dart` (in [`AokazeNozomi/liquid_glass_suite`](https://github.com/AokazeNozomi/liquid_glass_suite)). Never use text labels beside toolbar icons and never fall back to plain `+` icons.

| Action | Icon (`GlassIcon`) | Placement |
| --- | --- | --- |
| Collapse / Expand Sidebar + Settings | `sidebarLeft` + `gear` | Combined `40pt` pill top-left inside the **open** sidebar; standalone `sidebarLeft` `44pt` circle top-left of content header **only** when collapsed. |
| Boxes & Lock Menu (`New Box`, `Open Existing…`, `Lock All`) | `newKey` | Top-right `40pt` circle inside floating sidebar (or upward-morphing menu from compact bottom dock). |
| Import & New Folder Menu | `photoLibrary` | Far-trailing `44pt` standalone circular glass button after a spacer; morphs into `Photo Library`, `Files`, and `New Folder` targeting the current folder. |
| Filter / Sort, Search, More | `filterSort`, `search`, `ellipsis` | Grouped in one `44pt` `GlassButtonGroup` before the spacer. |
| Media Bookmarks, Captions & Audio | `bookmark`, `captions`, Mute | Top-right media HUD platter morphing into Clip Bookmarks and Dual Captions (`①` / `②`) menus. |
| Biometrics & Storage | `faceId`, `fingerprint`, `windowsHello`, `solidLock`, `cloud`, `folderSync`, `device`, `folder` | Monochrome off, translucent sapphire when selected. |

---

## 2. Approved Main Workspace Layout

- **Wide / Tablet / Desktop (`>= 840pt`)**:
  - Full-bleed detail canvas underneath a floating `28pt`-superellipse Liquid Glass sidebar (`264pt` wide, `12pt` inset) with animated collapse/expand.
  - Sidebar header: combined `[sidebarLeft | gear]` `40pt` pill on left + `newKey` `40pt` circle on right, followed by bold `25pt` `Tamalock` title (no `BOXES` micro-label, zero bottom footer bar).
  - Clean monochrome `44pt` capsule box rows with open/closed padlock and tabular item count when unlocked.
  - Single-row `44pt` content header: optional `sidebarLeft` circle (only when collapsed) + `GlassSegmentedControl` Collections bar (with overflow handling; switches to `[<]` + Folder Title inside nested folders) + `[Filter/Sort | Search | •••]` group + spacer + `photoLibrary` circle.
- **Compact (`< 840pt`)**:
  - Lands directly in the active box (or locked gate if all boxes are locked) — zero dedicated Boxes home screen.
  - Single `44pt` top row (`All ⌄` morphing Collections pill + `[Filter/Sort | Search | •••]` + `[photoLibrary]`) paired with a thumb-reachable floating bottom Liquid Glass dock (`[Active Box Switcher Capsule]` + detached `gear` Settings circle; centered `360pt` max-width pill on unfolded portrait / mini tablets).
- **Content Grid (`MinimalistMasonryGrid`)**:
  - `16pt` continuous corners, fanned stacked `FannedFolderCard` tiles with top-right count pill, `2:3` comic covers with bottom scrim title and thin progress bar, square `1:1` audio tiles, and borderless native-aspect photos and videos (capsule duration badges on videos only, zero filenames).

---

## 3. Mandatory 7-Principle Pre-Review Audit Checklist

Before presenting or finalizing any UI change, audit every modified widget against all seven WWDC25 Liquid Glass principles and fix every violation first:

1. **Layer Separation**: Does content scroll full-bleed underneath floating chrome (no `Column` boxing headers above scroll views)? Is Liquid Glass strictly absent from content cards, lists, and form walls?
2. **Real Lensing**: Are all glass surfaces using clear lensing (`GlassTheme` / `GlassPresets` via `liquid_glass_suite` + `liquid_glass_renderer: ^1.0.0-dev.3`) without heavy opaque matte plastic tints, raw Material `AlertDialog` / `PopupMenuButton` / `showModalBottomSheet`, or solid-white sticker chips? Are nested tracks using airy translucent fills (`AdaptiveGlassColors.trackFill`) instead of muddy black grooves?
3. **Zero Glass-on-Glass**: Does every floating container have at most ONE optical glass surface, with `GlassSurfaceStyle.solid` / `InheritedGlassSurfaceStyle(surfaceStyle: GlassSurfaceStyle.solid)` enforced for nested controls? Are custom scrub/magnifier lenses using `GlassSurfaceRole.clearLens` via `liquid_glass_suite` (unaliased `liquid_glass_renderer`)?
4. **Fluid Morphing & Tactile Physicality**:
   - Do menus and popovers morph directly from their originating button/platter (`GlassMenu` / `GlassPopover`) without layering a second glass surface on top of a still-visible button?
   - Do neighboring toolbar controls share a single glass layer / `GlassButtonGroup`?
   - Are there **zero** `Opacity` or `AnimatedOpacity` widgets wrapping any glass surface (use `GlassMaterialize` / visibility parameters instead)?
5. **Concentricity & Continuous Geometry**: Does every nested corner obey `innerRadius = outerRadius - padding`? Are continuous superellipses, circles, and full capsules used everywhere (zero semi-square inner control boxes)?
6. **Adaptive Legibility & Restrained Color**: Do borderless titles, counters, and HUDs remain legible in both Light and Dark modes over dark and bright media? Does `GlassScrollEdgeEffect` stay invisible at scroll offset `0`? Are `GlassIcon` vectors used consistently?
7. **Restraint & Visual Quiet**: Are titles and counters cleanly borderless (no unnecessary glass pills)? Are hard divider hairlines avoided inside popovers in favor of calm spacing? Are duplicate controls removed?
