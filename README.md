# Yoink!

A simple, native macOS SwiftUI video downloader. Paste or drag-and-drop a link from YouTube, TikTok, Instagram, X, Reddit, Vimeo, and other sites supported by `yt-dlp` to download it in high quality.

## Features

- **Native macOS GUI** — clean SwiftUI window with unified toolbar, Light/Dark mode support, VoiceOver labels, standard keyboard shortcuts, and native Settings (`⌘,`).
- **Simple Paste & Download** — paste button (`⇧⌘V`), URL auto-validation, drag-and-drop link support, and automatic preview fetching (thumbnail, title, uploader, duration, max resolution).
- **High-Quality Options** — Best Available, 4K (2160p), 1080p HD, 720p HD, 480p, or Audio Only. Video formats: MP4 (QuickTime-compatible), MOV (QuickTime), WebM, MKV, or Original. Audio formats: M4A (AAC), MP3 (Low — 128 kbps), MP3 (High — 320 kbps), or Lossless (FLAC).
- **Progress Queue** — live download progress bars with percentage, size, speed, ETA, cancel, retry, open video, and reveal in Finder actions.
- **Smart Tool Detection** — automatically locates `yt-dlp`, `ffmpeg`, `brew`, and JS runtimes (`deno`/`node`), with one-click Homebrew install/update inside the app.

## Requirements

- macOS 14.0+ (built & tested on macOS 27.3, Apple Silicon)
- [`yt-dlp`](https://github.com/yt-dlp/yt-dlp) (`brew install yt-dlp` or click **Install** inside the app)
- [`ffmpeg`](https://ffmpeg.org) (optional, recommended for merging 4K/HD video and audio into MP4 — already detected if installed via Homebrew)

## Run

Double-click **`build/Yoink!.app`**, or launch from Terminal:

```zsh
open 'build/Yoink!.app'
```

## Build from Source

```zsh
./build.sh
```

This builds the release binary via Swift Package Manager, generates `AppIcon.icns`, assembles `build/Yoink!.app`, and ad-hoc signs it.

## Keyboard Shortcuts

- `⌘↩` — Start Download
- `⇧⌘V` — Paste Video Link from Clipboard
- `⌘O` — Choose Download Folder
- `⌘,` — Open Settings
