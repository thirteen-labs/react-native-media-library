# Roadmap: future implementation

This file records the Plan A work that is deferred to a future release.
Last updated: 2026-12-17 (version 4.0.1).

In 4.0.0 (Plan A), the vNext audio metadata and artwork API is removed from the
JavaScript surface. The vNext native code still exists in this repository.
File-system helpers and `getPathByUri` work on Android and iOS.

## Platform status table (4.0.0)

This table comes from code review and the README. No device test was run for
4.0.0. The new iOS playlist, folder, lookup, event, cancellation, and incremental
changes were not compiled or tested on a device. The new Android `getPathByUri`
lookup and `refreshIncremental` item lists were not compiled or tested on a
device. The new native `getReplayGain` methods on Android and iOS were not
compiled or tested on a device.

Legend:

- ✅ **Working**: available on this platform.
- ⚠️ **Functional, limited**: available on this platform, with a limit in Notes.
- ❌ **Missing**: not available on this platform.

| Feature / API | Android | iOS | Notes |
|---------------|---------|-----|-------|
| `getAudio`, `getVideos`, `getImages` | ✅ Working | ✅ Working | Both platforms use their native media index. |
| `getDocuments` | ✅ Working | ✅ Working | Android: MediaStore. iOS: supported files in the app's Documents folder (shown in the Files app when Info.plist enables file sharing). |
| `getAlbums`, `getArtists`, `getGenres` | ✅ Working | ✅ Working | iOS builds these from Photos assets and audio tags. |
| `getPlaylists` | ✅ Working | ✅ Working | Android: MediaStore playlists. iOS: `.m3u`, `.m3u8` and `.pls` files in the app's Documents folder. Counts only entries that resolve to files in the app sandbox. |
| `getFolders` | ✅ Working | ✅ Working | Android: all indexed files. iOS: app Documents files, including the root folder (`path: "/"`). |
| `getFolderStatistics` | ✅ Working | ✅ Working | Same folders as `getFolders`. Root Documents uses `path: "/"`. |
| `search` | ✅ Working | ✅ Working | iOS searches Photos media and app Documents files. |
| `getById`, `getByUri` | ✅ Working | ✅ Working | IDs are platform-native: MediaStore IDs on Android, `PHAsset` local identifiers or document paths on iOS. iOS `getByUri` also accepts an item's `uri` file name, a relative document path, or a `file://` URL. |
| `getRecent`, `getFavorites`, `getLargestFiles` | ✅ Working | ✅ Working | Both platforms. |
| `getDuplicates` | ✅ Working | ✅ Working | Audio, video, and images only. Documents are not included. |
| `getStatistics` | ✅ Working | ✅ Working | iOS documents count only app Documents files. |
| `getLibrary`, `getLibraryQuery` | ✅ Working | ✅ Working | Built in JS from the four type queries. |
| `refresh`, `getLastRefreshTimestamp` | ✅ Working | ✅ Working | Both platforms. |
| `refreshIncremental` | ✅ Working | ✅ Working | Both platforms return counts plus `addedItems`, `modifiedItems`, and `removedIds`. Removed items are IDs only. |
| `checkPermissions`, `requestPermissions` | ✅ Working | ✅ Working | Android scoped media permissions. iOS Photos authorization. |
| `useMediaChangeEvent` (events) | ✅ Working | ✅ Working | Photos events are live. iOS Documents changes use `DispatchSource` watchers on the Documents folder, subfolders, and supported files (no polling). |
| `getAlbumArtwork`, `getArtworkUri`, `getArtworkBytes` | ✅ Working | ✅ Working | Android reads embedded art. iOS uses the album's representative asset. |
| `getVideoThumbnail`, `getImageThumbnail` | ✅ Working | ✅ Working | Code exists on both. Device output is not tested yet. |
| `getMetadata`, `getDetailedMetadata`, `getDetailedMetadataByUri`, `inspectMetadata` | ✅ Working | ✅ Working | Android: Media3, ExifInterface. iOS: AVAsset, CGImageSource. |
| `cancelMetadataExtraction`, `cancelAllMetadataExtraction` | ✅ Working | ✅ Working | Both platforms track in-flight jobs by job id or URI and return `true` when a job is cancelled. A cancelled call resolves with status `cancelled`. |
| `getPathByUri` | ✅ Working | ✅ Working | Android resolves `content://media/...` URIs (and `file://` URIs or existing paths) with the item ID, and returns `null` when the path is not available. iOS resolves `PHAsset` local identifiers and file URLs. |
| `fileExists`, `readDirectory`, `readDirectoryRecursive`, `fileSize`, `createFile`, `renameFile`, `deleteFile`, `copyFile`, `moveFile`, `getDirectoryStatistics`, `getMimeType`, `getFileExtension`, `readFileContents`, `writeFileContents` | ✅ Working | ✅ Working | Android uses `java.io.File`; paths must be accessible to the app (app folders, or shared storage with permission). iOS paths must be in the app sandbox. |
| Loudness gain: `getReplayGain`, `getPlaybackGainDb`, `resolveReplayGainDb` | ✅ Working | ✅ Working | Reads R128 and ReplayGain 1.0 tags only. Uses the native `getReplayGain` method. Device output is not tested yet. |
| vNext API: `getAudioMetadata`, `getAudioMetadataBatch`, `extractArtwork`, `saveArtwork`, `getCapabilities` | ❌ Missing | ❌ Missing | Removed from JS in 4.0.0. Native methods still exist on both platforms. See section 1. |

## 1. vNext audio metadata and artwork API

Status in 4.0.0: removed from JS. Native code stays. Loudness gain keeps a
small public API: `getReplayGain`, `getPlaybackGainDb`, and
`resolveReplayGainDb`. It uses the new native `getReplayGain` methods.

### What was removed from JS

- Functions: `getAudioMetadata(uri)`, `getAudioMetadataBatch(uris)`,
  `extractArtwork(audioUri)`, `saveArtwork(sourceUri, destUri?, options?)`,
  `getCapabilities()`.
- Type `SaveArtworkArgs`.
- File `src/audioMetadata.types.ts` (deleted) with:
  - Types and interfaces: `MediaStoreArtwork`, `MediaStoreAudioMetadata`,
    `ArtworkSaveFormat`, `ArtworkSaveOptions`, `MediaStoreCapabilities`.
  - Constant: `DEFAULT_ARTWORK_SAVE_OPTIONS` (`{ format: "original", quality: 0.85, preserveFormat: true }`).
  - Helpers: `r128RawToDb`, `parseReplayGainDb`,
    `parseReplayGainPeak`, `parseGainTagsFromHead`.
- Test file `__tests__/vnext.test.ts` (deleted).
- Optional methods in the TurboModule spec in `src/MediaStoreModule.ts`:
  `getAudioMetadata?`, `getAudioMetadataBatch?`, `extractArtwork?`,
  `saveArtwork?`, `getCapabilities?`.

### Loudness gain kept in 4.0.0

- `getReplayGain(uri)` returns `{ trackGain, albumGain, trackPeak, albumPeak, source }`.
- `getPlaybackGainDb(uri, mode?, preampDb?)` resolves the gain in dB.
- `resolveReplayGainDb(replayGain, mode?, preampDb?)` resolves a saved value.
- Types `ReplayGain`, `ReplayGainMode`, and `ReplayGainSource` are in
  `src/MediaStoreModule.types.ts`.
- The native `getReplayGain` method is in Android (`ReplayGainReader`) and iOS
  (`readReplayGainTags`). It reads only gain tags.
- README feature bullets and the "Unified Audio Metadata & Artwork Engine
  (vNext)" section.

### Native code that still exists

Android (`android/src/main/java/com/obsidian_north/mediastore/`):

- `MediaStoreModule.kt`: `@ReactMethod` entries for `getAudioMetadata`,
  `getAudioMetadataBatch`, `extractArtwork`, `saveArtwork`, `getCapabilities`.
- `metadata/audio/UnifiedAudioMetadataReader.kt`: per-file and batch reads.
- `metadata/audio/ReplayGainReader.kt` and `R128Parser.kt`: R128/ReplayGain tag scan.
- `artwork/ArtworkExtractor.kt` and `artwork/ArtworkSaver.kt`: artwork extract and save.

iOS (`ios/`):

- `MediaStoreModule.swift`: `getAudioMetadata`, `getAudioMetadataBatch`,
  `extractArtwork`, `saveArtwork`, `getCapabilities`.
- `MediaStoreModule.m`: matching `RCT_EXTERN_METHOD` declarations.
- `MediaStoreRepository.swift`: `getUnifiedAudioMetadata`, `extractArtworkFile`,
  `saveArtworkFile`, `readReplayGainTags`.

Native methods are allowed to exist without a JS wrapper. `npm run check:native`
still passes.

### To re-add in a future release

1. Restore the type and helper file from git history (`git show 3.6.3:src/audioMetadata.types.ts`
   or the commit before 4.0.0). Restore `__tests__/vnext.test.ts` too.
2. Add the 5 optional methods back to the `Spec` interface in `src/MediaStoreModule.ts`.
3. Add the JS wrappers back to `src/index.ts`:
   - `getAudioMetadata`, `getAudioMetadataBatch`, `extractArtwork`, `saveArtwork`,
     `getCapabilities`.
   - Normalize native values as before (null for missing fields, clamp to the
     TypeScript shapes).
   - `saveArtwork` defaults: `{ preserveFormat: true, format: "original" }`.
   - `getPlaybackGainDb` already exists and uses `resolveReplayGainDb`.
4. Export all types and helpers from `src/index.ts`.
5. Update the README (feature bullets, API section, examples) and `CHANGELOG.md`.
6. Run device tests first:
   - Android and iOS: single and batch metadata on tagged FLAC, MP3, and MP4 files.
   - Check R128 Q8.8 values (`256 = 1 dB`) and ReplayGain values against expected dB.
   - Check that `source` is `"r128"` or `"replaygain"`, with R128 priority.
   - Check artwork extract and save, including `{ format, quality, preserveFormat }`.
   - Check the artwork cache does not grow without limit on batch calls.
7. Run `npm run check:native`, `npm run typecheck`, `npm run build`, and `npm test`.

Design notes to keep:

- R128 wins over ReplayGain 1.0 when both exist.
- `mode: "album"` uses album gain, then track gain. Do not mix track and album gain.
- Peak values are linear floats. Gains are dB floats.
- The native tag scan reads head and tail (MP4 `moov` can be at the end).
- On iOS, tag scans only work for files that can be read as bytes (exported URLs,
  Documents files).

## 2. Other open items

- Device tests for loudness gain: a tagged FLAC, MP3, and MP4 file on each
  platform, plus an untagged file. The new native `getReplayGain` methods were
  not compiled locally.
- Device tests for the file helpers on Android (app folders and shared storage) and iOS (app sandbox). Android scoped storage limits raw path access; functions return failure values (false, "", or 0) when the app cannot access a path.
- Device tests for the new iOS playlists (`.m3u`, `.m3u8`, `.pls`), root folder entries in `getFolders`/`getFolderStatistics`, and `getByUri` file-name lookup. The Swift code was not compiled locally.
- Device tests for the Android `getPathByUri` content URI lookup on API 24 and API 33+ (scoped storage returns `null` when the path is hidden).
- Device tests on Android API 24–29 for folder filters (DATA fallback), favorites-only filters (returns an empty list), audio bitrate (read only on API 30+), and the audio favorite flag (API 30+).
- Device tests for iOS Documents `DispatchSource` events, metadata cancellation (`cancelMetadataExtraction` / `cancelAllMetadataExtraction`), and `refreshIncremental` item lists. The Swift code was not compiled locally.
- Run the CI `android-compile` and `ios-compile` jobs after this release. They
  were written without a local run.
