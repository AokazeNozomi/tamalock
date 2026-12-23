# Apple Beta Bring-Up & End-to-End QA Plan

**Goal**: Verify Tamalock end-to-end in real production mode (`UI_MOCKUP=false`) across **iOS/iPadOS** and **macOS**, wire the remaining macOS extension targets, fix real-data gaps found during audit, and verify zero-plaintext storage before an Apple beta release.

---

## Audit Findings (Real Gaps to Fix)

1. **Locked boxes all render as `"Locked Box"` after locking** (`lib/data/repositories/local_vault_repository.dart:1087` and `ios/Packages/TamalockCore/Sources/TamalockCore/VaultManager.swift:834`):
   - Because `header.name` is encrypted inside `VaultManifestV2.encryptedHeader` (preserving zero plaintext in `.tamalock` bundles / iCloud), locking `"Manga Library"`, `"Private Roll"`, and `"Documents"` makes every locked row in the sidebar, Compact Boxes sheet, Share Extension, and Files/Finder display `"Locked Box"`.
2. **Missing encrypted cover thumbnails for CBZ & PDF imports**:
   - `LocalVaultRepository.importStagedFile` extracts audio artwork/waveforms, and iOS `pickFiles` extracts CBZ covers via Swift, but **macOS `ApplePlatformBridgeMac.swift`** generates zero thumbnails for `comic` (`.cbz`/`.pdf`) and classifies `.pdf` as `file` instead of `comic`. Extracting CBZ covers directly in Dart (`EncryptedCbzReader` inside `LocalVaultRepository.importStagedFile`) plus PDFKit page-0 thumbnails gives consistent encrypted covers across iOS, iPadOS, and macOS.
3. **macOS Share & FileProvider extensions aren't wired into `macos/Runner.xcodeproj`**:
   - `ios/Runner.xcodeproj` already builds and links `TamalockCore` + `TamalockGlassUI` into `Runner`, `TamalockShareExtension`, `TamalockFileProvider`, and `TamalockFileProviderUI`.
   - `macos/Runner.xcodeproj` has `MacShareViewController.swift` and `MacFileProviderUnlockViewController.swift` on disk, but is missing the local SwiftPM reference (`../ios/Packages/TamalockCore`), `Info.plist` / `.entitlements` files, and the embedded macOS extension targets (`TamalockShareExtension`, `TamalockFileProvider`, `TamalockFileProviderUI`).
4. **No live production (`UI_MOCKUP=false`) end-to-end verification run yet**:
   - All recent simulator runs used `UI_MOCKUP=true` (`MockVaultRepository`). We need a real production smoke test covering real PQ vault creation, import, playback/reading, lock/unlock, password change, persistence across relaunch, and an on-disk zero-plaintext scan of the simulator container.

---

## Execution Milestones

### Milestone 1 — Real-Data Fixes (Locked Box Labels & Cover Thumbnails)
- **Device-local encrypted label cache (zero plaintext in `.tamalock` / iCloud)**:
  - Store `boxId -> displayName` in the App Group Keychain (via `SharedSessionKeyStore` / `ApplePlatformBridge`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) whenever a box is created, unlocked, or renamed, and delete it on `deleteBox`.
  - Read cached labels in both Dart (`LocalVaultRepository._summaryFromManifest`) and Swift (`VaultManager.makeSummary`) when a box is locked, falling back to `"Locked Box"` only for an externally synced bundle never yet unlocked on this device.
  - Keep `.tamalock` manifests & iCloud bundles 100% unchanged (zero plaintext filenames or box names on disk).
- **Cross-platform CBZ & PDF cover thumbnails**:
  - In `LocalVaultRepository.importStagedFile`, generate a cover thumbnail from page 0 when importing `.cbz`/`.zip` (via `EncryptedCbzReader` / first image entry) if `file.thumbnailBytes == null`.
  - In `macos/Runner/ApplePlatformBridgeMac.swift`, classify `.pdf` consistently and render a page-0 JPEG thumbnail via `PDFKit` (`PDFDocument`) during file pick & Finder drag-and-drop.
- Add unit tests covering locked-box label caching, label wipe on delete, and CBZ cover thumbnail encryption.

### Milestone 2 — Wire & Build iOS + macOS Extension Targets
- Verify all 3 existing iOS extension targets (`TamalockShareExtension`, `TamalockFileProvider`, `TamalockFileProviderUI`) compile cleanly with `xcodebuild` for iOS Simulator.
- Add `Info.plist` and `.entitlements` (App Group `group.com.aokazenozomi.tamalock` + Keychain Access Group) for macOS extensions:
  - `macos/TamalockShareExtension/` (`MacShareViewController.swift`)
  - `macos/TamalockFileProvider/` (reusing `ios/TamalockFileProvider/*.swift` or thin macOS wrapper)
  - `macos/TamalockFileProviderUI/` (`MacFileProviderUnlockViewController.swift`)
- Link `../ios/Packages/TamalockCore` (`TamalockCore` + `TamalockGlassUI`) in `macos/Runner.xcodeproj` and add/embed the 3 macOS extension targets.
- Verify `flutter build macos --debug` and `xcodebuild` build the main app + all embedded extensions cleanly with zero warnings/errors.

### Milestone 3 — Live Production E2E QA on iPadOS Simulator (`UI_MOCKUP=false`)
- Launch the real production app (`flutter run -d <iPad Pro> --enable-flutter-gpu` — **no** `UI_MOCKUP` flag) on the iPad Pro Simulator via T3 `device_open` / `agent-device`.
- Drive and visually inspect (via `device_screenshot` + `html_render`) the full real user lifecycle:
  1. **First-Run Welcome** → tap **Create Box** → create `"Personal"` with a real PQ password.
  2. **Create Nested Folders & Collections** → verify CRDT metadata persistence.
  3. **Import real media** (seed real JPEG photo, MP3/WAV audio, MP4 video, and multi-page CBZ manga into the simulator / real box) → verify encrypted thumbnails render in the masonry grid.
  4. **Open real viewers**: Photo Viewer (zoom + EXIF + Vision detection), Audio Player (waveform + playback), Video Player (loopback streaming + playback + clip bookmark), Manga Reader (CBZ random-access page decode + spread layout + bookmark).
  5. **Tamalock → Relaunch App → Unlock Box**: verify locked box keeps its `"Personal"` label in the sidebar (zero cover leakage), relaunch restores persistence cleanly, and password unlock decrypts everything identically.
  6. **Change Password & Delete Box**: verify instant key-slot re-wrap and clean deletion.
  7. **Zero-Plaintext Container Audit**: scan the simulator's app & App Group container on disk to assert zero plaintext filenames, folder names, thumbnails, or decrypted temp files exist anywhere on disk.

### Milestone 4 — macOS App Smoke Test & Final Regression Gate
- Launch `build/macos/Build/Products/Debug/Tamalock.app`, verify window chrome, real PQ vault creation/unlock, and zero runtime errors in logs.
- Run full suite:
  - `flutter analyze && flutter test` across root app and all 3 workspace packages (`adaptive_fold_kit`, `liquid_glass_media`, `manga_reader_kit`)
  - `(cd ios/Packages/TamalockCore && swift test)`
  - `flutter build ios --simulator --no-codesign && flutter build macos --debug`
- Present live production screenshots for approval before committing and pushing.
