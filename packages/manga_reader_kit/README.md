# `manga_reader_kit`

Standalone, storage-agnostic Flutter manga & comic reader UI kit built on `liquid_glass_widgets` + `adaptive_fold_kit` (with `liquid_glass_renderer` scoped to the book-leaf scrubber magnifier):
- Pluggable `ComicPageSource` (`MemoryComicPageSource`, encrypted vault streams, CBZ/ZIP/HTTP sources)
- `SpreadLayoutEngine` (RTL, LTR, Vertical Webtoon, cover offset, wide-spread isolation, Book-Pose gutter)
- `LiquidGlassBookLeafScrubber` & `LiquidGlassVerticalBookLeafRail` (Book-Leaf Accordion Deck + 700ms zoom-scrub + D2 Compass Pill)
- `ReaderSettingsPopoverContent` (LG1 Single-Crystal 3-tab Reading/Display/Controls popover)
- `ReaderTitlePill` (`[Title ⌄]` morphing Bookmarks & Chapters menu)
- `TabletopReaderDeck` (`[Chapters | Bookmarks | Pages]` with 6-column pinchable `4 ↔ 6 ↔ 8` page grid)
- `MangaPageContextMenuHost` (pure Flutter pluggable hook for native `super_context_menu` targeting single pages inside double spreads)
- `PageOverlaySlot` (pluggable OCR / Live Text / Furigana / speech-bubble translation slot)
