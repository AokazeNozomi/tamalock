# Phase 1 Plan — Post-Quantum Vault Core, Zero-Plaintext `.tamalock` Bundle & Cross-Language Parity

**Goal**: Ship the production Post-Quantum encrypted vault engine from day one (zero legacy `v1` format), enforcing **zero plaintext file/folder names or media on disk**, conflict-free iCloud directory-bundle sync, and byte-for-byte parity between the Flutter **Dart core** and the minimal **Swift extension mirror** via shared golden test vectors.

---

## 1. Architecture & Ownership Boundary

| Layer | Language & Location | Responsibilities | Explicitly Excluded |
| --- | --- | --- | --- |
| **Primary Vault Core** | Dart (`lib/core/crypto/`, `lib/core/vault/`, `lib/core/storage/`) | PQ crypto primitives, `.tamalock` v2 bundle I/O, encrypted CRDT/LWW metadata logs, RAM-only search index, encrypted thumbnail & trickplay storage, Box Settings (`Change Password`, `Export Box`, `Delete Box`), key zeroization. | Platform biometric/Keychain hardware APIs (delegated to thin platform channel/plugin). |
| **Minimal Extension Mirror** | Swift (`ios/Packages/TamalockCore`, shared by iOS & macOS) | Identical PQ crypto primitives, `.tamalock` v2 bundle I/O, encrypted metadata read/write, Keychain + App Group shared session key & biometric PQ slot unwrap. Strictly `<25 MB` RAM footprint. | Comic archive parsing (`CBZ`/`CBR`/`CB7`/`PDF`), audio/video decoding, subtitle parsing, OCR, search indexing. |
| **Cross-Language Parity Gate** | `test/vectors/pq_vault_vectors.json` | Deterministic test vectors for Argon2id, HKDF-SHA-512, ML-KEM-1024 + X25519 hybrid encapsulation, AES-256-GCM 64 KiB chunked streaming, manifest parsing, and CRDT log merge — executed in BOTH `flutter test` and `swift test`. | — |

---

## 2. Binary Specification — `.tamalock` Directory Bundle (v2 — Launch Format)

Every box stored in **iCloud Drive** or **On This Device** (`On This iPhone` / `On This iPad` / `On This Mac`) is an opaque directory package (`<random-uuid>.tamalock/`):

```text
<box-uuid>.tamalock/
├── manifest.tml                  # Public PQ key slots + AES-256-GCM encrypted box header
├── items/
│   └── <item-uuid>.tmi           # Chunked AES-256-GCM encrypted media/archive blob (64 KiB chunks)
├── thumbs/
│   └── <item-uuid>.tmt           # Encrypted thumbnail + optional video trickplay sprite sheet
├── subs/
│   └── <sub-uuid>.tms            # Encrypted sidecar / imported / transcribed subtitle tracks
└── meta/
    └── <device-uuid>.tmm         # Append-friendly encrypted CRDT/LWW metadata log per device
```

### Strict Zero-Plaintext Invariant (NON-NEGOTIABLE)
- **Zero plaintext filenames or folder names anywhere on disk or in iCloud Drive**:
  - Top-level box directory uses an opaque UUID (or user-visible `.tamalock` wrapper only if exported via `Export Box`, with internal items strictly UUIDs).
  - Every item filename, folder name, nested folder path, collection name, chapter title, page bookmark note, clip bookmark label, subtitle track label, and EXIF field is stored **strictly inside AES-256-GCM encrypted `meta/<device-uuid>.tmm` logs**.
  - Search index and decrypted folder trees exist **exclusively in RAM** while the box is unlocked and are explicitly zeroed/discarded on `Lock`, `Lock All`, Auto-Lock, background timeout, or `Lock on Fold`.

---

## 3. Cryptographic Primitives & Key Hierarchy

1. **Master Key (`MK`)**: 256-bit cryptographically random key generated via OS CSPRNG (`SecRandomCopyBytes` / `Random.secure()`). Never written to disk in plaintext.
2. **Subkey Derivation (`HKDF-SHA-512`)** from `MK` with domain-separated `info` tags:
   - `tamalock.v2.item:<item-uuid>` → unique 256-bit AES-GCM key per `.tmi` blob
   - `tamalock.v2.thumb:<item-uuid>` → unique 256-bit AES-GCM key per `.tmt` thumbnail/sprite
   - `tamalock.v2.sub:<sub-uuid>` → unique 256-bit AES-GCM key per `.tms` subtitle track
   - `tamalock.v2.meta:<device-uuid>` → unique 256-bit AES-GCM key per `.tmm` metadata log
   - `tamalock.v2.header` → 256-bit AES-GCM key for encrypted box display name & creation metadata in `manifest.tml`
3. **Password Key Slot (`Argon2id`)**:
   - Parameters stored per slot in `manifest.tml` (launch defaults: `m = 65536 KiB` (64 MiB), `t = 3` iterations, `p = 4` lanes, 32-byte random salt, 32-byte output).
   - Output `KEK_pw` wraps `MK` via AES-256-GCM with AAD = `manifest_version || box_uuid || slot_id`.
   - **`Change Password`** only re-wraps `MK` in a new Argon2id slot (instant, zero re-encryption of multi-GB media blobs).
4. **Hybrid Post-Quantum Key Wrapping Slots (`ML-KEM-1024 / FIPS 203 + X25519`)**:
   - Each device biometric / hardware slot (Face ID / Touch ID / future multi-device & shared-box slots) generates a hardware-Keychain-protected private keypair `(sk_mlkem1024, sk_x25519)`.
   - Wrapping `MK` computes:
     - `(ct_pq, ss_pq) = ML-KEM-1024.Encaps(pk_mlkem1024)`
     - `(epk_x, ss_x) = X25519.Encaps(pk_x25519)`
     - `KEK_hybrid = HKDF-SHA-512(ikm: ss_pq || ss_x, salt: slot_salt, info: "tamalock.v2.hybrid.mlkem1024+x25519" || ct_pq || epk_x)`
     - Wraps `MK` with `AES-256-GCM(key: KEK_hybrid, aad: slot_header)`.
   - On Apple platforms: uses native `CryptoKit` ML-KEM-1024 on iOS/macOS 26+ with portable FIPS 203 Swift implementation on iOS/macOS 17–25; in Dart: FFI binding to audited C/liboqs/boringssl or pure-Dart FIPS 203 verified against NIST KAT vectors.
5. **Chunked Random-Access File Cipher (`ChunkedCipherV2`)**:
   - Fixed `65,536`-byte (64 KiB) plaintext chunks encrypted with `AES-256-GCM`.
   - Deterministic per-chunk nonce: `HKDF-derived 4-byte prefix || uint64_be(chunk_index)` with AAD = `item_uuid || chunk_index || is_final_chunk`.
   - Enables `O(1)` byte-range seeking for multi-GB encrypted videos (`EncryptedMediaLoopbackServer`), audio streaming, and random-access comic page extraction without decrypting whole files into RAM.

---

## 4. Conflict-Free Multi-Device Metadata Sync (`meta/<device-uuid>.tmm`)

- Each device writes only to its own append-friendly encrypted log file (`meta/<device-uuid>.tmm`), containing signed/authenticated LWW-Element-Set / HLC-timestamped operations:
  - `CreateFolder` / `RenameFolder` / `MoveFolder` / `DeleteFolder` (arbitrary nesting depth)
  - `UpsertItem` / `RenameItem` / `MoveItem` / `DeleteItem`
  - `CreateCollection` / `SetItemCollections` / `DeleteCollection`
  - `UpsertReadingProgress` / `UpsertPageBookmark` / `SetWideSpreadOverride`
  - `UpsertClipBookmark` (`point` or `A–B` range + label + looping flag)
  - `AttachSubtitleTrack` / `DeleteSubtitleTrack`
- On unlock (and on iCloud `NSMetadataQuery` file-change notification), Tamalock decrypts all `meta/*.tmm` logs, merges operations deterministically by `(hlc_timestamp, device_uuid)`, and periodically compacts the local device's own log once it exceeds 1,000 tombstoned ops.
- **Zero iCloud conflict copies** when editing bookmarks or reading on iPhone, iPad, and Mac offline and syncing later.

---

## 5. Step-by-Step Implementation Tasks

1. **Crypto & Golden Vector Harness**:
   - Create `test/vectors/pq_vault_vectors.json` containing NIST FIPS 203 ML-KEM-1024 KATs, Argon2id test vectors, HKDF-SHA-512 subkey vectors, `ChunkedCipherV2` multi-chunk + truncation/tamper vectors, and CRDT merge scenarios.
   - Implement Dart PQ crypto (`lib/core/crypto/pq_crypto.dart`, `chunked_cipher_v2.dart`, `vault_manifest.dart`).
   - Replace legacy PBKDF2/key-file code in `ios/Packages/TamalockCore/Sources/TamalockCore/` (`CryptoPrimitives.swift`, `ChunkedCipher.swift`, `VaultManager.swift`, `Models.swift`) with the exact v2 PQ spec (zero legacy `v1` code paths).
2. **Directory-Bundle Storage & iCloud Coordination**:
   - Implement Dart `TamalockBundleStore` (`lib/core/storage/tamalock_bundle_store.dart`) + thin native macOS/iOS `NSFileCoordinator` / ubiquity container bridge (`VaultStorageBridge`) for iCloud Drive hydration, eviction awareness, and atomic writes.
   - Implement `EncryptedMetadataLog` + `VaultIndexInMemory` (RAM-only tree, collections, bookmarks, and prefix/substring search index with explicit `wipe()` on lock).
3. **Encrypted Thumbnails & Video Trickplay Sprites**:
   - Store encrypted thumbnail & video trickplay sheets inside `thumbs/<item-uuid>.tmt` during import (decrypted strictly into bounded LRU RAM cache when unlocked; purged immediately on lock).
4. **Box Lifecycle & Settings Operations**:
   - Wire `CreateBox`, `UnlockBox` (Password & Face ID / Touch ID PQ slot), `ChangePassword`, `ToggleBiometrics`, `ExportBox` (produces portable encrypted `.tamalock` archive), `OpenExistingBox`, `DeleteBox`, and `Lock` / `LockAll`.

---

## 6. Verification & Exit Criteria

- [x] `flutter test` passes 100% of Dart crypto, bundle I/O, CRDT conflict-merge, and golden parity vectors.
- [x] `swift test` in `ios/Packages/TamalockCore` passes the **exact same** `test/vectors/pq_vault_vectors.json` vectors.
- [x] Cross-interop test: box created in Dart unlocks & imports items in Swift (and vice versa) with zero errors.
- [x] Security audit test: recursive `grep` / filesystem inspection of a populated `.tamalock` directory confirms **zero plaintext filenames, folder names, collection names, bookmark titles, or media bytes** anywhere on disk.
- [x] Memory check: random-access seeking on a 1 GB encrypted `.tmi` blob uses `<16 MB` peak delta RAM.
- [x] `flutter analyze` reports 0 issues.
