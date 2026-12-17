# Changelog

## 4.0.1 (2026-12-17)

### Chores

- Reverted the `thirteen-labs` package rebrand. The npm scope, author, Android package/namespace, iOS dispatch queue labels, import paths, and documentation are back to `obsidian_north`.
- Synced version metadata to `4.0.1` across `package.json`, `package-lock.json`, and the Android Gradle fallbacks.

## 4.0.0 (2026-12-17)

### Breaking Changes

- **Removed the vNext audio metadata and artwork API from the JavaScript surface.** Removed functions: `getAudioMetadata`, `getAudioMetadataBatch`, `extractArtwork`, `saveArtwork`, `getCapabilities`. Removed `src/audioMetadata.types.ts` with these types and helpers: `MediaStoreAudioMetadata`, `MediaStoreArtwork`, `MediaStoreReplayGain`, `MediaStoreCapabilities`, `ArtworkSaveOptions`, `ArtworkSaveFormat`, `DEFAULT_ARTWORK_SAVE_OPTIONS`, `r128RawToDb`, `parseReplayGainDb`, `parseReplayGainPeak`, `parseGainTagsFromHead`. Use `getMetadata()`, `getDetailedMetadata()`, `getDetailedMetadataByUri()`, and `inspectMetadata()` instead. The native methods stay in the Android and iOS code. See `ROADMAP.md` for a future re-release. Loudness gain stays available as a small separate API: `getReplayGain()`, `getPlaybackGainDb()`, `resolveReplayGainDb()`, and the `ReplayGain`, `ReplayGainMode`, `ReplayGainSource` types.
- Removed `__tests__/vnext.test.ts` (it covered removed exports).

### Features

- **Loudness gain is still available.** Added a small loudness-only API: `getReplayGain(uri)` returns the R128 / ReplayGain tags, `getPlaybackGainDb(uri, mode?, preampDb?)` returns the gain to apply in dB, and `resolveReplayGainDb(replayGain, mode?, preampDb?)` resolves a saved value. New native `getReplayGain` methods scan only the gain tags on Android (`ReplayGainReader`) and iOS (`readReplayGainTags`). This does not restore the rest of the vNext API. The new Swift and Kotlin methods were not compiled or tested on a device.
- **File-system helpers now work on Android.** Removed the iOS-only JS guard and the `UNSUPPORTED_ON_PLATFORM` error code from `src/index.ts`. The 14 helpers (`fileExists`, `readDirectory`, `readDirectoryRecursive`, `fileSize`, `createFile`, `renameFile`, `deleteFile`, `copyFile`, `moveFile`, `getDirectoryStatistics`, `getMimeType`, `getFileExtension`, `readFileContents`, `writeFileContents`) now call the native Android code. Android fixes: `deleteFile` deletes a folder with its contents, `createFile` and `copyFile` return the path, `renameFile` creates missing parent folders, `copyFile` streams the file, `getFileExtension` returns lowercase, and `getDirectoryStatistics` uses the same byte-size histogram thresholds as iOS.
- **`getPathByUri()` now works on Android.** The JS guard no longer rejects it on Android. The native Android lookup now parses the media `content://` URI (audio, video, images, files/downloads) and queries by item ID instead of reading the first row. It also accepts `file://` URIs and existing paths, and returns `null` when the path is not available.
- **`refreshIncremental()` returns changed items on both platforms.** `IncrementalChanges` adds optional `addedItems`, `modifiedItems`, and `removedIds` fields. Removed items are reported as IDs only. iOS no longer keeps removed document paths in its known set, so each removal is counted once.
- **iOS Documents events are live.** The 2-second poll is replaced by `DispatchSource` file-system watchers on the Documents folder, its subfolders, and supported files. A foreground rescan remains as a safety net.
- **Metadata cancellation works on iOS.** `getMetadata()`, `getDetailedMetadata*()`, and `inspectMetadata()` register a job while they run. `cancelMetadataExtraction(jobIdOrUri)` and `cancelAllMetadataExtraction()` now return `true` when a job is cancelled, and the cancelled call resolves with status `cancelled` and error code `CANCELLED`.

### Chores

- **iOS: completed the limited or missing query APIs.** `getPlaylists()` now reads `.m3u`, `.m3u8`, and `.pls` files from the app's Documents folder instead of returning `[]`. `getFolders()` and `getFolderStatistics()` now include the Documents root (`path: "/"`). `getByUri()` now also matches an item's `uri` file name (case-insensitive) and document relative paths or file names. `getById("document", id)` and `getDetailedMetadata("document", id)` accept relative paths and file names. The `getDocuments` platform note now states that the Documents folder can be shown in the Files app with Info.plist file sharing.
- README: removed the vNext sections, fixed the iOS documents text, added an iOS Info.plist note, added a migration section, and documented the Android and iOS file helper path rules.
- Bumped version to 4.0.0.

## 3.6.2 (2026-11-28)

> 3.6.1 was never published to npm. Its fixes ship in 3.6.2 together with the items below.

### Bug Fixes

- **`getLibrary()` threw on both platforms.** Neither Android nor iOS implements a native `getLibrary` method, but the JS wrapper called it unconditionally. It is now implemented by batching the four existing queries (`getAudio`/`getVideos`/`getImages`/`getDocuments`) with the same sort/filter/pagination and plugin behavior, so it works on Android and iOS.
- **`writeFileContents(filePath, data)` passed its arguments in the wrong order**, and the public type accepted only `string` while the native spec also allows `Uint8Array`. The wrapper now forwards `(filePath, data)` and accepts both data types. (Native implementations are still tracked separately.)
- **`DuplicateItem.items` was required but never populated.** Android and iOS only report `fileHash`, `count`, and `totalSize`. The field is now optional and widened to the four media item types so callers are forced to handle its absence.

### Native — iOS

- **The iOS target could not compile or register.** Removed three duplicate `getByUri` declarations, replaced the invalid `PHAsset.fetchOptions()` call in `MediaStoreObserver` with real `PHFetchResult` diffing, and added `ios/MediaStoreModule.m` with `RCT_EXTERN_REMAP_MODULE(MediaStore, ...)` plus every exported method. Swift classes cannot use `RCT_EXPORT_MODULE`, so this bridge file is what makes the module discoverable by the bridge. The podspec now compiles `*.m` as well as `*.swift`.
- **Added the missing iOS exports** `search`, `getDetailedMetadataByUri`, `getDirectoryStatistics`, `getMimeType`, `getFileExtension`, `readFileContents`, and `writeFileContents`. File methods now resolve the same path strings / numbers as Android instead of booleans, and `getArtworkUri` bridges `nil` as `NSNull`.
- **Fixed iOS directory scanning**: full paths and correct `isDirectory` values in `readDirectory`/`readDirectoryRecursive`, a working size histogram in `directoryStatistics`, and a valid `createFile` implementation.

### Native — Android

- **API-level projection guards**: `RELATIVE_PATH` (API 29), `ALBUM_ARTIST`/`DISC_NUMBER`/`IS_FAVORITE`/`CD_TRACK_NUMBER`/`NUM_TRACKS` and video colour fields (API 30) are now added only when the device supports them, so queries no longer fail on API 24–28. `includeHidden` and `getFavorites` are guarded the same way.
- **Query cache now actually hits**: option records are `data class`es, so the cache key built from them is stable instead of an object identity hash.
- **`ImageItem.dateTaken` is now milliseconds** on Android, matching iOS and the rest of the JS API.
- **`readDirectory`/`readDirectoryRecursive` return `{ name, path, isDirectory }` objects** on Android (previously bare path strings), including directories in recursive results, matching iOS and the TypeScript types.
- **Added `readFileContents`/`writeFileContents` bridge methods** so the documented file API works on Android too. Binary data is accepted as a `Dynamic` value (string or byte array).

### Follow-up fixes

- **`requestPermissions()` could resolve before the user answered.** Android now waits on `PermissionAwareActivity`'s result listener (with a 60s safety timeout) instead of a fixed 500 ms delay, and the request is dispatched on the main thread.
- **Metadata cancellation was a no-op on Android.** `MetadataService` now tracks in-flight extractions with `CancellationSignal`s, and `cancelMetadataExtraction()` accepts either a job id or the URI being read. `cancelAllMetadataExtraction()` cancels every active job. iOS, which has no job queue, now honestly resolves `false` instead of `true`.
- **`getRecent()` / `getLargestFiles()` applied `limit` per media type**, so `limit: 50` could return 200 items. They now sort the combined results and take the limit once.
- **`refreshIncremental()` reported every change as `added`.** Both platforms now track known item IDs and report `added` / `modified` separately.
- **Bulk image queries no longer open every file for EXIF.** `cameraMake`/`cameraModel` are only read for single-item lookups; full EXIF remains available through `getMetadata()` / `getDetailedMetadata()`.
- **CI now checks native parity.** Added `scripts/check-native.js` (`npm run check:native`) and a `native-sanity` job that catches duplicate Swift methods, missing bridge declarations, and spec methods missing on Android. Full native compilation still requires a host app.

### Tests

- Added `__tests__/index.test.ts` covering the `writeFileContents` argument order and the `getLibrary` batch behavior.

## 3.6.1 (2026-09-30)

> Not published to npm; these fixes shipped in 3.6.2.

### Bug Fixes

- **R128 / ReplayGain was never read from MP3 or MP4.** The tag scan matched `KEY<spaces>=<spaces>VALUE`, but only Vorbis comments (FLAC / Ogg / Opus) use `=`. ID3v2 TXXX frames separate the tag from its value with a NUL plus an encoding byte, and MP4 freeform `----` atoms with a 4-byte flags field, so both silently returned an empty gain. The 3.6.0 claim of MP4/ID3v2 coverage was incorrect. The pattern now accepts `=` **or** a short run of non-printable bytes, and anchors the value to a numeric shape so binary padding cannot be read as a gain. FLAC/Ogg/Opus behaviour is unchanged.
- **MP4 `moov` atoms are frequently at the end of a file**, past the 2–8 MB head window. Files are now scanned head **and** tail, so gain tags in a trailing `moov` are reachable.
- **`getCapabilities()` could not identify the backing store.** It reported `mediaStore: true` on iOS, which reads as "is this MediaStore-backed?" — false there, since iOS reads through the Photos Framework. Correcting that value outright would break callers who use it as "does this platform index the media library" and gate on it, so instead: `platform: "android" | "ios"` and `photosLibrary` were added as accurate signals, and `mediaStore` is now **deprecated** but kept `true` on both platforms so nothing breaks. `platform` and `photosLibrary` are optional, so consumer code written against 3.6.0 keeps compiling unchanged.
- **`readableMapToMap` dropped array-valued bridge options** (`ReadableType.Array` mapped to `null`), losing data silently. Arrays are now converted recursively, and the object branch no longer uses `!!`.

### Internal

- Added `parseGainTagsFromHead` to `src/audioMetadata.types.ts` as a tested reference implementation of the native container scan, with 7 tests covering FLAC/Vorbis, ID3v2, MP4 freeform, tag-family priority, untagged media, and binary-padding rejection. The TypeScript, Kotlin and Swift patterns were verified to produce identical results across all fixtures.

## 3.6.0 (2026-09-06)

### New Features — Native Metadata & Artwork Engine (replaces `@missingcore`)

- **Unified audio metadata** `getAudioMetadata(uri)` / `getAudioMetadataBatch(uris)`: single `MediaStoreAudioMetadata` with standard tags, technical fields, `artwork`, and normalized `replayGain`. Batch keeps artwork lightweight (availability only) for library scans.
- **R128 + ReplayGain 1.0** (`metadata/audio/R128Parser.kt`, `ReplayGainReader.kt`): dependency-free head-scan for `R128_*_GAIN` / `REPLAYGAIN_*` across FLAC/Vorbis/Opus comments, ID3v2 TXXX, and MP4 freeform atoms. R128 Q8.8 (`256 = 1 dB`) normalized natively; `source: "r128" | "replaygain"` with R128 priority. iOS mirrors via `readReplayGainTags` in `MediaStoreRepository.swift`. (MP4/ID3v2 coverage was broken until 3.6.2 — see above.)
- **Artwork engine** (`artwork/ArtworkExtractor.kt`, `ArtworkSaver.kt`): `extractArtwork(uri)` (embedded → cache file with mime/dimensions/size) and `saveArtwork(source, dest?, options?)` with `{ preserveFormat: true }` default — no lossy JPEG 0.85 recompression unless `{ format: "jpeg", quality }` requested.
- **Capabilities** `getCapabilities()`: `{ metadata, artwork, replayGain, r128, batchMetadata, mediaStore }` so Lumora never assumes per-platform support. (It could not actually identify the backing store — `platform` and `photosLibrary` arrive in 3.6.2 — see above.)
- **TS helpers** (`src/audioMetadata.types.ts`): `r128RawToDb`, `parseReplayGainDb/Peak`, `resolveReplayGainDb(metadata, mode, preamp)` implementing the track/album/off hierarchy, plus `getPlaybackGainDb(uri, mode, preamp)`.

## 3.5.4 (2026-09-05)

### Bug Fixes

- **Kotlin `mapOf` syntax** `android/.../MediaStoreModule.kt:733`: fixed `getDirectoryStatistics` using JS syntax `"key": value` inside `mapOf` — changed to `"key" to value` (`fileCount`, `totalSize`, `folderCount`, `histogram` + inner histogram). Failure was `Cannot infer type for this parameter` / `Argument type mismatch: Pair<K,V> expected` on `:obsidian_north_react-native-mediastore:compileReleaseKotlin` (Gradle 9.3.1, Kotlin 2.x).
- **Version sync** `package.json:3` / `android/build.gradle.kts:12` now `3.5.4` via `npm run sync-version`

## 3.5.3 (2026-09-04)

### Bug Fixes

- **Kotlin coroutine returns** `android/.../MediaStoreModule.kt:634`: removed explicit `return` inside `coroutineMethod {}` lambdas (`listFiles`, `recursiveList`, `fileLength`, `deleteFile`, `getDirectoryStatistics`) — labeled `return@coroutineMethod` required; bare `return` escaped `ReactMethod` and broke compilation / `Unit` inference
- **Directory statistics accumulation** `android/.../MediaStoreModule.kt:730`: fixed pass-by-value bug where `recursiveStats(dir, fileCount, totalSize, folderCount, histogram)` never accumulated — primitives copied on each recursion, always returned zeros; replaced with `DirectoryStats` data class holding mutable state
- **Null-safety** `android/.../MediaStoreRepository.kt:68`: `uri.authority.contains("media")` → `uri.authority?.contains("media") == true` to avoid NPE on non-media URIs; `repository.queryX` → `queryX` (class already is the repository) and `catch` now `return null` explicitly
- **MimeUtils API** `android/.../MediaStoreModule.kt:780`: `MimeUtils.getMimeType(ext)` → `getMimeFromExtension(ext)` to match actual util signature; added missing `MimeUtils` + `CursorUtils` imports
- **Version sync** `package.json:3` / `android/build.gradle.kts:12` now `3.5.3` via `npm run sync-version`

## 3.5.2 (2026-09-04)

### Chores

- **Version bump only** `package.json:3` / `android/build.gradle.kts:12` `3.5.1` → `3.5.2`; `scripts/sync-version.js:11` now syncs both `?: "x.y.z"` and `} else "x.y.z"` fallbacks with global replace

## 3.5.1 (2026-09-04)

### Bug Fixes

- **Gradle 9 / AGP 7.x compatibility** `android/build.gradle.kts:34`: removed unconditional `androidResources { isNonTransitiveRClass = true }` (introduced in AGP 8.3) that broke `moon-player` on Gradle 9.3.1 (`Unresolved reference 'isNonTransitiveRClass'`). Replaced with conditional comment; `consumerProguardFiles("consumer-rules.pro")` now added.
- **Guava bloat** `android/build.gradle.kts:86`: `guava:33.4.8-android` → `listenablefuture:1.0` + `kotlinx-coroutines-guava` (Inspector only needs `ListenableFuture`), added `android/consumer-rules.pro` for R8 keeps.
- **iOS private KVC** `ios/MediaStoreRepository.swift:11`: replaced `resource.value(forKey:"URL")` / `asset.value(forKey:"filename")` with public `PHAssetResource.originalFilename` + `PHContentEditingInput.fullSizeImageURL` async helper (`asyncAssetFileURL(for:)`) with sync KVC fallback for iOS 13-15 only; added `filename(for:)` helper. `ios/MediaStorePermissions.swift:5` now returns `{granted,status,limited}` handling `.limited` properly.
- **Version sync** `package.json:3` / `android/build.gradle.kts:7` now single-sourced from `package.json` via runtime read; added `scripts/sync-version.js` and `npm run sync-version`.
- **Docs** `README.md:195` corrected `API 21+` → `API 24+` (Media3 Inspector) and `iOS 16+ async` note; updated architecture diagram to `Media3InspectorExtractor`.
- **Build hygiene** `android/.../utils/MediaStoreMetadataExtractor.kt:12` marked `@Deprecated` (use `MetadataService`); `Media3InspectorExtractor.kt:4` now logs enrichment timeouts/failures via `Log.w`.

## 3.5.0 (2026-09-04)

### New Features

- **Android Media3 Inspector**: Added modern metadata extraction via `androidx.media3:media3-inspector:1.11.0` + `media3-inspector-frame:1.11.0` (`Media3InspectorExtractor`) as primary path for audio/video — replaces `MediaMetadataRetriever`/`MediaExtractor` with `MetadataRetriever` (`retrieveDurationUs`/`retrieveTrackGroups`) + `MediaExtractorCompat`/`FrameExtractor`. HDR-aware thumbnail pipeline (`Presentation` downscale, `setExtractHdrFrames`/`setEnableUltraHdr` on API34) in `MediaStoreModule.kt:536` with fallback to `ContentResolver.loadThumbnail`. `MetadataService.kt:15` now takes `Context` to enable enrichment; `MediaStoreRepository` wired to `MetadataService(context)`. (Fixed: `1.8.0` never published — first `media3-inspector` is `1.9.0-alpha01`; `FrameExtractor` moved to `media3-inspector-frame` at `1.10.0`.)
- **iOS async AVFoundation**: Migrated `MediaStoreRepository.swift:971` to `AVAsyncProperty` (`await asset.load(.duration/.tracks/.naturalSize)`, `track.load(.formatDescriptions/.languageCode/.nominalFrameRate/.preferredTransform)`) behind `@available(iOS 16,*)`. Keeps sync legacy fallback for iOS 13-15. `MediaStoreModule.swift:163` and `getMetadata` now dispatch via `Task` on iOS 16+ to avoid blocking deprecations (`AVAsset-deprecated-symbols`).

### Improvements

- **ExifInterface 1.3.7 → 1.4.2** in `android/build.gradle.kts:69` (Dec 2025 stable, bugfixes).
- **Version alignment**: `package.json:3` and `android/build.gradle.kts:7` bumped to `3.5.0` (`ios/RNMediaStore.podspec` reads from `package.json`).

## 3.4.0 (2026-09-03)

### Improvements

- Audited latest metadata extraction APIs vs current package (no code changes) — documented Media3 Inspector vs Stagefright and iOS async `load(_:)` vs sync `asset.duration` deprecations.

## 3.3.1 (2026-08-25)

### Bug Fixes

- **Fix `npm run prepare` build failure**: Added missing `Spec` declarations for `getMetadata`, `getArtworkUri`, `getArtworkBytes`, `inspectMetadata`, `cancelMetadataExtraction`, `cancelAllMetadataExtraction` in `src/MediaStoreModule.ts:31` — `tsc` now passes (`Spec` now mirrors native `MediaStoreModule.kt` and `MediaStoreModule.swift`)
- **iOS parity**: Implemented deep-metadata bridges in `ios/MediaStoreModule.swift:263` (`getMetadata` with `basic`/`standard`/`full` level filtering, `getArtworkUri`/`getArtworkBytes`, `inspectMetadata`, `cancel*`) so the JS API no longer crashes on iOS
- **JS resilience**: `src/index.ts:237` now unwraps Android's `MetadataResult` wrapper for `getDetailedMetadata`/`getDetailedMetadataByUri` to support both Android (wrapper) and iOS (plain `DetailedMetadata`)
- **Type safety**: `src/metadata.types.ts:12` adds `raw` field + index signature to `DetailedMetadata` so `__tests__/metadata.test.ts` passes with strict `tsc`

### Chores

- Bumped `package.json:4` and `android/build.gradle.kts:7` to `3.3.1` (`ios/RNMediaStore.podspec:7` reads from `package.json`)

## 3.3.0 (2026-08-17)

### New Features

- **Metadata subsystem architecture**: Refactored monolithic `MediaStoreMetadataExtractor` into a dedicated `metadata/` package with separate extractors, normalizer, cache, and queue.
  - `MetadataService` — orchestrator with caching, artwork, and diagnostics
  - `AudioMetadataExtractor` — `MediaMetadataRetriever` id3 tags (title, artist, album, genre, track, disc, year, composer, albumArtist) + `MediaExtractor` format analysis (codec, bitrate, sampleRate, channels, bitsPerSample)
  - `VideoMetadataExtractor` — dimensions, rotation, frameRate, captureFrameRate, frameCount, hasAudio, hasVideo, audioTrack info
  - `ImageMetadataExtractor` + `ExifMetadataExtractor` — full EXIF pipeline with GPS redaction awareness (`location.available` / `location.redacted`)
  - `MetadataNormalizer` — unified schema across all extraction sources
  - `MetadataCache` — deep metadata LRU cache with generation-based staleness detection
  - `MetadataQueue` — bounded concurrent extraction (configurable worker pool) with cancellation support
  - `MetadataValueUtils` — safe parsers for clean/dirty metadata values (parseIntOrNull, parseDateOrNull, normalizeSampleRate, normalizeBitrate, etc.)
  - `MetadataReader` — sealed class abstraction over Map/Cursor/MediaFormat
  - `MetadataErrorCode` — structured error codes (`PERMISSION_DENIED`, `UNSUPPORTED_FORMAT`, `CORRUPTED_FILE`, `MEDIA_REDACTED`, `TIMEOUT`, `CANCELLED`, etc.)
- **Metadata levels**: `getMetadata(uri, { level })` supports `"basic"`, `"standard"`, `"full"`, and `"raw"` extraction depths
- **Metadata diagnostics**: `inspectMetadata(uri)` reveals which extraction sources succeeded and per-field provenance
- **Artwork subsystem**: `getArtworkUri(albumId)` and `getArtworkBytes(albumId)` for structured artwork access
- **Cancellation API**: `cancelMetadataExtraction(jobId)` and `cancelAllMetadataExtraction()` for stopping unnecessary metadata work
- **GPS redaction awareness**: Image metadata distinguishes "no GPS exists" from "GPS redacted by Android" (requires `ACCESS_MEDIA_LOCATION`)
- **Audio identity tags**: Deep metadata now extracts title, artist, album, albumArtist, composer, genre, trackNumber, discNumber, year from embedded id3 tags
- **Metadata architecture document**: `docs/metadata-architecture.md` — full design specification for the metadata subsystem

### Improvements

- `MediaStoreRepository` now delegates to `MetadataService` instead of the monolithic `MediaStoreMetadataExtractor`
- `getDetailedMetadata` and `getDetailedMetadataByUri` now return `MetadataResult` with `status`, `warnings`, and `errorCode`
- TypeScript types updated with `MetadataLevel`, `ExtractionStatus`, `MetadataErrorCode`, `ImageLocation`, `ArtworkMetadata`, `MetadataOptions`, `MetadataInspection`
- Extended `ErrorCode` union with metadata-specific error codes
- Updated README with metadata subsystem architecture, new API methods, and complete type documentation

## 3.2.1 (2026-08-15)

### Bug Fixes

- **Android build fix**: resolved Kotlin compilation failures in `MediaStoreModule.kt` and `MediaStoreMetadataExtractor.kt` (`:compileReleaseKotlin`):
  - Added the missing `CursorUtils` import.
  - Replaced the non-existent `MediaFormat.KEY_BITS_PER_SAMPLE` / `KEY_CAPTURE_FRAMERATE` / `getDouble()` references with the raw format keys `"bits-per-sample"` / `"capture-framerate"` and a type-safe `getNumberAsDouble` helper.
  - Replaced the non-existent `ExifInterface.TAG_ISO` with `TAG_ISO_SPEED_RATINGS`.

## 3.2.0 (2026-08-13)

### New Features

- **Comprehensive deep metadata**: Added `getDetailedMetadata(mediaType, id)` and `getDetailedMetadataByUri(uri)` returning a new `DetailedMetadata` model.
  - Audio/Video: codec (normalized), codec MIME, profile/level, bitrate, sample rate, channels, channel layout, bits-per-sample, frame rate, rotation, color space/standard/transfer (via `MediaExtractor` / `AVAsset` + `CMFormatDescription`).
  - Images: format, dimensions, bit depth, color space, and a full `ExifMetadata` block (make/model, aperture, ISO, focal length, GPS, flash, white balance, scene capture, dates, …) via `ExifInterface` / `CGImageSource`.
  - Documents: format, page count (PDF), word/character/line counts (text), encryption flag, creation/modification dates.
- **Rich catalog columns on bulk queries** (read from the media index, no file I/O): `AudioItem` (`writer`, `isMusic`, `isPodcast`, `isRingtone`, `isAlarm`, `isNotification`, `cdTrackNumber`, `numTracks`), `VideoItem` (`colorStandard`, `colorTransfer`, `videoCodec`, `bucketId`, `bucketDisplayName`, `dateTaken`), `ImageItem` (`bucketId`, `bucketDisplayName`, `description`), `DocumentItem` (`title`, `isFavorite`).

### Bug Fixes

- **Android album artwork** now extracts the embedded picture via `MediaMetadataRetriever.getEmbeddedPicture()` and writes a cached file, fixing silent failures on Android 10+ (scoped storage removed the legacy `albumart` content provider).
- **Android thumbnail URIs** now use `File.toURI()` instead of `Uri.fromFile(...)` to avoid `FileUriExposedException` under StrictMode; pre-Q thumbnail path hardened with `toLongOrNull()`.

## 3.1.2 (2026-08-01)

### Bug Fixes

- **Android permissions compile fix**: Added missing parentheses around `&&` chain in `MediaStorePermissions.kt` — Kotlin `to` infix operator binds tighter than `&&`, causing a `Pair<String, Boolean>` vs `Boolean` type mismatch

## 3.1.1 (2026-08-01)

### Bug Fixes

- **Android compile fixes**: Removed non-portable `SAMPLE_RATE`/`CHANNEL_COUNT` column references from the audio query projection and mapper (`MediaStoreQueryBuilder.kt`, `MediaStoreMapper.kt`)
- **Fixed nullable argument**: `getAlbumArtwork` no longer passes a `String?` into `ArtworkUtils.getAlbumArtworkUri(albumId: String)` (`MediaStoreModule.kt`)

## 3.1.0 (2026-07-30)

### Improvements

- **Strongly typed TurboModule Spec**: `NativeMediaStore.ts` now uses concrete return types (`AudioItem[]`, `Album[]`, `FolderStatistics[]`, `SearchResult`, etc.) instead of `Record<string, any>` — full type safety through the native bridge
- **Removed 17 unnecessary casts** from `index.ts` — the typed Spec eliminated all manual `as Promise<X>` assertions
- **Rebuilt missing Android model classes**: Created `android/.../models/` package (5 files) with properly typed toMap() methods for the RN bridge pattern

### Bug Fixes

- **Fixed `.npmignore`**: Changed `ios` → `ios/Pods` — was excluding all iOS source files from npm publish
- **No Expo traces**: Confirmed zero Expo imports, dependencies, or config in library native code

## 2.0.0 (2026-07-10)

### Breaking Changes

- **iOS Support**: Now works on both Android (MediaStore) and iOS (Photos Framework)
- **Typed Returns**: `getRecent`, `getFavorites`, `getLargestFiles` now return properly typed records instead of raw maps
- **Pagination Applied**: `limit` and `offset` in `PaginationOptions` now actually work (were ignored in v1)
- **Cache Wired**: LRU cache is now integrated into all query functions (was built but unused in v1)

### New Features

- **iOS MediaLibrary**: Full iOS support using `PHAsset` and `Photos.framework`
  - Audio, video, image queries with metadata
  - Album, artist, genre, playlist aggregation
  - Search with `CONTAINS[cd]` matching
  - Thumbnail generation via `PHImageManager`
  - Real-time change observation via `PHPhotoLibraryChangeObserver`
  - Permission handling via `PHPhotoLibrary.requestAuthorization`
- **Thumbnail Generation**: `getVideoThumbnail` and `getImageThumbnail` now return actual thumbnail file URIs
  - Android: Uses `ContentResolver.loadThumbnail()` (API 29+) with fallback to `MediaStore.Thumbnails`
  - iOS: Uses `PHImageManager.requestImage()` with configurable size
- **Duplicate Detection**: `getDuplicates` now groups files by size + MD5 hash
- **Document Statistics**: `getStatistics` now includes document counts and sizes
- **ExifInterface**: Image metadata now reads camera make/model from EXIF data

### Bug Fixes

- **SQL Injection**: Fixed unsafe string interpolation in query filters (now uses `escapeSql()`)
- **Broken Extensions Filter**: Fixed `LIKE '%.' || $quoted` syntax to proper `LIKE '%.ext'`
- **Hardcoded Mapper Values**: Audio `isFavorite` now reads `IS_FAVORITE` column (API 29+)
- **Video/Image Metadata**: `relativePath` now read from cursor instead of hardcoded empty string
- **Image GPS**: `gpsLatitude`/`gpsLongitude` now read from `MediaStore.Images.Media` columns
- **Permissions Request**: `requestPermissions()` now actually prompts the user (was a no-op)
- **Genre/Playlist Queries**: Now respect sort and pagination parameters
- **Video Rotation**: Now reads `ORIENTATION` column instead of hardcoded 0

### Improvements

- **Cache Auto-Invalidation**: Cache automatically invalidates on `onMediaChange` events
- **iOS Observers**: `PHPhotoLibraryChangeObserver` properly maps insert/update/remove events
- **Sort Support**: Genre and playlist queries now support sorting

## 1.0.0 (2025-07-10)

### Initial Release

- Audio queries (`getAudio`) with metadata (artist, album, genre, duration, bitrate, etc.)
- Video queries (`getVideos`) with metadata (resolution, frame rate, rotation, orientation, etc.)
- Image queries (`getImages`) with metadata (EXIF, GPS, orientation, camera info, etc.)
- Document queries (`getDocuments`) with support for PDF, DOC, DOCX, XLS, XLSX, PPT, PPTX, TXT, EPUB, RTF, CSV, JSON, XML, ZIP, RAR, 7Z
- Album, Artist, Genre, Playlist aggregation queries
- Folder aggregation (`getFolders`) with file counts and total sizes
- Full-text search engine with prefix, partial, case-insensitive, multi-keyword, unicode support
- Pagination (limit/offset and cursor-based) on every API
- Real-time change observation via `ContentObserver` (add, remove, modify events)
- Granular permissions for Android 13+ (`READ_MEDIA_AUDIO`, `READ_MEDIA_VIDEO`, `READ_MEDIA_IMAGES`)
- Legacy `READ_EXTERNAL_STORAGE` fallback for Android 12 and below
- LRU in-memory cache with configurable TTL and auto-invalidation
- Duplicate detection using file heuristics
- Media statistics (counts, total size, total duration)
- Favorites support
- React hook `useMediaChangeEvent`
- Structured error codes
- 100% TypeScript types
- Thread-safe background execution on `Dispatchers.IO`
- Android API 21+ support
- Expo Modules API compatibility
