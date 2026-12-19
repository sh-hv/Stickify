# Stickify

An iOS app for creating WhatsApp sticker packs (static and animated), fully local, no account, no internet.

## Features

- Image packs and animated packs from video or GIF
- Crop (square, 4:3, 3:4, 16:9, 9:16, or freehand), zoom, move and add text
- 15% rounded corners and automatic background removal
- Live video preview with sound, and a trim bar (up to 10 s) with frame-by-frame stepping and timeline zoom
- Sound for animated stickers: the trimmed clip's audio by default, an audio file, or a mic recording (Opus, up to 10 s)
- Sticker and sound preview in sync, with play and replay
- Automatic compression to fit WhatsApp limits (512×512, 15 fps, 100 KB static, 500 KB animated)
- One emoji per sticker, with a large set to choose from
- Adding a pack to WhatsApp again updates it instead of creating a new one
- Backup and restore all packs, sounds included, as a ZIP file
- Arabic and English, light and dark themes, accent colors

## Build

No local Xcode needed. The build runs on GitHub Actions.

1. Push the project to the `main` branch
2. Open **Actions**, choose **Build IPA**, press **Run workflow** and wait for it to finish
3. Download `Stickify.ipa` from **Releases**
4. Install it with AltStore or SideStore

Builds are manual and do not start on every push. Run **Delete old releases** to remove old releases and keep the newest. If a build fails, the error lines appear on the run's Summary page.

The IPA is unsigned; signing happens at install time.

## Customization

- `Sources/stickify.icon`: the app icon (Icon Composer)
- `Sources/Assets.xcassets/XLogo.imageset`: X logo

## Structure

```
.github/workflows/build.yml              build steps
.github/workflows/cleanup-releases.yml   delete old releases
project.yml                              project config
Sources/                                 app source
```

## Requirements

iOS 16 or later. WhatsApp installed to add packs.

Sticker sound needs WhatsApp for iOS 2.26.48.23 or later.

---

[![Changelog](https://img.shields.io/badge/Changelog-view%20release%20notes-blue?style=for-the-badge)](CHANGELOG.md)
