# Changelog

## 2.1

### New
- Compress again button in the sticker preview dock
- One-time "Tap to preview" hint in the pack grid
- Loading spinner inside the Add to WhatsApp button

### Improvements
- Animated stickers are compressed to under 350 KB, reducing frames before resolution
- Video clips default to 12 FPS (15 FPS still available)
- The pack grid shows still images to reduce heat
- The pack is prepared for WhatsApp in the background

### Fixes
- Saving packs and stickers is now atomic, to protect against data loss
- Lower memory use with GIFs that have many frames
- Temporary video files are deleted after closing the editor
- Background removal is hidden on iOS 16, where it is not supported

## 2.0

### New
- Sound for animated stickers: the trimmed clip's audio by default, an audio file, or a mic recording, encoded as Opus
- Sticker and sound preview in sync, with play and replay
- Video plays with sound while trimming, with a play and pause button
- Frame-by-frame stepping and timeline zoom
- Rounded corners (15%) and background removal as icon docks
- More emojis to choose from
- Backups include sound files

### Improvements
- New preview and trim UI built around icon docks
- Settings redesigned with unified cards
- Builds are manual only, errors are shown on the Summary page, and a new workflow deletes old releases

### Fixes
- Adding a pack to WhatsApp again now updates it instead of creating a new pack
- Importing audio files works by copying the file into the app first
- More precise trimming with exact frame seeking instead of the nearest keyframe
