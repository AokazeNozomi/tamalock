# Tamalock Liquid Glass Design Library

The single source of truth for **Tamalock**'s Apple iOS 26 / iPadOS 26 **Liquid Glass** tokens, reusable Flutter widgets, single-surface morphing architecture, iconography, and microcopy across iOS, iPadOS, macOS, Android, Windows, and Linux (`17.0+`, powered by **`liquid_glass_widgets: ^1.32.0`** + Impeller Flutter GPU, with `liquid_glass_renderer` scoped strictly to custom scrub/magnifier lenses, and full **Light + Dark** optical parity).

```dart
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
```

Standard Liquid Glass controls come directly from **`liquid_glass_widgets: ^1.32.0`** (`const GlassThemeData.ios27()`, initialized via `await LiquidGlassWidgets.initialize()` and wrapped via `LiquidGlassWidgets.wrap(...)`). Domain-neutral Tamalock packages live under `packages/` (new reusable UI primitives **must** be planned and built directly in the appropriate package, never duplicated inside `lib/ui/`):
- **Core Liquid Glass Primitives (`liquid_glass_widgets`)**: `GlassContainer`, `GlassButton`, `GlassIconButton`, `GlassButtonGroup`, `GlassMenu`, `GlassPopover`, `GlassModalSheet`, `GlassDialog`, `GlassSegmentedControl`, `GlassSwitch`, `GlassSlider`, `GlassTextField`, `GlassGroupedSection`, `GlassListTile`, `GlassNavigationBar`, `GlassMaterialize`, `GlassScrollEdgeEffect`, `InheritedGlassSurfaceStyle`
- **Adaptive & Fold Kit (`packages/adaptive_fold_kit/`)**: `AdaptiveLayoutSpec`, `AdaptiveGlassColors`, `FoldPostureGeometry`, `HingeSplitDeckLayout`, `StudioAdaptiveBackdrop`, `GlassIcon`, `GlassTitlePill`, `GlassPinchColumnZoom`, `GlassDropZone`, `GlassEmptyState`, `GlassFloatingProgressPill`, `MinimalistMasonryGrid`, `FannedFolderCard`, `GlassSelectionHalo`, `VisionActionControl`, `showFoldAwareGlassModal`, `showGlassConfirmDialog`, `showGlassTextPromptDialog`
- **Media Kit (`packages/liquid_glass_media/`)**: `LiquidGlassVideoScrubber` (scoped `liquid_glass_renderer`), `CompactVideoTransportDock`, `AudioStudioCrystalDock`, `MediaTransportRow`, `MediaDockWingPill`, `SyncedLyricsView`, `DualCaptionsMenu`, `ClipBookmarksPopoverContent`, `MediaActionPlatter`, `MediaSplitDeck`
- **Manga Reader Kit (`packages/manga_reader_kit/`)**: `ComicPageSource`, `SpreadLayoutEngine`, `LiquidGlassBookLeafScrubber` & `LiquidGlassVerticalBookLeafRail` (scoped `liquid_glass_renderer`), `ReaderSettingsPopoverContent`, `ReaderTitlePill`, `TabletopReaderDeck`, `MangaPageContextMenuHost`, `PageOverlaySlot`, `AdaptiveMangaReader`

---

## 1. The 7 Mandatory WWDC25 Liquid Glass Principles

Every screen, popover, dialog, and control MUST satisfy all seven principles (WWDC25 Session 219):

1. **Strict Layer Separation**: Liquid Glass belongs exclusively to the floating navigation/control layer (sidebars, toolbars, segmented bars, morphing menus, media HUDs, alerts) — **never** to content cards, lists, settings rows, or form walls. Content scrolls full-bleed underneath floating chrome.
2. **Real Lensing, Not Matte Plastic**: Always use `LiquidGlassSettings.ios27Clear` with smoked-crystal tinting (`<= 0x78` alpha for floating menus/chrome) and negative chromatic edge dispersion (`-0.04` to `-0.08`). Never use matte `ios27Dark` high-opacity fills, raw Material `AlertDialog`, `PopupMenuButton`, `showModalBottomSheet`, or solid-white sticker chips.
3. **Zero Glass-on-Glass**: Every floating surface has at most **one** `LiquidGlass` layer. Controls inside glass containers use translucent non-glass fills (`NestedGlassCircleButton`, `LiquidGlassMenuItem`, `LiquidGlassSegmentedBar(nested: true)`). Reserve `LiquidGlass.withOwnLayer(settings: TamalockGlassPresets.activeLens)` exclusively for transient pressed/dragged interactive thumbs and loupes.
4. **Fluid Single-Surface Morphing & Tactile Physicality**:
   - Menus and popovers morph bidirectionally directly **from** and **back into** their originating button/platter's exact `Rect` via `LiquidGlassMorphMenuController` (`_MorphSizeBox`).
   - The originating button/platter hands off (`visibility: 0.0` while `morphedNotifier.value == true`) and adjacent occluded controls yield so **one continuous glass surface transforms into the menu** — never layering a second glass surface on top of a still-visible button.
   - Share ONE `BackdropGroup` + `LiquidGlassLayer(useBackdropGroup: true)` + `LiquidGlassBlendGroup` so each frame performs a single GPU backdrop capture.
   - Interactive glass uses `LiquidStretch` + `GlassGlow`; switches, scrubbers, and segmented controls bloom into clear refractive lenses on press/drag.
   - **Never wrap `LiquidGlass` in `Opacity` or `AnimatedOpacity`** — animate `visibility` (`LiquidGlassAppearance(..., visibility: t)`) instead.
5. **Mathematical Concentricity & Continuous Capsule Geometry**: Every nested radius obeys `innerRadius = outerRadius - padding`:
   - Alerts & Prompts: `38pt` outer − `16pt` padding = `22pt` (`44pt` full-capsule buttons)
   - Reader Settings Popover (LG1): `34pt` outer − `12pt` padding = `22pt` (concentric `52pt` tab capsule & `50pt` tap-zone bar; `36–42pt` full capsules)
   - Filter / Action Popovers: `32pt` outer − `14pt` padding = `18pt` (`36pt` segmented bars & `18pt` menu items)
   - Compact Menus: `26pt` outer − `8pt` padding = `18pt` (`LiquidGlassMenuItem`)
   - Toolbar Platters: `22pt` outer (`44pt` tall) − `5pt` padding = `17pt` (`34pt` inner slots)
   - Segmented Bars: `21pt` outer (`42pt` tall) − `4pt` inset = `17pt` sliding platter
   - Password Capsules + Integrated Face ID: `26pt` outer (`52pt` tall) − `7pt` padding = `19pt` (`38pt` Face ID circle)
   - Compact Modal Sheets: `42pt` outer − `16pt` padding = `26pt` (`52pt` capsules)
6. **Adaptive Legibility & Restrained Color**: Borderless titles, counters, and HUDs adapt luminance and shadows over both pure black and bright white backgrounds (`ReaderBackdrop.light`). Scroll-edge feathering (`LiquidGlassScrollEdgeFade`) starts at `opacity == 0` at rest. Chrome stays achromatic/monochrome; translucent sapphire (`0x880A84FF` / `0x380A84FF`) is reserved strictly for primary CTAs and active states.
7. **Restraint & Visual Quiet**: Never wrap plain titles or counters in unnecessary glass pills. Eliminate duplicate controls and match frost/shadow mass to surface scale.

---

## 2. Optical Presets & Tokens

### Optical Presets (`TamalockGlassPresets`)
| Preset | Frost | Dispersion | Highlight | Use Case |
| --- | --- | --- | --- | --- |
| `toolbar` | `4.0` | `-0.06` | `0.84` | `44pt` toolbar circles, platters, segmented bars, inline capsules |
| `clear` | `8.0` | `-0.08` | `0.96` | Luminous media & reader HUDs (visible over pure `#000000` & bright pages) |
| `menu` | `10.0` | `-0.06` | `0.84` | Morphed menus & popovers (`LiquidGlassMorphMenuController`) |
| `popover` | `6.5` | `-0.075` | `1.08` | Single-crystal LG1 settings popovers (`tint: 0x620D1018`, `r=34`, `contourStrength: 0.56`) |
| `regular` | `14.0` | `-0.04` | `0.74` | Large floating containers (iPadOS `28pt` floating sidebar, dialogs) |
| `activeLens` | `0.0` | `-0.22` | `0.92` | Clear unfrosted refractive crystal thumb/loupe while pressed or dragged |

### Smoked-Crystal Appearances (`TamalockGlassPresets`)
| Appearance | Tint | Role |
| --- | --- | --- |
| `regularAppearance` | `0x66101218` | Default floating chrome & sidebar |
| `elevatedAppearance` | `0x4A1D202A` | Raised primary triggers (`Import`, `Storage Location`) |
| `recessedAppearance` | `0x8C08090D` | Recessed input wells (`Password`, `Name`) |
| `clearAppearance` | `0x5A242730` | Media & manga reader HUDs (`hudAppearanceWithVisibility(t)`) |
| `sapphireAppearance` | `0x880A84FF` | Primary translucent sapphire CTA (`Create Box` / `Add Box`) |

### Color Tokens (`AppTheme`)
- **Canvas**: `#000000` (`AppTheme.canvasPure`) + `StudioGraphiteBackdrop` (`#0E1015` → `#07080B` → `#030305`)
- **Content Cards (`.insetGrouped`)**: `0xC81C1D22` fill, `0x22FFFFFF` `0.65px` hairline, `26pt` radius
- **Selected Translucent Blue (Option D)**: `0x380A84FF` fill, `0x66409CFF` `0.75px` rim, `#5EB0FF` glyph
- **Native Link Accent**: `#409CFF` (`kTamalockAccent`)
- **Text Hierarchy**: `#F5F5F7` primary · `#8E8E93` secondary · `#636366` tertiary
- **Destructive**: `#FF453A` (restrained text/tint only, zero glow)

---

## 3. Reusable Component Catalog (`packages/*` + `liquid_glass_widgets`)

### Floating Glass Chrome
- **`LiquidGlassSurface`**: Configurable floating superellipse glass container (`ownLayer: true` automatically enables `useBackdropGroup: true`). Supports optical `visibility` (`0.0..1.0`) scaling surface, shadows, and child opacity together.
- **`LiquidGlassCircleButton`**: `44pt` (default) circular/capsule toolbar button with `LiquidStretch`, `GlassGlow`, optional `badgeCount`, `clear` media HUD mode, and `visibility` handoff (`<= 0.001` preserves exact layout `Size` and `GlobalKey` without painting glass).
- **`LiquidGlassPlatter` + `LiquidGlassPlatterButton`**: Grouped `44pt` capsule toolbar (`[Filter/Sort | Search | •••]`, `[Info | Share | Trash]`) with `34pt` (`r=17`) tactile press-scale slots and `visibility` handoff.
- **`NestedGlassCircleButton`**: Non-glass translucent circle button for controls nested inside an outer glass container (e.g. `newKey` inside the floating sidebar).
- **`LiquidGlassTintedPill`**: Standalone capsule switching smoothly between `regularAppearance` and `sapphireAppearance`.

### Interactive Refractive Controls
- **`LiquidGlassSegmentedBar`**: Continuous spring-sliding segmented control (`height: 42` standalone or `nested: true, height: 36` inside popovers). Pressing or dragging across segments transforms the selection indicator into a clear unfrosted `activeLens` refractive crystal loupe. Supports optical `visibility`.
- **`LiquidGlassCapsuleSelector`**: Airy `0x16FFFFFF` translucent frosted full-capsule selector for nested icon, text, or schematic segments inside popovers (`LG1` Direction, Page Layout, Pillarbox, Page Turn, Tap Zones) — zero muddy matte troughs, gliding pearl-frosted thumb that blooms into a temporary `activeLens` crystal on touch/drag, full VoiceOver `Semantics`.
- **`ReaderSettingsPopoverContent`** (`lib/widgets/reader_settings_popover.dart`): Approved **LG1 Single-Crystal** 3-tab (`Reading` · `Display` · `Controls`) Reader Settings popover morphed directly from the top-right HUD button via `LiquidGlassMorphMenuController` (`width: 316`, `borderRadius: 34`, `tint: 0x620D1018`, `settings: TamalockGlassPresets.popover`). Features connected SF-Symbol icons, full-pill specular Backdrop & true-to-life diagonal Page Filter glass lozenges with inline selected filter name, balanced `4:3` iPad Tap Zone schematics, zero hard dividers, and persistent dimmed rows for inapplicable modes.
- **`LiquidGlassSwitch`**: Apple iOS 26 toggle (`58×28pt` regular, `50×26pt` compact) supporting tap and horizontal drag; its elongated pill thumb swells into a clear refractive `activeLens` crystal while held or dragged.
- **`LiquidGlassScrubber`**: Bidirectional elastic scrubber (`reversed: true` fills **Right → Left** for RTL manga; `reversed: false` fills **Left → Right** for LTR/Scroll/Video). Touching or scrubbing swells the pill thumb into a clear `activeLens` crystal lens.
- **`LiquidGlassBookLeafScrubber` + `LiquidGlassVerticalBookLeafRail`** (+ `LiquidGlassBookLeafSlot`): Approved reader progress bar & companion right-edge vertical rail.
  - **Resting State**: Sleek `38pt` horizontal (`32pt` vertical) smoked-crystal Liquid Fill Bar with bulging crystal handle and single first-page counter (`85 / 210`, zero arrows).
  - **Drag State (Book-Leaf Accordion Deck)**: Single glass surface morphs into a full-bleed `72pt` horizontal (`62pt` vertical) rod where full-height 1:1 undistorted pages *are* the bar—riffling like stacked translucent book leaves along both wings (luminous frosted-white read side vs. smoked-obsidian unread side) and fanning open around the bulging **optical Liquid Glass magnifying dome** (`frost: 0.2`, `refractionHeight: 11.5`, `refractionAmount: 24`, `dispersion: -0.05`) sitting directly over the magnified spread.
  - **Hold Still (`700ms`, `±4pt` deadzone → Physical Page-Spreading Fine-Scrub)**: Exact stacked leaves physically unfold outward (`440ms`, zero crossfade) into `86pt` (`76pt` vertical) consecutive 1:1 adjacent spreads with zero-lag 1:1 pointer tracking, true optical lens alignment, tactile bezel grip ticks, and the **D2 Compass Pill** (`85 / 210` + integrated mini whole-book progress track and playhead pip).
- **`LiquidGlassVideoScrubber`** (+ `LiquidGlassVideoClipMarker`): Approved video timeline scrubber (`10pt` slim resting track with `20pt` side inset, `34×20pt` refractive pill handle, borderless `elapsed / total` timestamp above, optional flush point/range clip markers & quiet inline `A–B` loop indicator). Dragging swells the track (`10pt → 15pt`) with a `42×26pt` crystal lens thumb and raises an edge-to-edge **Netflix-style trickplay conveyor carousel** of fixed-interval `16:9` sampled frames gliding past a stationary concentric `20pt` Liquid Glass focus frame (`20 − 5 = 15pt` inner radius, single centered live timecode below, zero corner badges), plus vertical-drag precision scrub tiers (`1× → 0.5× Half → 0.25× Fine`).

### Single-Surface Morphing Menus, Modal Sheets & Dialogs
- **`LiquidGlassMorphMenuController`**: True single-surface button-to-popover morph controller (supports downward, automatic upward morphing from bottom-dock anchors, `alignRight` override, symmetric `alignCenter` for centered pills like the Interactive Reader Title Pill, and `matchAnchorWidth`).
  - Uses `_MorphSizeBox` to animate actual layout width/height/position and superellipse corner radius directly from `anchorKey`'s `Rect` with zero `Transform.scale` corner distortion.
  - Exposes `morphedNotifier` (`ValueNotifier<bool>`): bind originating `LiquidGlassCircleButton` / `LiquidGlassPlatter` / bottom dock pill `visibility` to `morphed ? 0.0 : baseVisibility`, and yield any adjacent toolbar chrome that the expanded menu spans so glass never stacks on glass.
- **`LiquidGlassMenuItem`**: Concentric `42pt` (`r=18`) interactive row with press-scale physics, Option D translucent sapphire `selected` state, optional trailing descriptor (e.g. `Embedded`, `ASS`, `SRT`, `VTT`), and restrained `destructive` styling.
- **`showLiquidGlassModalSheet<T>`**: Unified floating concentric `38pt` smoked-crystal modal sheet (`frost: 11.0`, `tint: 0x6E0B0D14`, `barrierColor: 0x78000000`, bottom-docked with swipe-down grabber on iPhone `<760pt`, centered `392pt` form sheet on iPad `>=760pt`, optical `visibility` transition, zero `Opacity` wrapping `LiquidGlass`). Powers `showCreateBoxSheet`, `showUnlockBoxSheet`, and the compact `Boxes` switcher sheet; nested input capsules use high-legibility smoked dark-crystal (`0x3A080A10`, `0xB8FFFFFF` placeholders, `38 − 14 = 24pt` concentricity).
- **`showLiquidGlassAlert(...)`**: Shared concentric (`38 − 16 = 22pt`) smoked-crystal confirmation dialog with optical `visibility` scale materialization and capsule actions.
- **`showLiquidGlassPrompt(...)`**: Shared concentric (`38 − 16 = 22pt`) single-field smoked-crystal text prompt (`New Folder`, `New Collection`, `Rename Box`).

### Content-Layer, Subtitles & Scroll Utilities
- **`SubtitleOverlayStage`** (`lib/widgets/subtitle_overlay.dart`) + **`SubtitleParser`** (`lib/reader/subtitle_parser.dart`): Multi-layer fansub `.ass`/`.ssa` (`PlayResX/Y`, `[V4+ Styles]`, `\an1–9`, `\pos`, `\frz`, inline override tags, VSFilter/`libass` `0.76×` GDI-to-em standard font sizing), rich `.srt`/`.vtt`, and synchronized `.lrc` lyrics/audio transcript parser; paired in production (`VideoPlayerScreen`) with cross-platform `media_kit` (`libmpv` + `libass: true`) over RAM-only `EncryptedMediaLoopbackServer`.
- **`StudioGraphiteBackdrop`**: Seamless obsidian canvas gradient (never reveals locked covers).
- **`LiquidGlassScrollEdgeFade`**: Progressive top feathering gradient strictly invisible (`SizedBox.shrink()`) at scroll offset `0`.
- **`InsetGroupedCard` + `InsetGroupedHairline`**: Content-layer opaque `26pt` `.insetGrouped` container for Settings and compact iPhone lists (never glass).

---

## 4. Iconography (`TamalockIcon`)

All toolbar chrome uses SF-Symbol-proportioned `CustomPainter` vectors in `lib/widgets/tamalock_icons.dart` (never generic `+` buttons or text labels on toolbar icons):

`sidebarLeft`, `gear`, `newKey`, `photoLibrary`, `filterSort`, `search`, `ellipsis`, `chevronLeft`, `close`, `checkmark`, `lockOpen`, `lockClosed`, `solidLock`, `faceId`, `keyFileDoc`, `cloud`, `device`, `folder`, `doublePage`, `singlePage`, `webtoonScroll`, `sliders`, `share`, `info`, `trash`, `captions`, `waveform`, `translate`, `liveText`, `bookmark`, `lasso`.

---

## 5. Anti-AI-Slop Microcopy Rules

1. **Standard Apple Labels**: Use `Photo Library`, `Files`, `New Folder`, `Settings`, `Box Settings`, `Tamalock`, `Lock All`.
2. **Never Restate Labels**: Delete any helper subtitle that merely rephrases its heading. Keep subtitles only when stating a real consequence (*"Moves Photos to Recently Deleted."*).
3. **Zero Filler**: Empty states and confirmations stay 2–7 concrete words (*"Empty Box"*, *"This cannot be undone."*).
