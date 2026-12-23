<p align="center">
  <img src="./docs/images/hero-banner.jpg" alt="Tamalock" width="800" />
</p>

<p align="center">
  <a href="https://github.com/AokazeNozomi/tamalock/actions/workflows/release.yml"><img src="https://github.com/AokazeNozomi/tamalock/actions/workflows/release.yml/badge.svg" alt="Release" /></a>
  <a href="https://github.com/AokazeNozomi/tamalock/actions/workflows/ci.yml"><img src="https://github.com/AokazeNozomi/tamalock/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/AokazeNozomi/tamalock/releases"><img src="https://img.shields.io/github/v/release/AokazeNozomi/tamalock?color=6366f1" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/platforms-iOS%20%7C%20iPadOS%20%7C%20macOS%20%7C%20Android%20%7C%20Windows%20%7C%20Linux-0a84ff" alt="Platforms" />
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-MITNC--1.0-6366f1" alt="License: MITNC-1.0" /></a>
</p>

**Tamalock** is a private, offline-first vault for your photos, videos, lossless music, and comics or manga. It runs natively across **iPhone**, **iPad**, **Mac**, **Android**, **Windows**, and **Linux** with no account, cloud lock-in, or tracking.

## Current Features

- Post-quantum encryption protects every file, folder name, thumbnail, and reading bookmark at rest.
- Unlock vaults instantly with a password, Face ID, Touch ID, Windows Hello, or fingerprint.
- Stream encrypted videos and lossless audio directly from memory with zero unencrypted temporary files.
- Follow synchronized lyrics, dual-language subtitles, and saved clip bookmarks in the built-in media players.
- Read CBZ, CBR, CB7, and PDF comics or manga with double-page spreads and right-to-left mode.
- Sync portable vaults cleanly over iCloud Drive, Syncthing, Nextcloud, or any synced folder.
- Open and save vaulted items directly from Apple Files, Finder, Android Files, and your Share menu.
- Clean Liquid Glass interface in light and dark mode that adapts to phones, tablets, desktops, and foldables.
- Automatically locks your vaults when you fold your device, lock your screen, or sleep your computer.

With more features on the way! Check out the [issue tracker](../../issues) to see what's been requested.

## Getting Started

Download the latest build for your platform from [GitHub Releases](../../releases), or run locally from source:

```bash
git clone https://github.com/AokazeNozomi/tamalock.git && cd tamalock
flutter pub get && flutter run
```

## Preview

<p align="center">
  <img src="./docs/images/preview.jpg" alt="Tamalock preview" />
</p>

## Support

- Bug reports and feature requests can be submitted via [GitHub Issues](../../issues).
- Security details live in [Architecture & Security](./docs/ARCHITECTURE.md) and [SECURITY.md](./SECURITY.md).

## Credits

- Manga reader spread concepts are inspired by [Aidoku](https://github.com/Aidoku/Aidoku).

## License

Licensed under the [MIT + NO CLAUDE License (MITNC-1.0)](./LICENSE).
