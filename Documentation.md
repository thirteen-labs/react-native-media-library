# Documentation

**Package:** `@obsidian_north/react-native-mediastore`
**Version:** 4.0.1
**Platforms:** Android (MediaStore) and iOS (Photos Framework plus the app Documents folder)
**Module type:** React Native native module. It does not use Expo modules. It works with React Native CLI, Expo prebuild, and Expo Dev Builds.

This page is a short index. The full API reference is in `README.md`. The future plan and per-platform status table are in `ROADMAP.md`. The release history is in `CHANGELOG.md`.

## What the module does

- Queries audio, videos, images, and documents with sorting, filtering, and pagination.
- Reads albums, artists, genres, playlists, folders, and folder statistics.
- Searches across media types and looks up items by ID or URI.
- Lists recent, favorite, and largest files, finds duplicates, and reports library statistics.
- Extracts deep metadata on demand (tags, technical fields, EXIF, GPS, artwork) with levels, caching, and cancellation.
- Gets album artwork, video thumbnails, and image thumbnails.
- Watches media changes and emits `onMediaChange` events.
- Refreshes the library and reports incremental changes with added, modified, and removed items.
- Checks and requests media permissions.
- Reads loudness gain tags (R128 and ReplayGain 1.0) and resolves playback gain in dB.
- Provides file-system helpers and path lookup on both platforms.

## Platform notes

- **Android:** reads the system MediaStore index. The minimum Android version is 7.0 (API 24).
- **iOS:** reads Photos media with `PHAsset`. iOS has no system document index, so documents, playlists, and folders use the app's Documents folder. Add `NSPhotoLibraryUsageDescription` to `Info.plist`. Add `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` to show the Documents folder in the Files app.
- **vNext API:** the audio metadata and artwork API was removed from the JS surface in 4.0.0. The native code stays. Loudness gain keeps a small public API: `getReplayGain`, `getPlaybackGainDb`, and `resolveReplayGainDb`.
- **Tests:** JavaScript unit checks and static native parity checks exist. Native Swift and Kotlin code needs a device test pass. See the open items in `ROADMAP.md`.

## More documents

- `README.md` — features, installation, API reference, examples, and FAQ.
- `ROADMAP.md` — platform status table and future implementation plan.
- `docs/metadata-architecture.md` — metadata subsystem design notes.
- `CHANGELOG.md` — release history.
