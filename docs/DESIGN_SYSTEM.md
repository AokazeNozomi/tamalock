# Tamalock Liquid Glass Design System

The single source of truth for **Tamalock**'s Apple iOS 26 / iPadOS 26 **Liquid Glass** tokens, package boundaries, optical rules, iconography, and microcopy across iOS, iPadOS, macOS, Android, Windows, and Linux (powered by **`liquid_glass_suite`** from [`AokazeNozomi/liquid_glass_suite`](https://github.com/AokazeNozomi/liquid_glass_suite) on **`liquid_glass_renderer: ^1.0.0-dev.3`** + Impeller Flutter GPU, with full **Light + Dark** optical parity).

```dart
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
```

---

## 1. Package Boundaries

Standard Liquid Glass controls come directly from **`liquid_glass_suite`** powered by **`liquid_glass_renderer: ^1.0.0-dev.3`** (initialized via `LiquidGlass.precache()`, wrapped via `GlassTheme` with dual selectable `GlassOpticalProfile.clear` / `GlassOpticalProfile.regular` profiles, and re-exporting `liquid_glass_renderer` unaliased with zero `as lgr` collisions). The four domain-neutral UI kits live in the standalone [`AokazeNozomi/liquid_glass_suite`](https://github.com/AokazeNozomi/liquid_glass_suite) repository, consumed via pinned git dependencies in `pubspec.yaml` (zero imports from `tamalock`, zero `part` files, full Light + Dark parity):

- **Core Liquid Glass Suite (`liquid_glass_suite`)**: `GlassTheme`, `GlassThemeData`, `GlassOpticalProfile` (`clear` & `regular`), `GlassPresets`, `GlassLayer`, `GlassContainer`, `GlassButton`, `GlassIconButton`, `GlassButtonGroup`, `GlassMenu`, `GlassPopover`, `GlassPullDownButton`, `GlassContextMenu`, `GlassModalSheet`, `GlassDialog`, `showGlassConfirmationDialog`, `GlassSegmentedControl`, `GlassSwitch`, `GlassSlider`, `GlassSearchBar`, `GlassTextField`, `GlassPasswordField`, `GlassPicker`, `GlassGroupedSection`, `GlassListTile`, `GlassMaterialize`, `GlassScrollEdgeEffect`, `InheritedGlassSurfaceStyle` (re-exporting `liquid_glass_renderer` unaliased).
- **Adaptive & Fold Kit (`adaptive_fold_kit`)**: `AdaptiveLayoutSpec`, `AdaptiveGlassColors`, `FoldPostureGeometry`, `HingeSplitDeckLayout`, `StudioAdaptiveBackdrop`, `GlassIcon`, `GlassTitlePill`, `GlassPinchColumnZoom`, `GlassDropZone`, `GlassEmptyState`, `GlassFloatingProgressPill`, `MinimalistMasonryGrid`, `FannedFolderCard`, `GlassSelectionHalo`, `VisionActionControl`, `showFoldAwareGlassModal`, `showGlassConfirmDialog`, `showGlassTextPromptDialog`.
- **Media Kit (`liquid_glass_media`)**: `LiquidGlassVideoScrubber`, `CompactVideoTransportDock`, `AudioStudioCrystalDock`, `MediaTransportRow`, `MediaDockWingPill`, `SyncedLyricsView`, `DualCaptionsMenu`, `ClipBookmarksPopoverContent`, `MediaActionPlatter`, `MediaSplitDeck`.
- **Manga Reader Kit (`manga_reader_kit`)**: `AdaptiveMangaReader`, `ComicPageSource`, `SpreadLayoutEngine`, `LiquidGlassBookLeafScrubber`, `LiquidGlassVerticalBookLeafRail`, `ReaderSettingsPopoverContent`, `ReaderTitlePill`, `TabletopReaderDeck`, `MangaPageContextMenuHost`, `PageOverlaySlot`.
- **Tamalock App UI (`lib/features/`)**: Strictly domain wiring (ViewModels, repositories, vault forms, platform bridges). Never hand-roll glass containers, switches, popovers, modal sheets, menus, or dialogs inside `lib/features/`.

### Optical Profiles (`GlassOpticalProfile`)

| Profile | Material Recipe (`GlassPresets`) | Role Mapping | Character |
| --- | --- | --- | --- |
| **`Regular`** *(Default)* (`GlassOpticalProfile.regular`) | `LiquidGlassSettings.ios27Regular` + `LiquidGlassAppearance.ios27Regular` (paired with `ios27Clear` for `GlassSurfaceRole.clearLens`) | Floating bars, sidebars, popovers, sheets, and dialogs use `ios27Regular`; transient scrubber thumbs and magnifier lenses use `ios27Clear` | Fitted Apple iOS 27 regular translucent material with high background legibility and clear optical lenses on active interactions. |
| **`Clear`** (`GlassOpticalProfile.clear`) | `LiquidGlassSettings.ios27Clear` + `LiquidGlassAppearance.ios27Clear` (`refractionFitsShape: true`, dispersion `-0.05` dark / `-0.04` light) | All floating chrome, sidebars, popovers, sheets, and dialogs (plus `clearLens` for thumbs/scrubbers) | Smoked-crystal dark / luminous-crystal light optical refraction matching Tamalock's signature crisp Liquid Glass look. |

Switchable live in **Settings → General → Glass Style** (`Clear` | `Regular`).

---

## 2. The 7 Mandatory WWDC25 Liquid Glass Principles

Every screen, popover, modal, and control MUST satisfy all seven principles (WWDC25 Session 219):

1. **Strict Layer Separation**: Liquid Glass belongs exclusively to the floating navigation and control layer (sidebars, toolbars, segmented bars, menus, media HUDs, alerts) — **never** to content cards, lists, settings rows, or form walls. Content scrolls full-bleed underneath floating chrome.
2. **Real Lensing, Not Matte Plastic**: Preserve clear refractive edge bending, specular Fresnel highlights, and delicate negative chromatic edge dispersion (`-0.04` to `-0.08`). Never stack heavy dark matte fills, raw Material `AlertDialog` / `PopupMenuButton` / `showModalBottomSheet`, or solid-white sticker chips.
3. **Zero Glass-on-Glass**: Every floating container has at most **one** optical glass layer. Enforce non-glass nested controls via `surfaceStyle: GlassSurfaceStyle.solid` on `GlassGroupedSection` and `InheritedGlassSurfaceStyle(surfaceStyle: GlassSurfaceStyle.solid)` inside sheets, sidebars, docks, and popovers. Use `GlassSurfaceRole.clearLens` (`liquid_glass_suite`, backed directly by unaliased `liquid_glass_renderer`) for transient pressed/dragged scrubber and magnifier lenses.
4. **Fluid Morphing & Tactile Physicality**:
   - Menus and popovers morph bidirectionally directly from and back into their originating button or platter via `GlassMenu` / `GlassPopover`.
   - Neighboring toolbar controls share a single glass layer / blend group (`GlassButtonGroup`) to blend organically and minimize GPU backdrop captures.
   - **Never wrap glass surfaces in `Opacity` or `AnimatedOpacity`** — animate visibility via `GlassMaterialize` / `LiquidGlassVisibility` optical appearance parameters instead.
5. **Mathematical Concentricity & Continuous Capsule Geometry**: Every nested corner obeys `innerRadius = outerRadius - padding`:
   - Alerts & Prompts: `38pt` outer − `16pt` padding = `22pt` (`44pt` capsule buttons)
   - Modal Sheets: `38pt` outer − `14pt` padding = `24pt` recessed capsules
   - Reader Settings Popover: `34pt` outer − `12pt` padding = `22pt`
   - Filter / Action Popovers: `32pt` outer − `14pt` padding = `18pt`
   - Compact Menus: `26pt` outer − `8pt` padding = `18pt`
   - Toolbar Platters: `22pt` outer (`44pt` tall) − `5pt` padding = `17pt`
   - Segmented Bars: `21pt` outer (`42pt` tall) − `4pt` inset = `17pt`
   - Password Capsules + Biometric Button: `26pt` outer (`52pt` tall) − `7pt` padding = `19pt`
6. **Adaptive Legibility & Restrained Color**: Borderless titles, counters, and HUDs adapt luminance and subtle drop shadows over both dark and light backdrops. `GlassScrollEdgeEffect` stays invisible at scroll offset `0` and feathers in smoothly only while scrolling. Keep chrome monochrome; reserve translucent sapphire strictly for primary CTAs and active states.
7. **Restraint & Visual Quiet**: Never wrap plain titles, counters, or passive labels in glass pills. Avoid hard divider hairlines inside popovers in favor of calm spacing and concentric grouping.

---

## 3. Adaptive Semantic Tokens (`AdaptiveGlassColors`)

Defined in `package:adaptive_fold_kit/theme/adaptive_glass_colors.dart` (from [`AokazeNozomi/liquid_glass_suite`](https://github.com/AokazeNozomi/liquid_glass_suite)) and registered as a `ThemeExtension` in `lib/shared/theme.dart`:

| Token | Dark (`AdaptiveGlassColors.dark`) | Light (`AdaptiveGlassColors.light`) | Role |
| --- | --- | --- | --- |
| `labelPrimary` | `#F5F5F7` | `#1C1C1E` | Primary labels and headings |
| `labelSecondary` | `#9898A0` | `#6E6E73` | Secondary metadata and subtitles |
| `labelTertiary` | `#636366` | `#8E8E93` | Quiet tertiary labels and hints |
| `accent` | `#0A84FF` | `#007AFF` | Primary translucent sapphire CTA & active selection |
| `accentLink` | `#409CFF` | `#007AFF` | Borderless inline action links (`View Contents`, `Open Existing…`) |
| `destructive` | `#FF453A` | `#FF3B30` | Restrained destructive text/tint (zero glow) |
| `cardFill` | `#16181F` | `#EAECEF` | Content-layer `.insetGrouped` cards (never glass) |
| `cardBorder` | `0x1EFFFFFF` | `0x16000000` | Subtle hairline card border |
| `trackFill` | `0x16FFFFFF` | `0x12000000` | Airy nested selector/scrubber tracks inside glass |
| `selectedFill` | `0x28FFFFFF` | `0x1F000000` | Gliding pearl-frosted nested selection indicator |
| `scrimBarrier` | `0x78000000` | `0x42000000` | Modal sheet & dialog backdrop scrim |

Ambient backdrop: `StudioAdaptiveBackdrop` (seamless obsidian in Dark mode, soft studio neutral in Light mode — never reveals locked box covers, even blurred).

---

## 4. Adaptive & Foldable Breakpoints (`AdaptiveLayoutSpec`)

Driven strictly by live viewport `Size` and `MediaQuery.displayFeatures` (hinge bounds & `postureHalfOpened`) with zero device-model hardcoding:

- **Navigation Shell**: Floating bottom Liquid Glass dock (`[Active Box Switcher] [Settings]`) below `840pt` width (centered `360pt` max-width pill on unfolded portrait / mini tablets); collapsible floating Liquid Glass sidebar at `>= 840pt`.
- **Collections & Masonry**: Compact `All ⌄` morphing pill auto-expands into an inline segmented bar with overflow handling at content widths `>= 540pt`. Fluid masonry column counts scale from live content width (`PinchColumnZoom` 4 ↔ 6 ↔ 8 in reader pages).
- **Modals**: Bottom-docked `38pt` floating sheet below `600pt`, centered `392pt` form sheet at `>= 600pt`, fold-aware via `showFoldAwareGlassModal` so text inputs never span a hinge.
- **Tabletop & Book Pose**: Top-level Back (`<`) and Close (`✕`) stay anchored at the root window's top-left corner; media/reader decks split cleanly across hinge bounds via `HingeSplitDeckLayout`.

---

## 5. Iconography (`GlassIcon`)

All chrome icons are SF-Symbol-proportioned custom vectors in `package:adaptive_fold_kit/icons/glass_icons.dart` (from [`AokazeNozomi/liquid_glass_suite`](https://github.com/AokazeNozomi/liquid_glass_suite); never plain `+` icons or text labels beside toolbar icons):

`sidebarLeft`, `newKey`, `photoLibrary`, `gear`, `solidLock`, `lockClosed`, `lockOpen`, `filterSort`, `search`, `ellipsis`, `faceId`, `fingerprint`, `windowsHello`, `close`, `checkmark`, `folder`, `folderSync`, `cloud`, `device`, `chevronLeft`, `doublePage`, `sliders`, `share`, `trash`, `captions`, `waveform`, `translate`, `liveText`, `bookmark`, `lasso`, `chapters`, `library`, `document`.

---

## 6. Microcopy Rules

1. **Standard Platform Labels**: Use `Photo Library`, `Files`, `New Folder`, `Settings`, `Box Settings`, `Tamalock`, `Lock All`.
2. **Never Restate Labels**: Omit helper subtitles that merely rephrase their heading; keep subtitles only when stating a concrete consequence (*"Moves Photos to Recently Deleted."*).
3. **Zero Filler**: Empty states and confirmations stay terse and concrete (2–7 words: *"Empty Box"*, *"This cannot be undone."*).
