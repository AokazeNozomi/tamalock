# Security Policy

## Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub issues.

Instead, report them privately using [GitHub Security Advisories](https://github.com/AokazeNozomi/tamalock/security/advisories/new). Include a clear description of the issue, affected platform(s), and reproduction steps or proof-of-concept details where applicable.

## Security Model & Invariants

Tamalock is designed as an offline-first, zero-plaintext media vault:

- **Vault encryption**: `.tamalock` v2 bundles use RFC 9106 **Argon2id** (`m = 64 MiB, t = 3, p = 4`), hybrid **ML-KEM-1024 (FIPS 203) + X25519** key encapsulation for hardware biometric slots, **HKDF-SHA-512** domain-separated subkeys, and **64 KiB chunked AES-256-GCM** (`TML2`).
- **Zero-plaintext storage**: File names, folder trees, collections, bookmarks, thumbnails, subtitles, and metadata logs are encrypted before touching disk or synced folders (iCloud Drive / Synced Folder).
- **In-memory media playback & zeroization**: Media streams decrypt on demand in RAM over an authenticated loopback endpoint, and unlocked vault keys and search indexes are zeroized on lock, sleep, or device fold.
- **Cross-language parity**: Cryptographic implementations in Dart, Swift, and Kotlin are validated against shared deterministic golden vectors in `test/vectors/pq_vault_vectors.json`.

## Audit Status

Tamalock has undergone internal security reviews and cross-language test vector verification, but **has not yet undergone an independent third-party cryptographic audit**. Evaluate your threat model accordingly before storing high-risk or life-critical data.
