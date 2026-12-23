# Tamalock

An encrypted iOS & iPadOS (`17.0+`) photo, video, and comic/manga vault built with Flutter and Swift (`CryptoKit`, Secure Enclave, `FileProvider`, `FileProviderUI`).

## Implemented Features

### Milestone 1 — Core Vault, Crypto & Media Viewers
- **Encrypted Boxes**: Independently encrypted containers for photos, videos, comics, and arbitrary files.
- **Per-Box Unlock Policies (`iOS 17.0+`)**:
  - **Password** (`PBKDF2-HMAC-SHA256`, 600,000 iterations)
  - **Face ID / Touch ID + Secure Enclave** (offline Keychain `biometryCurrentSet`)
  - **Key File** (alternate unlock slot or required additional factor)
  - **Require Both (`Face ID + Password`)**: HKDF-SHA256 composite wrapping so neither factor unlocks alone.
- **Chunked Authenticated Container (`LBOX` v1)**:
  - AES-256-GCM with 256 KiB fixed chunks, per-file HKDF keys, deterministic nonces, and AAD binding `(fileId, chunkIndex, isFinal)`.
  - Encrypted manifest & thumbnails (`manifest.enc`, `thumb_*.lbox`).
- **Zero-Plaintext Media Viewers**:
  - Zoomable Photo Gallery decrypted in memory.
  - Native `AVPlayerViewController` streaming decrypted byte ranges via `AVAssetResourceLoaderDelegate` (O(1) seeking, zero plaintext video written to disk).
- **Import, Delete Originals & Share Sheet**:
  - Native `PHPicker` + `UIDocumentPicker` import with a **Delete originals after import** toggle (default ON).
  - iOS Share Sheet export with immediate ephemeral temp-file purge.
- **Local-First + iCloud Sync Option & `.tamalock` Archives**:
  - Local App Group storage by default, opt-in per-box iCloud Drive sync (`NSFileCoordinator`), and portable encrypted `.tamalock` export/import.

### Milestone 2 — Clean-Room Aidoku-Inspired Manga & Comic Reader
- **Archive & Document Support**: Encrypted **CBZ/ZIP**, **CB7/7z** (`SWCompression`, in-memory), **CBR/RAR** (`UnrarKit`), **PDF** (`PDFKit`, high-DPI CoreGraphics rendering), and **image folders**.
- **iPad-First Spread Engine**:
  - Adaptive **Auto / Double Page / Single Page** layout.
  - **RTL (Manga)**, **LTR (Comic)**, and **Vertical (Webtoon)** directions.
  - **Smart wide-spread isolation** (`width / height > 1.15`) + live **Cover Offset** toggle.
  - Automatic cover thumbnail extraction on import and encrypted reading progress in `manifest.enc`.

### Milestone 3 — iOS File Provider, Inline Picker Unlock & Share Extension
- **`TamalockFileProvider` (`NSFileProviderReplicatedExtension`)**: Registers one `NSFileProviderDomain` per box so unlocked boxes appear directly in the iOS Files app and any app's document picker (enumeration, on-demand decryption, thumbnails, create/rename/delete, and context-menu **Tamalock**).
- **`TamalockFileProviderUI` (`FPUIActionExtensionViewController`)**: Intercepts `NSFileProviderError.notAuthenticated` to present a native inline unlock sheet (Password, Face ID, Dual-Factor, Key File) directly inside the iOS file picker.
- **`TamalockShareExtension`**: Encrypt and save photos, videos, comics, or files directly into any box from Photos, Safari, or Files.
- **Cross-Process Session Bridge**: Ephemeral unlocked Box Master Keys shared via Keychain Access Group and wiped + evicted immediately when a box locks.

## Credits
- Manga reader layout and iPad double-page spread concepts are inspired by [Aidoku](https://github.com/Aidoku/Aidoku) (clean-room Flutter implementation; no GPL code copied).

## Development

```bash
# Run Swift crypto & archive tests
swift test --package-path ios/Packages/TamalockCore

# Run Flutter analysis & tests
flutter analyze && flutter test

# Build real app (including all 3 iOS extensions) for simulator
flutter build ios --simulator --no-codesign

# Launch interactive UI mockup mode with sample data
flutter run --dart-define=UI_MOCKUP=true
```
