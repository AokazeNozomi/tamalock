# Tamalock Architecture & Security Design

## 1. Repository & Package Layout

Tamalock uses a single Dart vault core paired with minimal native platform bridges, a local native FFI package (`packages/tamalock_native_ffi/`), and four standalone UI kits (`liquid_glass_suite`, `adaptive_fold_kit`, `liquid_glass_media`, `manga_reader_kit`) consumed as pinned git dependencies from [`AokazeNozomi/liquid_glass_suite`](https://github.com/AokazeNozomi/liquid_glass_suite):

```text
tamalock/
├── lib/
│   ├── core/                     # Hybrid PQ vault engine (Argon2id, ML-KEM-1024/X25519, TML2, CRDT metadata)
│   │   └── documents/            # Offline HTML/document sanitization (`offline_document_sanitizer.dart`)
│   ├── data/                     # Local vault repository, preferences, platform bridges, drop/share & loopback media services
│   ├── domain/                   # Domain models, repository contracts (`repositories/vault_repository.dart`) & use cases
│   ├── reader/                   # Encrypted CBZ/CBR/CB7/PDF readers & ASS/SRT/VTT/LRC subtitle parser
│   ├── theme/                    # Monochrome Liquid Glass Light + Dark ThemeData
│   └── ui/                       # Adaptive Flutter shell, workspace, readers, media players & settings
├── packages/
│   └── tamalock_native_ffi/      # Native C11 Argon2id, in-memory libarchive (CBR/CB7) & libheif bindings
├── ios/
│   ├── Packages/TamalockCore/    # Minimal Swift mirror (crypto + .tamalock I/O + TamalockGlassUI + runner-only TamalockAppleBridge)
│   ├── Runner/                   # iOS/iPadOS host app, ApplePlatformBridge, opaque PrivacyOverlay
│   ├── TamalockFileProvider/     # NSFileProviderReplicatedExtension (Files app)
│   ├── TamalockFileProviderUI/   # Inline biometric/password unlock sheet for Files picker
│   └── TamalockShareExtension/   # Save to Tamalock share sheet
├── macos/                        # macOS host app + Finder FileProvider, FileProviderUI & Share Extension
├── android/                      # Kotlin bridge, StrongBox/TEE biometrics, SAF DocumentsProvider, foldables
├── windows/                      # Win32/C++ bridge, Windows Hello/DPAPI, single-instance IPC, SMTC
├── linux/                        # GTK3/C++ bridge, XDG Portals, fprintd/libsecret, D-Bus auto-lock, MPRIS2
└── test/vectors/                 # Cross-language golden vectors (Dart ↔ Swift ↔ Kotlin parity)
```

---

## 2. Cryptographic Specification (`.tamalock` v2 / `TML2`)

### 2.1 Box Master Key (BMK) & Key Slots
Every box generates a fresh 256-bit random **Box Master Key (`BMK`)**. `BMK` is never stored in plaintext. Instead, `manifest.tml` contains one or more authenticated `VaultKeySlot` entries wrapping `BMK` with AES-256-GCM under canonical slot AAD `tamalock.v2.slot:<boxId>:<slotId>`:

| Slot Kind (`wireValue`) | Cryptographic Construction | Purpose |
| --- | --- | --- |
| `password_argon2id` | RFC 9106 **Argon2id** (`m = 64 MiB`, `t = 3`, `p = 4`, 32-byte salt, 32-byte KEK) implemented in portable C11 (`tamalock_argon2id.c`) with volatile zeroization | Primary cross-platform password unlock |
| `hybrid_mlkem1024_x25519` | NIST FIPS 203 **ML-KEM-1024** + RFC 7748 **X25519** hybrid encapsulation combined via `HKDF-SHA-512(ikm: ss_pq \|\| ss_x, salt: slotSalt, info: "tamalock.v2.hybrid.mlkem1024+x25519" \|\| ct_pq \|\| epk_x)` | Hardware-backed biometric unlock per device (compact 96-byte deterministic seed sealed in platform hardware keystore) |

- Changing a box password re-wraps `BMK` in the password slot without re-encrypting stored media blobs.
- All key derivation and chunk encryption runs in background isolates/threads so UI rendering stays responsive.

### 2.2 Domain-Separated Subkeys (`HKDF-SHA-512`)
All per-object keys are derived from `BMK` via `HKDF-SHA-512` with explicit domain separation:

- **Box header**: `tamalock.v2.header` (AAD: `tamalock.v2.header:<boxId>`)
- **Item blob key & nonce key**: `tamalock.v2.item:<itemUuid>` and `tamalock.v2.item-nonce:<itemUuid>`
- **Thumbnail**: `tamalock.v2.thumb:<itemUuid>`
- **Trickplay pack**: `tamalock.v2.trickplay:<itemUuid>`
- **Subtitle track**: `tamalock.v2.sub:<subUuid>`
- **Device metadata log**: `tamalock.v2.meta:<deviceUuid>` (AAD: `tamalock.v2.meta:<boxId>:<deviceUuid>`)

### 2.3 Chunked Blob Container (`TML2`)
Every item blob (`items/<uuid>.tmi`) uses a fixed-chunk AEAD container enabling O(1) random-access byte-range decryption for streaming video, lossless audio, and large comic archives:

- **Header (48 bytes, big-endian)**:
  - `magic`: `4 bytes` (`"TML2"`)
  - `version`: `1 byte` (`0x02`)
  - `reserved`: `3 bytes` (strictly `0x00`)
  - `chunkSize`: `uint32` (default `65536` = 64 KiB; validated within `64 B .. 4 MiB`)
  - `plaintextSize`: `uint64` (validated `<= 1 TiB`)
  - `itemUuid`: `16 bytes` (RFC 4122 UUID)
  - `trailingReserved`: `12 bytes` (strictly `0x00`)
- **Per-Chunk Encryption** (`chunkIndex = 0, 1, ...`):
  - Cipher: **AES-256-GCM** with 16-byte authentication tag.
  - Empty files (`plaintextSize == 0`) carry 1 authenticated 0-byte final chunk so truncation or empty-file forgery cannot bypass authentication.
  - Byte offset `p` maps directly to chunk `i = p / chunkSize` at offset `48 + i * (chunkSize + 16)`.

### 2.4 Zero-Plaintext `.tamalock` Directory Bundle
```text
<boxUuid>.tamalock/
├── manifest.tml               # Versioned key slots + AES-256-GCM encrypted box header (bounded read, symlink-rejected)
├── items/<itemUuid>.tmi       # TML2 chunked AES-256-GCM media/archive/file blobs
├── thumbs/<itemUuid>.tmt      # Encrypted thumbnail blobs
├── thumbs/<itemUuid>.tpt      # Encrypted video trickplay preview packs (TMTP)
├── subs/<subUuid>.tms         # Encrypted sidecar/imported subtitle tracks
└── meta/<deviceUuid>.tmm      # Per-device encrypted CRDT/LWW metadata logs (conflict-free sync)
```

- **Zero Plaintext on Disk**: Box names, file names, nested folder paths, collections, reading progress, bookmarks, clip ranges, and EXIF metadata are never written in plaintext to disk or synced paths.
- **Path Safety & Atomic I/O**: Every identifier (`boxId`, `itemId`, `subId`, `deviceId`) is validated against strict UUID rules before path construction; symlinks are rejected and writes commit atomically.
- **Cross-Language Parity**: `test/vectors/pq_vault_vectors.json` enforces byte-for-byte parity across Dart (`lib/core/`), Swift (`ios/Packages/TamalockCore`), and Kotlin (`android/`).

---

## 3. Zero-Plaintext Media Playback & Readers

- **Video & Lossless Audio**: `EncryptedMediaLoopbackServer` serves decrypted byte ranges directly from RAM over `127.0.0.1` using a 256-bit cryptographically random per-session path token (`/video/<token>/<id>`) and strict origin validation, feeding `media_kit` (`libmpv` + `libass`) with O(1) seeking and zero temporary plaintext files. Locking a box immediately invalidates active sessions.
- **Comics, Manga & PDF**: Encrypted CBZ/ZIP, CBR/RAR, CB7/7z, and PDF documents decode on demand in memory (`libarchive`/`SWCompression`/`UnrarKit`/`pdfrx_engine`) with adaptive single-page, double-page, wide-spread isolation, RTL/LTR/Webtoon modes, and foldable Tabletop/Book Pose layouts.

---

## 4. Platform Integration Matrix

| Capability | iOS / iPadOS | macOS | Android | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| **Biometric / Hardware Key Slot** | Secure Enclave Keychain (`biometryCurrentSet`) | Touch ID / Secure Enclave Keychain | Android Keystore (StrongBox / TEE) + `BiometricPrompt` | Windows Hello (UserConsentVerifier gate) + user-scoped DPAPI (TPM CNG key binding planned) | Password default; hardware `fprintd` / `polkit` presence gate |
| **OS File Integration** | `TamalockFileProvider` + `FileProviderUI` | Finder `FileProvider` + `FileProviderUI` | SAF `TamalockDocumentsProvider` | Single-instance Explorer IPC + COM dialogs | XDG Desktop Portals (`GtkFileChooserNative`) |
| **Share / Save Target** | `TamalockShareExtension` | macOS Share Extension | `ShareReceiverActivity` | `--save-files` single-instance named pipe | Desktop action + drag-and-drop |
| **Sync & Portability** | Built-in iCloud Drive + local | Built-in iCloud Drive + local | Generic Synced Folder (SAF) + local | Generic Synced Folder + local | Generic Synced Folder + local |
| **Privacy & Auto-Lock** | Opaque `PrivacyOverlay` + fold/background lock | Opaque `MacPrivacyOverlay` + sleep/lock | `FLAG_SECURE` + hinge-angle Lock on Fold | Screen-capture guard + Win+L session lock | D-Bus `login1` / `ScreenSaver` auto-lock |
| **System Media Controls** | `MPNowPlayingInfoCenter` | `MPNowPlayingInfoCenter` | `MediaPlaybackService` (`MediaSession`) | Windows SMTC | D-Bus `MPRIS2` |
| **Cross-Process Sessions** | Keychain Access Group (`TMSS1`/`TMSS2`) | Keychain Access Group (`TMSS1`/`TMSS2`) | In-process `AndroidSessionKeyHolder` | In-process RAM session | In-process RAM session |
