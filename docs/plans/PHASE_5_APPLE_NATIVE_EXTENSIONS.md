# Phase 5 Plan — iOS & macOS Native Liquid Glass Extensions (Share Extension & FileProvider / Finder Integration)

**Goal**: Upgrade the existing iOS extensions (`TamalockShareExtension`, `TamalockFileProvider`, `TamalockFileProviderUI`) and add matching macOS Finder & Share extensions powered by `TamalockCore` PQ v2 (`<25 MB` RAM) and a shared multi-platform SwiftUI Liquid Glass library (`TamalockGlassUI`), with **strict zero-plaintext filenames on disk** and **instant cross-process lock/unlock sync**.

**Reference Mocks (to retire at completion)**:
- [share_extension_explorer.dart](../../lib/mockup/share_extension_explorer.dart)
- [mock_files_picker_screen.dart](../../lib/mockup/mock_files_picker_screen.dart)

---

## 1. Package Placement (MANDATORY — Shared SwiftUI Liquid Glass Package + Core Package)

Never duplicate SwiftUI smoked-crystal Liquid Glass chrome across `ios/TamalockShareExtension`, `ios/TamalockFileProviderUI`, `macos/TamalockShareExtension`, and `macos/TamalockFileProviderUI`.

Extend [ios/Packages/TamalockCore/Package.swift](../../ios/Packages/TamalockCore/Package.swift) (`.iOS(.v17)`, `.macOS(.v14)`) with a second reusable library product:

### `TamalockGlassUI` (`ios/Packages/TamalockCore/Sources/TamalockGlassUI/`)
Zero-vault-logic, domain-neutral native SwiftUI Liquid Glass components mirroring `packages/liquid_glass_kit` tokens (`docs/DESIGN_SYSTEM.md`) with full **Light + Dark** parity:
1. **`GlassDesignTokens.swift`**: Exact Dark & Light color/radius/shadow tokens (`38pt` sheet outer, `24pt` recessed input, `26pt` CTA, Option D sapphire `#380A84FF` / `#5EB0FF`, destructive `#FF453A`).
2. **`SmokedCrystalSheetContainer.swift`**:
   - **iOS 26 / macOS 26+**: Native `.glassEffect(.regular.tint(...), in: RoundedRectangle(cornerRadius: 38, style: .continuous))` + `.glassEffectID` morph transitions.
   - **iOS 17–25 / macOS 14–15**: Authentic smoked-crystal `.ultraThinMaterial` + `0x6E0B0D14` (dark) / `0xCCFFFFFF` (light) tint + `0.75px` directional Fresnel specular rim + neutral lift shadow.
   - Zero `✕` buttons; supports swipe-down & scrim tap-to-dismiss cleanly.
3. **`RecessedPasswordCapsule.swift`**: `52pt` recessed translucent password well (`0x3A080A10` dark / `0x14000000` light) with integrated `36pt` Option D Face ID / Touch ID circle button.
4. **`SapphirePrimaryCapsuleButton.swift`**: `50pt` translucent sapphire primary CTA (`0x880A84FF`) with inline determinate progress fill (`Encrypting 2 of 3…`) and haptic feedback.
5. **`NestedFolderTreePicker.swift`**: Reusable collapsible/expandable arbitrary-depth folder tree (`GlassFolderTreeNode`) with disclosure chevrons, item counts, inline `New Folder` prompt, and bottom `LinearGradient` scroll-edge feather.
6. **`AdaptiveExtensionSheetFrame.swift`**: Single adaptive container matching `TamalockAdaptiveSpec`:
   - Compact (`< 600pt`): Bottom-docked `38pt` sheet with top drag handle.
   - Wide (`>= 600pt` iPad / macOS): Centered `38pt` sheet (`maxWidth: 400`, zero grabber).
   - Book Pose / Tabletop fold split: Preview/emblem pane cleanly separated from the `38pt` input pane (zero bent inputs).

### `TamalockCore` Cross-Process Additions (`ios/Packages/TamalockCore/Sources/TamalockCore/`)
1. **Shared Keychain Access Group Fix (`SharedSessionKeyStore.swift` & `BiometricKeyStore.swift`)**:
   - Explicitly resolve the app's `$(AppIdentifierPrefix)com.aokazenozomi.tamalock.shared` Keychain Access Group (matching `Runner.entitlements`, `TamalockShareExtension.entitlements`, `TamalockFileProvider.entitlements`, and `TamalockFileProviderUI.entitlements`) instead of defaulting `accessGroup = nil`, with automatic unit-test fallback when running under `swift test`.
2. **`VaultDarwinNotifier.swift`**:
   - Thin CFNotificationCenter wrapper for `com.aokazenozomi.tamalock.vaultStateChanged` (`CFNotificationCenterGetDarwinNotifyCenter()`):
     - Posted by main app on Lock, Lock All, Unlock, Box Create/Delete, and by Share/FileProvider extensions on item write/unlock.
     - Observed by `ApplePlatformBridge.swift` / `ApplePlatformBridgeMac.swift` → notifies Flutter `LocalVaultRepository` to refresh its RAM index immediately without reopening the app.
     - Observed by `FileProviderExtension` → immediately revokes in-memory vault handles and triggers eviction on Lock.
3. **`StreamingShareImporter.swift`**:
   - Bounded-memory (`<25 MB` peak RAM) `NSItemProvider` → `ChunkedCipherV2` (`64 KiB` chunks) importer + `autoreleasepool` downsampled thumbnail generator (`ImageIO` `CGImageSourceCreateThumbnailAtIndex` — never decoding full 48 MP images into RAM!) + atomic temp-file cleanup.

---

## 2. Milestones

### Milestone 5.1 — Cross-Process Sync, Keychain Access Group & `TamalockGlassUI` Package
- Add `TamalockGlassUI` target to `ios/Packages/TamalockCore/Package.swift` and link it to `TamalockShareExtension` and `TamalockFileProviderUI` (iOS + macOS).
- Add `VaultDarwinNotifier.swift`, `StreamingShareImporter.swift`, and fix `SharedSessionKeyStore` access-group resolution in `TamalockCore`.
- Wire `VaultDarwinNotifier` into `ios/Runner/ApplePlatformBridge.swift`, `ios/Runner/FileProviderDomainSync.swift`, `macos/Runner/ApplePlatformBridgeMac.swift`, and `lib/data/repositories/local_vault_repository.dart` (refreshing RAM vault state when an extension writes or locks).
- Add macOS App Group (`group.com.aokazenozomi.tamalock`) and Keychain Access Group entitlements to `macos/Runner/{DebugProfile,Release}.entitlements`.
- Verify `swift test` passes in `ios/Packages/TamalockCore` (covering `VaultDarwinNotifier`, `StreamingShareImporter` 64 KiB chunking + thumbnail bounds, and `TamalockGlassUI` compilation on macOS & iOS).

### Milestone 5.2 — Native Liquid Glass Share Extensions (iOS + macOS)
- **Upgrade [ios/TamalockShareExtension/ShareViewController.swift](../../ios/TamalockShareExtension/ShareViewController.swift)** (replacing the legacy orange-lock `List` UI) using `TamalockGlassUI`:
  - **Two-step locked box flow**:
    - Selecting an **already-unlocked** box immediately shows the `Folder` selector row (`Root` or nested `Trips ▾ → Kyoto 2026 ▾ → …` via `NestedFolderTreePicker` + `New Folder`) and sapphire **`Save N Items`** button.
    - Selecting a **locked** box collapses the folder picker and reveals inline `RecessedPasswordCapsule` (with Option D Face ID) + **`Unlock`** button; unlocking via `TamalockCore` stores the session key in `SharedSessionKeyStore`, posts `VaultDarwinNotifier`, and transitions smoothly into the `Folder` picker + **`Save N Items`**.
  - Runs `StreamingShareImporter` with live inline progress (`Encrypting 2 of 3…`), triggers success haptic, signals `NSFileProviderManager` + `VaultDarwinNotifier`, and auto-dismisses.
- **Add `macos/TamalockShareExtension`** target in `macos/Runner.xcodeproj` sharing the exact same `TamalockGlassUI` + `ShareToBoxView` SwiftUI root view (hosted via `NSHostingController`) so macOS Finder's Share menu encrypts directly into any Tamalock.

### Milestone 5.3 — iOS Files & macOS Finder FileProvider + Unified Unlock UI
- **Harden [ios/TamalockFileProvider/FileProviderExtension.swift](../../ios/TamalockFileProvider/FileProviderExtension.swift)**:
  - Verify `enumerateItems` and `item(for:)` throw `NSFileProviderError(.notAuthenticated)` immediately whenever `SharedSessionKeyStore` has no session key (**zero leaked filenames or folder names**).
  - Verify `fetchContents` writes decrypted handoff files only inside the ephemeral per-call temp dir handed to `FileProvider` and immediately evicts/reimports on `Lock` / `Lock All` / `Lock on Fold`.
  - Observe `VaultDarwinNotifier` to drop cached `VaultManager` RAM state immediately when the main app locks.
- **Upgrade [ios/TamalockFileProviderUI/FileProviderUnlockViewController.swift](../../ios/TamalockFileProviderUI/FileProviderUnlockViewController.swift)** (replacing the legacy yellow/gold lock & key-file UI) with `TamalockGlassUI`:
  - Monochrome `54pt` padlock + box name + `Unlock in Files` + `RecessedPasswordCapsule` (Option D Face ID) + `SapphirePrimaryCapsuleButton` (`Unlock`), hosted inside `AdaptiveExtensionSheetFrame` (bottom-docked on iPhone, centered on iPad).
- **Add macOS Finder Integration (`macos/TamalockFileProvider` + `macos/TamalockFileProviderUI`)**:
  - Wire `NSFileProviderReplicatedExtension` + `FPUIActionExtensionViewController` in `macos/Runner.xcodeproj` and add `FileProviderDomainSync` parity to `macos/Runner/ApplePlatformBridgeMac.swift` (`Unlock in Finder`).
- **Retire Phase 5 Mocks**:
  - Delete [share_extension_explorer.dart](../../lib/mockup/share_extension_explorer.dart) and [mock_files_picker_screen.dart](../../lib/mockup/mock_files_picker_screen.dart).

---

## 3. Verification & Exit Criteria

- [ ] `swift test` passes in `ios/Packages/TamalockCore` (PQ crypto vectors + `StreamingShareImporter` + `TamalockGlassUI`).
- [ ] `flutter analyze && flutter test` passes across root + all 3 Dart workspace packages (`PKG_APP_IMPORTS: 0`, `PART_FILES: 0`, `BUILD_HELPERS_UI: 0`).
- [ ] Clean Xcode builds succeed for **all** iOS targets (`Runner`, `TamalockShareExtension`, `TamalockFileProvider`, `TamalockFileProviderUI`) and **all** macOS targets (`Runner`, `TamalockShareExtension`, `TamalockFileProvider`, `TamalockFileProviderUI`).
- [ ] Cross-language round-trip test: items written by Swift `StreamingShareImporter` / `FileProviderExtension` decrypt cleanly in Flutter Dart core and vice versa; zero plaintext filenames on disk when locked.
- [ ] Live Simulator / macOS screenshots of the upgraded `TamalockGlassUI` Share Extension (locked two-step + unlocked nested folder tree) and Files/Finder Unlock sheet (Light + Dark, iPhone + iPad) presented via `html_render` for explicit approval before commit.
