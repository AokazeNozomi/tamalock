# Tamalock Architecture & Security Design

## 1. High-Level Structure

```
tamalock/
├── lib/                          # Flutter UI (iPhone & adaptive iPadOS)
│   ├── models/                   # Box, VaultItem, UnlockPolicy, StorageMode
│   ├── services/                 # MethodChannel bridge to TamalockPlugin
│   ├── state/                    # VaultController (ChangeNotifier)
│   ├── theme/                    # Dark-first adaptive Apple-inspired theme
│   └── screens/                  # VaultHome, BoxBrowser, PhotoViewer, VideoPlayer, Settings
└── ios/
    ├── Packages/TamalockCore/     # Shared Swift Package (CryptoKit + Vault Engine)
    │   ├── Sources/TamalockCore/  # Shared across Runner, FileProvider (M3), FPUI (M3), ShareExt (M3)
    │   └── Tests/TamalockCoreTests/
    └── Runner/                   # Flutter host app + native iOS bridge
        ├── TamalockPlugin.swift   # MethodChannel handler, PHPicker, DocumentPicker, Share Sheet
        ├── EncryptedVideoPlayer.swift # AVAssetResourceLoaderDelegate + AVPlayerViewController
        └── PrivacyOverlay.swift  # App Switcher blur protection
```

## 2. Cryptographic Specification (`LBOX` v1)

### 2.1 Box Master Key (BMK) & Key Slots
Every box generates a fresh 256-bit random **Box Master Key (`BMK`)** via `SymmetricKey(size: .bits256)`.
`BMK` is never stored in plaintext. Instead, `box.json` stores one or more `KeySlot` entries that wrap `BMK` using AES-256-GCM:

| Policy | Key Slots in `box.json` | Unlock Requirement |
|---|---|---|
| `passwordOnly` | `[password]` | Password (optional + Key File) |
| `biometricOnly` | `[biometric]` | Face ID / Touch ID Secure Enclave Keychain item (optional + Key File) |
| `biometricOrPassword` | `[biometric, password]` | Either Biometric OR Password (plus optional independent or required Key File) |
| `biometricAndPassword` | `[composite(biometric + password)]` | **Cryptographically requires BOTH**: `KEK = HKDF-SHA256(ikm: KEK_password \|\| KEK_biometric [\|\| KEK_keyfile], salt: slotSalt, info: "tamalock.composite.v1")` |

- **Password KDF**: PBKDF2-HMAC-SHA256 (`600,000` iterations, 32-byte random salt). Slot metadata stores `kdfAlgorithm` and `iterations` for future migration (e.g., Argon2id).
- **Biometric Secret**: 32 random bytes stored in iOS Keychain (`kSecClassGenericPassword`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, `SecAccessControl` with `.biometryCurrentSet`).
- **Key File**: `SHA256(keyFileBytes)` mixed via HKDF-SHA256 with the slot salt.

### 2.2 Chunked File Container (`LBOX` v1)
Each stored file blob (`blobs/<itemId>.lbox`) and thumbnail (`blobs/thumb_<itemId>.lbox`) uses a fixed-chunk AEAD format enabling O(1) random-access range reads for video streaming and large comics:

- **Header (48 bytes)**:
  - `magic`: `4 bytes` (`"LBOX"`)
  - `version`: `1 byte` (`0x01`)
  - `reserved`: `3 bytes` (`0x00, 0x00, 0x00`)
  - `chunkSize`: `UInt32` big-endian (default `262144` = 256 KiB)
  - `plaintextSize`: `UInt64` big-endian
  - `fileId`: `16 bytes` (UUID bytes)
  - `headerPadding`: `12 bytes` (reserved for future flags/header MAC)
- **Per-File Key**: `fileKey = HKDF-SHA256(ikm: BMK, salt: fileId, info: "tamalock.file.v1")`
- **Per-Chunk Encryption** (`chunkIndex = 0, 1, ...`):
  - `nonce` (12 bytes): `HKDF` / XOR-derived deterministic unique 96-bit nonce from `fileId[0..<4] || UInt64(chunkIndex)`
  - `AAD` (25 bytes): `fileId (16 bytes) || UInt64(chunkIndex) (8 bytes) || isFinal (1 byte)`
  - Ciphertext stored on disk per chunk: `ciphertext (len == chunkPlaintext.count) || gcmTag (16 bytes)`
  - Because overhead is strictly 16 bytes per chunk, byte offset `p` maps directly to chunk `i = p / chunkSize` at file offset `48 + i * (chunkSize + 16)`.

### 2.3 Encrypted Manifest
- `manifest.enc` is encrypted using the same `LBOX` v1 container format with a deterministic manifest `fileId`.
- Stores all folder structures, item display names, MIME types, media dimensions/duration, comic metadata/reading progress, and creation dates.
- Unencrypted `box.json` stores only box ID, display name, unlock policy, key slots, storage mode, and timestamps.

## 3. Storage & Sync Architecture
- **Shared Root**: App Group container `group.com.aokazenozomi.tamalock` (falling back to app Documents directory in unsigned local simulator environments), marked `isExcludedFromBackup = true` so unencrypted device backups do not copy local-only vaults.
- **Optional iCloud Sync**: Per-box `storageMode` (`local` vs. `icloud`). When enabled, encrypted box directory (`box.json`, `manifest.enc`, `blobs/*.lbox`) is stored in / synced with the iCloud Ubiquity container via `NSFileCoordinator` — Apple servers only ever see AES-256-GCM ciphertext.
- **Portable Backup**: Export/Import `.tamalock` encrypted archive bundles containing the already-encrypted box files.

## 4. Video Streaming (Zero Plaintext on Disk)
- Custom URL scheme `tamalock-stream://<boxId>/<itemId>.<ext>` attached to `AVURLAsset`.
- `TamalockResourceLoaderDelegate` satisfies `AVAssetResourceLoadingContentInformationRequest` (UTType, total plaintext length, `isByteRangeAccessSupported = true`) and `AVAssetResourceLoadingDataRequest` by reading exact byte ranges via `ChunkedCipher.readRange(...)` directly from encrypted `.lbox` blobs in memory.
- Presented with native `AVPlayerViewController` (supports PiP, AirPlay, hardware HEVC decoding, iPad full-screen gestures).

## 5. Upcoming Milestones
- **M2 — Manga & Comic Reader**: Clean-room Flutter reader inspired by Aidoku (iPad double-page/auto-spread, wide-spread isolation, RTL/LTR/Webtoon, cover offset, CBZ/ZIP, CBR/RAR, CB7/7z, PDF, folders).
- **M3 — File Provider & Share Extensions**: `NSFileProviderReplicatedExtension` (one domain per box) + `FPUIActionExtensionViewController` inline unlock inside iOS Files / document picker + Share Extension to save directly into a box.
