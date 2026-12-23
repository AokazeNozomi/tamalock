# Phase 2 Plan — Unified Adaptive UI, Layered MVVM Architecture, Dart PQ Core Wiring & macOS Parity

**Goal**: Re-architect Tamalock's Flutter app layer into strict **3-Layer MVVM + Repository** architecture (`data/` · `domain/` · `ui/`), wire it onto the cross-platform Dart PQ v2 engine (`TamalockBundleStore`) via a thin OS bridge, ship full **Light + Dark** & **Tabletop/Book-Pose** adaptive layouts (**Phase 2A**), and deliver **macOS desktop app parity** (**Phase 2B**).

---

## 1. Locked-In Architectural Standards

### A. Layered Flutter Architecture (`flutter-apply-architecture-best-practices`)
- **Strict Separation of Concerns (UI / Domain / Data)** — never mix UI rendering with business logic or storage/platform calls:
  - **Data Layer (`lib/data/`)**:
    - `services/`: Stateless wrappers over external/OS APIs (`ApplePlatformBridge`, `TamalockBundleStore`, `PreferencesService`).
    - `repositories/`: Single source of truth consuming Services, transforming raw records into immutable Domain Models, owning caching (RAM LRU thumbnail cache), offline CRDT sync (`syncMetadataLogs`), and zeroization on lock (`VaultRepository` + `LocalVaultRepository` + `MockVaultRepository`, `PreferencesRepository`).
  - **Domain Layer (`lib/domain/`)**:
    - `models/`: Pure `@immutable` Dart 3 value classes (`BoxSummary`, `VaultItem`, `VaultFolderNode`, `VaultCollection`, `AppPreferences`, `ImportBatchProgress`, `VaultCapabilities`, `UnlockPolicy`, `StorageMode`, `BiometryKind`) — hand-written `const` classes (zero `part`/`freezed` generated files).
    - `use_cases/`: Extracted **only** where complex or cross-repository orchestration exists (skipped for simple CRUD):
      - `LockVaultUseCase`: aborts active imports + zeroizes in-flight buffers, wipes RAM thumbnail/search caches, locks `TamalockBundleStore`, clears `SharedSessionKeyStore`, and notifies `FileProviderDomainSync`.
      - `BatchImportUseCase`: coordinates chunked background encryption, `Cancel` (keep already-encrypted items, stop remaining) vs `Tamalock` (abort & zeroize), progress stream, and optional delete-originals.
      - `MoveAndOrganizeItemsUseCase`: validates folder-cycle safety and performs atomic batch move / CRDT collection updates.
  - **UI Layer (`lib/ui/`) — Strict MVVM**:
    - `ui/core/`: App theme (`AppTheme.light()` / `.dark()`, brightness-aware `StudioGraphiteBackdrop`), design-system re-exports, `AppDependencies` composition root, `FoldContinuityObserver`.
    - `ui/features/<feature>/view_models/`: `ChangeNotifier` ViewModels receiving Repositories / Use Cases via constructor injection, exposing **immutable state snapshots** and command methods.
    - `ui/features/<feature>/views/`: Lean, dumb widgets listening via `ListenableBuilder` (zero direct calls to Services, Channels, or `TamalockBundleStore`; UI-only logic limited to animations, layout constraints, and routing).
- **Hybrid Directory Structure** (Data/Domain grouped by type; UI grouped by feature):
  ```text
  lib/
  ├── core/                    # Phase 1 PQ crypto, ChunkedCipherV2, CRDT logs, TamalockBundleStore
  ├── data/
  │   ├── repositories/        # VaultRepository, LocalVaultRepository, MockVaultRepository, PreferencesRepository
  │   └── services/            # ApplePlatformBridge, PreferencesService, NativeComicSessionService
  ├── domain/
  │   ├── models/              # Immutable domain models & state snapshots
  │   └── use_cases/           # LockVaultUseCase, BatchImportUseCase, MoveAndOrganizeItemsUseCase
  └── ui/
      ├── core/                # AppDependencies, AppTheme (Light+Dark), StudioGraphiteBackdrop, FoldContinuityObserver
      └── features/
          ├── workspace/       # view_models/ + views/ (adaptive shell, sidebar, compact dock, first-run welcome)
          ├── box_browser/     # view_models/ + views/ (top bar, masonry grid, cards, selection dock, import pill)
          ├── box_auth/        # view_models/ + views/ (create box sheet, unlock box sheet + fold modal splits)
          ├── box_settings/    # view_models/ + views/ (box settings + 38pt change password sheet)
          └── settings/        # view_models/ + views/ (Option A: General / Security / About + 2-pane fold split)
  ```
- **Clean Cutover (`auditing-code-maintainability`)**: Each milestone deletes the legacy monolithic file it replaces (`VaultController`, old `screens/` & `widgets/` duplicates, and retired Phase 2 explorer mocks) rather than leaving parallel old/new architectures alive.

### B. Responsive & Adaptive Layout Standards (`flutter-build-responsive-layout`)
- Measure space exclusively via `LayoutBuilder` (`constraints.maxWidth`) and `MediaQuery.sizeOf(context)` through `AdaptiveLayoutSpec` & `FoldPostureGeometry` — **never** `OrientationBuilder` or hardware-type guesses (`isIPad` / `shortestSide`).
- Never lock screen orientation; constrain forms/settings on wide windows with `Center` + `ConstrainedBox(maxWidth: ...)`; lazily build all lists/grids (`MinimalistMasonryGrid`, `ListView.builder`).
- Support mouse, trackpad, hover, focus rings, and keyboard shortcuts across every interactive control (`GlassInteractive`).

### C. Locked-In Product Decisions (from Phase 2 Grill)
- **Vault Engine**: Dart `TamalockBundleStore` + thin native Apple platform bridge (`com.aokazenozomi.tamalock/platform`) with live `SharedSessionKeyStore` + `FileProviderDomainSync` sync on unlock/lock and automatic `syncMetadataLogs` on app resume.
- **Pacing**: **Phase 2A** (iOS / iPadOS / iPhone Duo) → **Phase 2B** (macOS desktop parity).
- **Theme Mode**: `System` / `Dark` / `Light` in Settings (`GlassThemeExtension.light()` & `.dark()`).
- **Opaque Privacy Overlay**: 100% opaque theme-matched App Switcher cover (opaque alabaster in Light Mode, opaque obsidian in Dark Mode) reading `themeMode` synchronously from App Group `UserDefaults`.
- **Preferences Persistence**: App Group `UserDefaults` (`group.com.aokazenozomi.tamalock`) via the thin Apple bridge (`themeMode`, `autoLockOnBackground`, `lockOnFold`, `deleteOriginalsByDefault`, `mangaPagesGridColumns`), with `shared_preferences` fallback on non-Apple platforms.
- **Background Import**: Non-blocking `FloatingProgressPill`; **Cancel** preserves already-encrypted items and stops remaining; **Tamalock** immediately aborts & zeroizes in-flight buffers.
- **Settings Categories (Option A)**: `General` (`Appearance`, `Delete Originals`, `iCloud`), `Security` (`Lock on Background`, `Lock on Fold`, PQ v2 `Encryption`, `Biometrics`), `About` (`Acknowledgements` / Aidoku, Version) — ready for Phase 4 `Translation & Subtitles`.
- **Mock Retirement**: Retire Phase 2 explorer mocks as each production feature ships & passes verification; keep `MockVaultRepository` for unit/widget tests and previews.
- **Code Hygiene**: Zero `part` files, zero sprawling `_build*` private helpers, zero `Opacity` wrapping `LiquidGlass`, zero glass-on-glass, Apple HIG top-left Back/Close everywhere.

---

## Phase 2A — iOS / iPadOS / iPhone Duo Architecture & Adaptive Workspace

Each feature follows the 8-step MVVM workflow: **Domain Models → Services → Repositories → Conditional Use Cases → ViewModel (`ChangeNotifier`) → Dumb Views (`ListenableBuilder`) → DI Composition Root → Unit & Widget Tests**.

### Milestone 2A.1 — Domain Models, Data Services, Repositories & Use Cases
1. **Domain Models (`lib/domain/models/`)**:
   - Move/consolidate pure immutable models (`BoxSummary`, `VaultItem`, `VaultFolderNode`, `VaultCollection`, `AppPreferences`, `ImportBatchProgress`, `VaultCapabilities`, `UnlockPolicy`, `StorageMode`, `BiometryKind`).
2. **Thin Native Apple Service (`ios/Runner/ApplePlatformBridge.swift` + `lib/data/services/apple_platform_bridge.dart`)**:
   - Channel `com.aokazenozomi.tamalock/platform`:
     - `getEnvironment`: `biometryKind`, `localBoxesPath` (App Group), `icloudBoxesPath`, `deviceId`.
     - `biometricSeedCreate` / `biometricSeedFetch` / `biometricSeedDelete` (bridges `BiometricPqSeedStore` → `KeychainBiometricKeyStore`).
     - `syncSessionUnlock(boxId, boxName, masterKeyBytes)` / `syncSessionLock(boxId, boxName)` / `syncSessionLockAll(boxes)` (`SharedSessionKeyStore` + `FileProviderDomainSync`).
     - `getPrefs` / `setPref` (`UserDefaults(suiteName: "group.com.aokazenozomi.tamalock")`).
     - Thin UIKit pickers & share sheet (`pickPhotos`, `pickFiles`, `pickBundle`, `exportBundle`, `shareTempFiles`).
3. **Repositories (`lib/data/repositories/`)**:
   - `VaultRepository` interface + `LocalVaultRepository` (backed by `TamalockBundleStore` + `ApplePlatformBridge`, owns RAM LRU thumbnail cache, box lifecycle, instant `changePassword`, `setBiometricEnabled`, CRDT-persisted collections, `moveItems`, `boxSizeBytes`, and `syncUnlockedBoxes()` on resume) + `MockVaultRepository` (for tests & UI previews).
   - `PreferencesRepository` (`LocalPreferencesRepository` over `PreferencesService` + `InMemoryPreferencesRepository` for tests).
4. **Domain Use Cases (`lib/domain/use_cases/`)**:
   - `LockVaultUseCase`, `BatchImportUseCase`, `MoveAndOrganizeItemsUseCase`.
5. **Unit Tests**: Repository + Use Case unit tests verifying CRDT collection persistence, folder-cycle rejection, `Cancel`-keeps-encrypted vs `Lock`-aborts-and-zeroizes, and preferences persistence.

### Milestone 2A.2 — Composition Root, Light + Dark Theme, Opaque Privacy Overlay & `Lock on Fold`
- **`AppDependencies` (`lib/ui/core/app_dependencies.dart`)**: Pure constructor-injected DI container wiring Services → Repositories → Use Cases → root ViewModels (swappable with mock/in-memory implementations in tests).
- **Theme & Backdrop (`lib/main.dart`, `lib/ui/core/app_theme.dart`)**:
  - `ListenableBuilder` over `PreferencesRepository` driving `MaterialApp(themeMode: ..., theme: AppTheme.light(), darkTheme: AppTheme.dark())` with `GlassThemeExtension.light()` and `.dark()`.
  - Brightness-aware `StudioGraphiteBackdrop` (obsidian gradient in Dark; cool alabaster studio gradient in Light).
- **100% Opaque Theme-Matched Privacy Overlay (`ios/Runner/PrivacyOverlay.swift`)**:
  - Replace translucent `UIVisualEffectView` with 100% opaque `CAGradientLayer` reading `themeMode` synchronously from App Group `UserDefaults` (opaque obsidian in Dark, opaque alabaster in Light, zero bleed-through).
- **`FoldContinuityObserver` (`lib/ui/core/fold_continuity_observer.dart`)**:
  - Detects unfolded → folded-cover transitions and invokes `LockVaultUseCase.lockAll()` when `preferences.lockOnFold` is enabled; also triggers `vaultRepository.syncUnlockedBoxes()` on `AppLifecycleState.resumed`.

### Milestone 2A.3 — `workspace` & `box_auth` Features (MVVM + Adaptive Fold Shell)
- **`lib/ui/features/workspace/`**:
  - `WorkspaceViewModel` (`ChangeNotifier`): active box selection, sidebar collapse state, box list stream, lock/unlock orchestration.
  - `WorkspaceView`, `VaultSidebar`, `CompactBoxesSheet`, `FirstRunWelcomeView` (`GlassEmptyState` + `GlassPrimaryCta`):
    - Driven strictly by `AdaptiveLayoutSpec` (`<840pt` floating bottom dock, `>=840pt` collapsible sidebar) & `FoldPostureGeometry` (Book-Pose hinge split).
- **`lib/ui/features/box_auth/`**:
  - `CreateBoxViewModel` + `CreateBoxSheet`, `UnlockBoxViewModel` + `UnlockBoxSheet` (`LockedGateView` + `UnlockCredentialCard`):
    - Migrated onto `RecessedInputCapsule`, `GlassPrimaryCta`, `GlassEmptyState`, and `showLiquidGlassModalSheet`.
    - Tabletop & Book-Pose modal layout (emblem above/left of hinge, `38pt` input sheet cleanly below/right of hinge).
- Delete legacy `lib/screens/vault_home_screen.dart`, `lib/widgets/create_box_sheet.dart`, `lib/widgets/unlock_box_sheet.dart` once migrated.

### Milestone 2A.4 — `box_browser` Feature (MVVM + Multi-Select + Morphed Move/Collections + Import Pill)
- **`lib/ui/features/box_browser/`**:
  - `BoxBrowserViewModel` (`ChangeNotifier`): folder navigation breadcrumbs, search query, sort/filter state, active collection filter, multi-select set, batch move/collection/delete/export commands, and `BatchImportUseCase` progress subscription.
  - Lean Views (`BoxBrowserView`, `BrowserTopBar`, `BrowserMasonryGrid`, `BrowserItemCards`, `BrowserSelectionDock`):
    - Fluid collections (`LiquidGlassSegmentedBar` with automatic `⌄` overflow `>= 540pt`, collapsing to `All ⌄` morphing pill `< 540pt`), `AnimatedLiquidGlassSearchBar`, `MinimalistMasonryGrid` + `FannedFolderCard` + `GlassSelectionHalo` (continuous Tabletop Model A scroll with hinge-safe floating chrome).
    - `GlassSelectionDock` with single-surface upward-morphed `MorphedNestedTreePicker` (`Move N Items`) and `CheckmarkMultiSelectMenu` (`Collections`, leading sapphire checkmarks only).
    - `FloatingProgressPill` wired to `BatchImportUseCase` progress/cancel.
- Delete legacy `lib/screens/box_browser_screen.dart` and `lib/state/vault_controller.dart` once migrated.

### Milestone 2A.5 — `settings` (Option A) & `box_settings` Features
- **`lib/ui/features/settings/`**:
  - `SettingsViewModel` (`PreferencesRepository` + `VaultRepository.capabilities`) + `SettingsView` + `SettingsSections`:
    - **Option A Categories**: `General` (`Appearance`, `Delete Originals`, `iCloud`), `Security` (`Lock on Background`, `Lock on Fold`, PQ v2 `Encryption`, `Biometrics`), `About` (`Acknowledgements`, Version).
    - Responsive single-column on compact windows; 2-pane **Tabletop** (HIG top-left Back `[<]` + categories above hinge, cards below) & **Book Pose** (categories left, cards right); `ConstrainedBox(maxWidth: 640)` on wide flat displays.
- **`lib/ui/features/box_settings/`**:
  - `BoxSettingsViewModel` (`renameBox`, `setStorageMode`, `changePassword`, `setBiometricEnabled`, `exportBox`, `deleteBox`, `boxSizeBytes`) + `BoxSettingsView` + `ChangePasswordSheet` (`38pt` concentric modal with `Current`/`New`/`Confirm` `RecessedInputCapsule`s).
  - Full Tabletop/Book-Pose split + Light/Dark parity.
- Delete legacy `lib/screens/settings_screen.dart` once migrated.

### Milestone 2A.6 — Mock Retirement, WWDC25 7-Principle Audit & Verification Gate
- Retire Phase 2 explorer mocks (`adaptive_duo_explorer.dart`, `box_settings_explorer.dart`, `browser_batch_explorer.dart`, `system_states_explorer.dart`), keeping `MockVaultRepository` for tests/previews.
- Unit tests for all 5 feature ViewModels + Repositories + Use Cases.
- Widget tests verifying all 5 canonical window sizes (`402×874`, `466×678`, `626×890`, `890×626`, `1366×1024`), horizontal Tabletop & vertical Book-Pose hinges, and Light + Dark modes.
- Live iPhone & iPad Simulator visual verification (WWDC25 7-Principle Pre-Review Audit in Light & Dark) + `flutter analyze && flutter test && swift test && flutter build ios --simulator --no-codesign`.

---

## Phase 2B — macOS Desktop App Parity

### Milestone 2B.1 — macOS Runner & Shared Apple Platform Bridge
- Bootstrap `macos/` (`flutter create --platforms=macos .`) with `FLTEnableFlutterGPU = true`, App Group (`group.com.aokazenozomi.tamalock`), sandbox entitlements (user-selected files read/write + optional iCloud with graceful unsigned local fallback).
- Link `TamalockCore` Swift package and implement the thin macOS `ApplePlatformBridge` (`LAContext` Touch ID + macOS Keychain PQ seed store, App Group `UserDefaults`, `NSOpenPanel`/`NSSavePanel`, `NSSharingServicePicker`, and opaque Light/Dark `NSWindow` privacy overlay).

### Milestone 2B.2 — Native macOS Desktop Affordances
- `PlatformMenuBar` + `Shortcuts` (`⌘N`, `⌘O`, `⌘L`, `⇧⌘L`, `⌘F`, `⌘,`, `⌘\`, `Space`, `←/→`, `Esc`).
- Finder drag-and-drop recursive import (`desktop_drop`) wired into `BatchImportUseCase` + `FloatingProgressPill`.
- Native right-click context menus (`super_context_menu`) on sidebar boxes, folders, and media tiles.

### Milestone 2B.3 — macOS Verification Gate
- Live `flutter build macos` + visual inspection in Light & Dark modes, dynamic window resizing across `<840pt ↔ >=840pt` preserving exact navigation/scroll/modal state, Finder drag-and-drop encryption test, and full `flutter analyze && flutter test && swift test`.

---

## Exit Criteria

- [ ] Strict 3-layer MVVM (`data/` · `domain/` · `ui/features/<name>/{view_models,views}`) with zero business/storage logic in Views, zero `part` files, and zero legacy parallel controllers left behind.
- [ ] All adaptive layouts driven by `LayoutBuilder` / `MediaQuery.sizeOf` / `AdaptiveLayoutSpec` / `FoldPostureGeometry` (zero `OrientationBuilder` or hardware checks).
- [ ] Dart `TamalockBundleStore` runs end-to-end with Keychain PQ biometrics, persistent CRDT collections, instant `Change Password`, live FileProvider session sync, and zero plaintext on disk.
- [ ] Full `System` / `Dark` / `Light` parity across Workspace, Browser, Settings (Option A), Box Settings, Modals, and 100% opaque Privacy Overlay.
- [ ] Unit tests for every Repository, Use Case, and ViewModel + 5-size/fold widget tests + live iPhone/iPad (2A) and macOS (2B) verification passing with 0 issues.
