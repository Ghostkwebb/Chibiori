<div align="center">

  <img src="Chibiori_Logo.png" alt="Chibiori Logo" width="160" height="160" />

  # Chibiori (千織)

  **Native, offline-first anime tracker & airing calendar for macOS**

  [![Swift](https://img.shields.io/badge/Swift-5.10%2B-orange.svg?style=flat-square)](https://developer.apple.com/swift/)
  [![Platform](https://img.shields.io/badge/macOS-14.0%2B-lightgrey.svg?style=flat-square)](https://www.apple.com/macos/)
  [![Architecture](https://img.shields.io/badge/Apple%20Silicon-arm64-blue.svg?style=flat-square)](https://www.apple.com/mac/)
  [![Release](https://img.shields.io/github/v/release/Ghostkwebb/Chibiori?style=flat-square)](https://github.com/Ghostkwebb/Chibiori/releases/latest)

  <p>
    Track your anime library, compare scores across sites, get sequel alerts, and follow weekly broadcasts — built natively with <b>SwiftUI</b> and <b>SwiftData</b>, with no accounts or tracking.
  </p>

  <a href="https://github.com/Ghostkwebb/Chibiori/releases/latest/download/Chibiori.dmg">
    <img src="https://img.shields.io/badge/Download-Chibiori.dmg-blue?style=for-the-badge&logo=apple&logoColor=white" alt="Download Chibiori" />
  </a>

</div>

---

> [!IMPORTANT]
> **Requirements**: Requires **macOS 14.0 (Sonoma)** or newer. The prebuilt `Chibiori.dmg` is for **Apple Silicon (`arm64`)** Macs; Intel Macs can build from source.

## Features

- **Poster Grid & Compact Table**: Zoomable poster grid and dense table view with filtering by airing status, sorting, and instant local search.
- **Multi-Site Ratings**: View and compare scores from **MyAnimeList (MAL)**, **AniList (AL)**, **Shikimori (SHK)**, and **Kitsu (KT)** with clickable badges, plus a toolbar Score Source picker that controls card badges, table scores, and score sorting.
- **Sequel & Season 2 Alerts**: Scans your completed list in parallel AniList batches with live progress and streaming results. Filters out manga and light novels so only anime sequels and spin-offs appear, labeled **Announced**, **Airing Now**, or **Released**.
- **Weekly Airing Calendar & Discovery**: Follow currently airing shows by broadcast day and search anime online across AniList and MyAnimeList.
- **Rich Inspector**: Related seasons & franchise explorer, dubbed audio language tags with a custom dub editor, English/Romaji/Native titles with per-anime custom overrides, personal ratings, episode progress, and notes.
- **Private Local Storage & Hardened Backups**: Stores your library in a dedicated SwiftData database (`~/Library/Application Support/Chibiori/Chibiori.store`), mirrors backups to iCloud Drive (`Chibiori_CloudSync.json` + `.previous.json`) and local rolling snapshots (`~/Library/Application Support/Chibiori/Backups/`), blocks accidental overwrite from a drastically smaller library, and supports JSON import/export plus MyAnimeList XML import.
- **In-App Updates**: Check for, download, install, and relaunch new versions directly from GitHub Releases.

## Installation

1. Download **`Chibiori.dmg`** from the [Releases page](https://github.com/Ghostkwebb/Chibiori/releases/latest).
2. Open the DMG and drag **`Chibiori.app`** into **`/Applications`**.
3. If macOS Gatekeeper blocks the first launch (ad-hoc signed), run:
   ```zsh
   xattr -dr com.apple.quarantine /Applications/Chibiori.app
   ```
   Or go to **System Settings → Privacy & Security → Open Anyway**.

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `↑` `↓` `←` `→` | Navigate cards in Poster Grid, Discover, Weekly Calendar, and Sequel Alerts |
| `⌘` + `1` | Switch to Poster Grid view |
| `⌘` + `2` | Switch to Compact Table view |
| `⌘` + `+` / `⌘` + `-` / `⌘` + `0` | Zoom grid posters in, out, or reset to default size |
| `⌘` + `⌥` + `I` | Toggle Inspector sidebar |
| `⌘` + `⇧` + `F` | Jump to Search / Discover |
| `⌘` + `⇧` + `K` | Jump to Weekly Calendar |

## Building from Source

Requires macOS 14.0+ and Xcode (or Xcode Command Line Tools):

```zsh
git clone https://github.com/Ghostkwebb/Chibiori.git
cd Chibiori
swift test
./scripts/build_app.sh
```

The signed app bundle is output to `./Chibiori.app`. To package a DMG (uses `create-dmg` if installed, otherwise `hdiutil`):

```zsh
./scripts/create_dmg.sh
```

## Tech Stack & Credits

- **App**: Swift 5.10+, SwiftUI, AppKit, SwiftData
- **APIs**: [AniList GraphQL](https://anilist.gitbook.io/anilist-apiv2-docs/), [Jikan v4](https://jikan.moe/) (MyAnimeList), [Shikimori](https://shikimori.io/api/doc), [Kitsu](https://kitsu.docs.apiary.io/)
- **Icons**: Apple SF Symbols & native macOS Liquid Glass app icon (`icons/new_logo_chibiori.icon`)
