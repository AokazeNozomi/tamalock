<p align="center">
  <img src="./assets/icon/app_icon_1024.png" alt="Tamalock" width="128" />
</p>

<h1 align="center">Tamalock</h1>

<p align="center">
  <a href="https://github.com/AokazeNozomi/tamalock/actions/workflows/ci.yml"><img src="https://github.com/AokazeNozomi/tamalock/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/platforms-iOS%20%7C%20iPadOS%20%7C%20macOS%20%7C%20Android%20%7C%20Windows%20%7C%20Linux-0a84ff" alt="Platforms" />
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-MITNC--1.0-6366f1" alt="License: MITNC-1.0" /></a>
</p>

**Tamalock** is an offline-first, post-quantum encrypted media vault for photos, videos, lossless audio, and comics or manga. It runs natively across **iOS**, **iPadOS**, **macOS**, **Android**, **Windows**, and **Linux** using portable `.tamalock` vault bundles.

## Features

- Hybrid post-quantum encryption keeps filenames, thumbnails, folders, and metadata strictly encrypted at rest.
- Hardware-backed biometric unlock supports Face ID, Touch ID, Android Keystore, Windows Hello, and Linux fingerprint readers.
- Zero-plaintext media streaming plays encrypted videos and lossless audio directly from memory with instant seeking.
- Audio and video playback includes synchronized lyrics, dual-track captions, and timestamped clip bookmarks.
- Built-in comic and manga reader handles CBZ, CBR, CB7, PDF, and adaptive double-page spreads.
- Adaptive Liquid Glass interface supports full light and dark modes plus foldable tabletop and book postures.
- Portable vault bundles sync conflict-free over iCloud Drive, Syncthing, Nextcloud, or any synced folder.
- Deep OS integration brings encrypted vaults to Apple Files, Finder, Android Documents, and native share sheets.
- Automatic privacy protection locks vaults on sleep, screen lock, or device fold and wipes keys from memory.
- Cross-language cryptographic test vectors guarantee identical vault behavior across Dart, Swift, and Kotlin.

With more features on the way! Check out the [issue tracker](../../issues) to see what's planned or requested.

## Getting Started

Clone the repository and run Tamalock with Flutter (`3.50.3+`):

```bash
git clone https://github.com/AokazeNozomi/tamalock.git
cd tamalock
flutter pub get && flutter run
```

See [docs/ARCHITECTURE.md](./docs/ARCHITECTURE.md) for the cryptographic specification and [docs/DESIGN_SYSTEM.md](./docs/DESIGN_SYSTEM.md) for the Liquid Glass design system.

## Support

- Bug reports and feature requests can be submitted via [GitHub Issues](../../issues).
- Security vulnerabilities should be reported privately per [SECURITY.md](./SECURITY.md).

## Contributing

Contributions are welcome! To verify changes locally across the workspace:

```bash
flutter analyze && flutter test
swift test --package-path ios/Packages/TamalockCore
```

## Credits

- Manga reader spread concepts are inspired by [Aidoku](https://github.com/Aidoku/Aidoku) (clean-room Flutter implementation; no GPL code copied).

## License

Licensed under the [MIT + NO CLAUDE License (MITNC-1.0)](./LICENSE).
