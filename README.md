# @obsidian_north/react-native-mediastore

**Universal high-performance media indexing library for Android and iOS.**

A pure React Native native module that provides fast, production-grade access to media and indexed documents on Android (via MediaStore) and iOS (via Photos Framework, plus the app's Documents folder for documents) — no recursive filesystem scanning of the media library.

<div align="center">

![react-native-mediastore](image.png)

</div>

<div align="center">

| Build | Lint | Type Check | Tests | Release |
|-------|------|------------|-------|---------|
| ✅ | ✅ | ✅ | ✅ | ✅ |

</div>

## Architecture

```
App
 │
 ▼
TypeScript SDK
 │
 ▼
React Native Native Module
 │
 ├── Permission Manager
 ├── Cache Manager (LRU + TTL)
 ├── Search Engine
 ├── Observer (ContentObserver / PHPhotoLibraryChangeObserver)
 ├── Repository
 │
 ├─── Android ──→ MediaStore (SQLite Index) ──→ ContentResolver
 │                                              │
 │                                              ▼
 │                                         Cursor → Mapper → Domain Models → JSON
 │
  │                                         Metadata Subsystem
  │                                         ├── MetadataService (orchestrator + Media3 enrichment)
  │                                         ├── MetadataCache (LRU + generation tracking)
  │                                         ├── MetadataQueue (bounded concurrent extraction)
  │                                         ├── Media3InspectorExtractor (MetadataRetriever + FrameExtractor + MediaExtractorCompat) + Audio/Video legacy fallback
  │                                         ├── ImageMetadataExtractor (ExifInterface 1.4.2 + BitmapFactory)
  │                                         └── MetadataNormalizer (unified schema)
 │
 └─── iOS ─────→ Photos Framework (PHAsset) ──→ PHImageManager / PHAssetFetchRequest
                                                  │
                                                  ▼
                                             PHAsset → Domain Models → JSON
```

### Query Flow

```
getAudio()
 │
 ▼
Permission Check ─── DENIED ──→ PermissionDenied error
 │
 ▼ (granted)
Cache Lookup ─── HIT ──→ Return cached result
 │
 ▼ (miss)
Native Query (ContentResolver / PHAsset)
 │
 ▼
Object Mapping (typed projection / PHAsset properties)
 │
 ▼
JSON Serialization
 │
 ▼
React Native
```

### Thread Model

```
JS Thread ──→ async/await Promise
 │
 ▼
Native Module Thread (coroutine dispatcher / DispatchQueue)
 │
 ▼
IO Dispatcher (Dispatchers.IO) / Background Queue
 │
 ▼
MediaStore / Photos Framework
 │
 ▼
Back to JS (Promise resolved)
```

All queries execute on background dispatchers — the UI thread is never blocked.

### Memory Usage

```
100,000 songs
 │
 ▼
Cursor / PHFetchResult (lazy, not loaded entirely)
 │
 ▼
Stream rows individually
 │
 ▼
Map each row → JSON object
 │
 ▼
Collect results
 │
 ▼
Dispose Cursor / Release PHFetchResult
```

No entire library is loaded into memory. Each row is mapped and collected incrementally, then the cursor is closed in a `use` block.

---

## Features

- **Cross-platform** — Android (MediaStore) and iOS (Photos Framework) with a unified API
- **Blazing fast** — queries the native media database directly, no recursive directory scans
- **All media types** — audio, video, images, and documents (PDF, DOC/DOCX, XLS/XLSX, PPT/PPTX, TXT, EPUB, RTF, CSV, JSON, XML, ZIP, RAR, 7Z). On iOS, documents are the supported files in the app's Documents folder.
- **Rich metadata** — duration, resolution, bitrate, EXIF, GPS, album art, and more
- **Sorted & filtered queries** — sort by name, date, size, duration, artist, etc. Filter by MIME, extension, folder, date range, size range, and more
- **Full-text search** — prefix, partial, case-insensitive, multi-keyword, unicode-aware
- **Pagination** — limit/offset and cursor-based pagination on every API
- **Real-time change observation** — `ContentObserver` (Android) / `PHPhotoLibraryChangeObserver` plus a Documents folder watcher (iOS) fires events when files are added, removed, or modified
- **Permissions-aware** — scoped `READ_MEDIA_*` permissions on Android 13+, `PHPhotoLibrary` authorization on iOS, automatic fallback
- **LRU caching** — optional in-memory cache with configurable TTL, auto-invalidated on changes
- **Fully typed** — complete TypeScript definitions with a strongly typed native module spec (concrete return types, no `any`)
- **Reactive** — React hook `useMediaChangeEvent` for real-time updates
- **Batch queries** — `getLibrary()` returns all media types in one call, batching the four native queries in parallel on both platforms
- **Thumbnail/artwork** — helper methods for album art and video/image thumbnails
- **Comprehensive deep metadata** — `getMetadata()` / `getDetailedMetadata()` / `getDetailedMetadataByUri()` open the file to extract true technical metadata: codec, bitrate, sample rate, channels, color space (audio/video), and full EXIF (aperture, ISO, focal length, GPS, flash, white balance…) for images; best-effort page/word counts for documents
- **Structured metadata extraction** — dedicated audio/video/image extractors with `MediaMetadataRetriever` id3 tag extraction, `MediaExtractor` format analysis, and `ExifInterface` camera/GPS data
- **Metadata levels** — `basic` / `standard` / `full` extraction depth control for performance tuning
- **Metadata caching** — deep metadata LRU cache with generation-based staleness detection
- **Bounded concurrent extraction** — metadata queue with configurable worker pool and cancellation support
- **GPS redaction awareness** — distinguishes "no GPS" from "GPS redacted by Android" for privacy-safe handling
- **Structured metadata errors** — typed `MetadataErrorCode` (`PERMISSION_DENIED`, `UNSUPPORTED_FORMAT`, `CORRUPTED_FILE`, `MEDIA_REDACTED`, etc.)
- **Metadata diagnostics** — `inspectMetadata()` reveals which extraction sources succeeded and per-field provenance
- **Robust album artwork** — Android extracts embedded album art via `MediaMetadataRetriever` (works on Android 10+ scoped storage); iOS uses the album's representative asset
- **Loudness gain** — `getReplayGain()` reads R128 and ReplayGain 1.0 tags; `getPlaybackGainDb()` returns the gain to apply in dB (track or album mode)
- **Folder statistics** — size histograms and per-type breakdowns for folders
- **Incremental indexing** — delta-only refresh tracking added, modified, and removed items
- **Plugin hooks** — extensible metadata system via JS-side plugin registration
- **Improved batch queries** — per-type pagination, selective type fetching, and query timing
- **File system CRUD** — recursive directory scanning, file creation, reading, writing, renaming, moving, copying, deleting, and statistics on Android and iOS
- **MIME type detection** — auto-detect MIME types from file extensions
- **File extension detection** — get file extension from path

---

## Performance Benchmarks

| Library | 50k songs |
|---------|----------:|
| Recursive FS | 14 sec |
| **MediaStore** | **280 ms** |

| Operation | Time |
|-----------|-----:|
| `getAudio` | 120 ms |
| `getVideos` | 90 ms |
| `getImages` | 95 ms |
| `getDocuments` | 70 ms |
| `search` | 25 ms |
| `getStatistics` | 15 ms |

Measurements taken on a Pixel 7 (Android 14) with 50k audio, 2k video, 10k images. Results cached after first query.

---

## Installation

```bash
npm install @obsidian_north/react-native-mediastore
```

> Compatible with Expo development builds — install with `npx expo install @obsidian_north/react-native-mediastore` after running `npx expo prebuild`.

---

## Prerequisites

- React Native 0.76+
- **Android**: API 24+ (Android 7.0) — required for Media3 Inspector (`media3-inspector:1.11.0` + `media3-inspector-frame:1.11.0`); `ExifInterface 1.4.2` also requires 24+
  - Android 13+ (API 33): granular media permissions are requested automatically
  - Android 12 and below: `READ_EXTERNAL_STORAGE` permission is required
- **iOS**: iOS 13.0+ ( Photos Framework ), iOS 16+ uses fast async `AVAsyncProperty` path (`await asset.load(.duration/.tracks)`); iOS 13-15 falls back to sync legacy path

### Permissions Matrix

| Platform | Version | Permission |
|----------|---------|-----------|
| iOS | 13.0+ | `PHPhotoLibrary` (read/write authorization) |
| Android 15 | 35 | `READ_MEDIA_AUDIO`, `READ_MEDIA_VIDEO`, `READ_MEDIA_IMAGES` |
| Android 14 | 34 | `READ_MEDIA_AUDIO`, `READ_MEDIA_VIDEO`, `READ_MEDIA_IMAGES` |
| Android 13 | 33 | `READ_MEDIA_AUDIO`, `READ_MEDIA_VIDEO`, `READ_MEDIA_IMAGES` |
| Android 12 | 32 | `READ_EXTERNAL_STORAGE` |
| Android 11 | 30–31 | `READ_EXTERNAL_STORAGE` |
| Android 10 | 29 | `READ_EXTERNAL_STORAGE` |
| Android 7–9 | 24–28 | `READ_EXTERNAL_STORAGE` |

Call `requestPermissions()` before querying media on first launch.

On Android 10+ (API 29+), unredacted GPS EXIF needs `ACCESS_MEDIA_LOCATION`. Add it to your app manifest and request it at runtime if you need photo GPS values. Without it, metadata reports `MEDIA_REDACTED`.

### iOS Info.plist

Add `NSPhotoLibraryUsageDescription` to your app's `Info.plist`. iOS needs this text when it asks the user for photo library access. For example:

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>This app needs access to your photo library to find your media.</string>
```

To show the app's Documents folder in the Files app (so users can add documents and playlists), also add:

```xml
<key>UIFileSharingEnabled</key>
<true/>
<key>LSSupportsOpeningDocumentsInPlace</key>
<true/>
```

### Compatibility Matrix

| React Native | AGP | Kotlin | Gradle | Status |
|-------------|-----|--------|--------|--------|
| 0.76 | 8.7 | 2.0.21 | 8.11 | ✅ |
| 0.85 | 9.0 | 2.1.20 | 9.3 | ✅ |

---

## Comparison

| Feature | **react-native-mediastore** | expo-file-system | react-native-fs |
|---------|:---------------------------:|:----------------:|:----------------:|
| Android | ✅ | ✅ | ✅ |
| iOS | ✅ | ✅ | ✅ |
| Audio (music) | ✅ | ❌ | ⚠️ |
| Video | ✅ | ❌ | ⚠️ |
| Images | ✅ | ❌ | ⚠️ |
| Documents | ✅ (iOS: app Documents folder) | ❌ | ⚠️ |
| Rich metadata | ✅ | ❌ | ❌ |
| Album art | ✅ | ❌ | ❌ |
| EXIF/GPS | ✅ | ❌ | ❌ |
| Full-text search | ✅ | ❌ | ❌ |
| Watch changes | ✅ | ❌ | ❌ |
| Pagination | ✅ | ❌ | ❌ |
| Sorting | ✅ | ❌ | ❌ |
| Filters | ✅ | ❌ | ❌ |
| Batch query | ✅ | ❌ | ❌ |
| Duplicate detection | ✅ | ❌ | ❌ |
| Statistics | ✅ | ❌ | ❌ |
| Favorites | ✅ | ❌ | ❌ |
| Folder histograms | ✅ | ❌ | ❌ |
| Incremental indexing | ✅ | ❌ | ❌ |
| Plugin metadata | ✅ | ❌ | ❌ |

⚠️ = partial support (no metadata, no filtering)

---

## Quick Start

```typescript
import { getAudio, getImages, useMediaChangeEvent } from "@obsidian_north/react-native-mediastore";

// Fetch all audio tracks
const songs = await getAudio(
  { field: "dateAdded", order: "desc" },
  { minDuration: 30_000 }
);

// Fetch recent images with pagination
const photos = await getImages(
  { field: "dateAdded", order: "desc" },
  null,
  { limit: 20, offset: 0 }
);

// Batch query — audio, video, images, documents in one call
const library = await getLibrary(
  { field: "dateAdded", order: "desc" }
);

// Fetch album artwork
const artworkUri = await getAlbumArtwork(albumId);

// Listen for MediaStore changes
function MediaWatcher() {
  const event = useMediaChangeEvent((e) => {
    switch (e.type) {
      case "added":
        console.log(`New ${e.mediaType}: ${e.uri}`);
        break;
      case "removed":
        console.log(`${e.mediaType} removed: ${e.itemId}`);
        break;
      case "modified":
        console.log(`${e.mediaType} modified: ${e.itemId}`);
        break;
    }
  });
  return null;
}
```

---

## API Reference

### Media Queries

| Function | Returns | Description |
|----------|---------|-------------|
| `getAudio(sort?, filter?, pagination?)` | `AudioItem[]` | Fetch audio tracks |
| `getVideos(sort?, filter?, pagination?)` | `VideoItem[]` | Fetch video files |
| `getImages(sort?, filter?, pagination?)` | `ImageItem[]` | Fetch images |
| `getDocuments(sort?, filter?, pagination?)` | `DocumentItem[]` | Fetch documents. Android: MediaStore. iOS: supported files in the app's Documents folder (available in the Files app when Info.plist enables file sharing) |
| `getAlbums(sort?, filter?, pagination?)` | `Album[]` | Fetch audio albums |
| `getArtists(sort?, pagination?)` | `Artist[]` | Fetch artists |
| `getGenres(sort?, pagination?)` | `Genre[]` | Fetch genres |
| `getPlaylists(sort?, pagination?)` | `Playlist[]` | Fetch playlists. Android: MediaStore playlists. iOS: `.m3u`, `.m3u8`, and `.pls` files in the app's Documents folder |
| `getFolders(sort?, filter?, pagination?)` | `Folder[]` | Aggregate files by folder. Android: all indexed files. iOS: the app's Documents files, including the root folder (`path: "/"`) |

### Search & Lookup

| Function | Returns | Description |
|----------|---------|-------------|
| `search(options)` | `SearchResult` | Full-text search across media types (audio, video, images, documents) |
| `getById(mediaType, id)` | `AudioItem \| VideoItem \| ImageItem \| DocumentItem \| null` | Lookup by ID (`MediaStore` ID on Android; `PHAsset` local identifier or document path on iOS) |
| `getByUri(uri)` | `AudioItem \| VideoItem \| ImageItem \| DocumentItem \| null` | Lookup by URI. Android: content URI. iOS: `PHAsset` local identifier, item `uri` file name, or a document path/name or `file://` URI |

### Utility Queries

| Function | Returns | Description |
|----------|---------|-------------|
| `getRecent(mediaType?, limit?)` | `(AudioItem \| VideoItem \| ImageItem \| DocumentItem)[]` | Most recently added items |
| `getFavorites(mediaType?, sort?, pagination?)` | `(AudioItem \| VideoItem \| ImageItem \| DocumentItem)[]` | Starred/favorited items (Android 11+; on iOS, Photos favorites only — Documents have no favorite flag) |
| `getLargestFiles(mediaType?, limit?)` | `(AudioItem \| VideoItem \| ImageItem \| DocumentItem)[]` | Largest files by size |
| `getDuplicates(mediaType?)` | `DuplicateItem[]` | Detect duplicate files by size and MD5 hash (Android and iOS; audio, video, images) |
| `getStatistics()` | `MediaStoreStatistics` | Aggregate counts and sizes |
| `getLibrary(sort?, filter?, pagination?)` | `LibraryResult` | Audio, video, images, docs in one call (batched in JS) |
| `getLibraryQuery(options?)` | `LibraryQueryResult` | Improved batch query with per-type pagination and statistics (totals cover the returned items) |
| `getFolderStatistics(folderPath?)` | `FolderStatistics[]` | Size histograms and type breakdowns per folder |
| `refreshIncremental(lastTimestamp?)` | `IncrementalChanges` | Delta-only refresh since timestamp: counts plus `addedItems`, `modifiedItems`, and `removedIds` |
| `getLastRefreshTimestamp()` | `number` | Get last refresh timestamp |

### Plugin System

| Function | Returns | Description |
|----------|---------|-------------|
| `registerPlugin(plugin)` | `void` | Register a metadata extractor plugin |
| `unregisterPlugin(pluginId)` | `boolean` | Remove a plugin by ID |
| `getRegisteredPlugins()` | `MetadataPlugin[]` | List all registered plugins |

### Detailed Metadata

`DetailedMetadata` performs **deep, on-demand extraction** — it opens the file (Android: `MediaExtractor` / `ExifInterface`; iOS: `AVAsset` / `CGImageSource`) to read true technical and capture metadata that is not available from the media index. Use it per-item (e.g. when a user opens a detail screen); do **not** call it inside bulk loops, as each call does file I/O.

| Function | Returns | Description |
|----------|---------|-------------|
| `getMetadata(uri, options?)` | `MetadataResult` | Deep metadata with level control (`basic`/`standard`/`full`/`raw`) |
| `getDetailedMetadata(mediaType, id)` | `DetailedMetadata \| null` | Deep metadata for a media item by type + database ID |
| `getDetailedMetadataByUri(uri)` | `DetailedMetadata \| null` | Deep metadata for a media item by content URI or file path |
| `inspectMetadata(uri)` | `MetadataInspectionResult` | Diagnostics: sources used, per-field provenance, warnings |

```typescript
import { getMetadata, getDetailedMetadata } from "@obsidian_north/react-native-mediastore";

// Fast basic metadata (no file I/O for indexed fields)
const basic = await getMetadata(uri, { level: "basic" });

// Full deep extraction
const meta = await getMetadata(uri, { level: "full" });
console.log(meta.metadata?.audio?.codec);        // "flac"
console.log(meta.metadata?.audio?.sampleRate);   // 96000
console.log(meta.metadata?.audio?.bitsPerSample); // 24
console.log(meta.metadata?.image?.exif?.iso);    // 400

// Inspect which sources contributed data
const inspection = await inspectMetadata(uri);
console.log(inspection.sources.mediaStore);           // true
console.log(inspection.sources.mediaMetadataRetriever); // true
console.log(inspection.fields.sampleRate.source);    // "retriever"
```

`getDetailedMetadata()` and `getDetailedMetadataByUri()` return the `DetailedMetadata` object directly, or `null` when the item is not found. `getMetadata()` returns a `MetadataResult` wrapper that includes:

```typescript
{
  metadata: DetailedMetadata;   // The extracted metadata
  status: "complete" | "partial" | "failed" | "cancelled";
  warnings: string[];           // Non-fatal extraction warnings
  errorCode: MetadataErrorCode | null;  // Structured error if failed
}
```

Bulk queries (`getAudio`, `getVideos`, …) are also enriched with **cheap catalog columns** (read from the media index, no file I/O). New optional fields:

- `AudioItem`: `writer`, `isMusic`, `isPodcast`, `isRingtone`, `isAlarm`, `isNotification`, `cdTrackNumber`, `numTracks`
- `VideoItem`: `colorStandard`, `colorTransfer`, `videoCodec`, `bucketId`, `bucketDisplayName`, `dateTaken`
- `ImageItem`: `bucketId`, `bucketDisplayName`, `description`
- `DocumentItem`: `title`, `isFavorite`

### DetailedMetadata Types

```typescript
interface DetailedMetadata {
  mediaType: "audio" | "video" | "image" | "document";
  mimeType: string;
  fileSize: number;
  containerFormat?: string;     // "mp4", "mkv", "mp3" ...
  durationMs?: number;          // audio/video
  audio?: AudioFormatMetadata;
  video?: VideoFormatMetadata;
  image?: ImageFormatMetadata;
  document?: DocumentFormatMetadata;
  artwork?: { available: boolean; uri?: string };
}

interface AudioFormatMetadata {
  // Technical
  codec?: string; codecMime?: string; codecProfile?: string;
  bitrate?: number; sampleRate?: number; channels?: number;
  channelLayout?: string; bitsPerSample?: number; durationMs?: number; language?: string;
  // Identity (from MediaMetadataRetriever)
  title?: string; artist?: string; album?: string; albumArtist?: string;
  composer?: string; genre?: string; author?: string; writer?: string;
  trackNumber?: number; totalTracks?: number; discNumber?: number;
  totalDiscs?: number; year?: number;
}

interface VideoFormatMetadata {
  codec?: string; codecMime?: string; profile?: string; level?: string;
  bitrate?: number; width?: number; height?: number; frameRate?: number;
  rotation?: number; captureFrameRate?: number; frameCount?: number;
  colorSpace?: string; colorStandard?: string;
  colorTransfer?: string; colorRange?: string;
  hasBFrames?: boolean; durationMs?: number; language?: string;
  audioTrack?: { codecMime?: string; channels?: number; sampleRate?: number };
}

interface ImageFormatMetadata {
  format?: string; width?: number; height?: number;
  bitsPerSample?: number; colorSpace?: string; exif?: ExifMetadata;
  location?: { latitude: number | null; longitude: number | null;
    available: boolean; redacted: boolean };
}

interface ExifMetadata {
  make?: string; model?: string; software?: string; lensMake?: string; lensModel?: string;
  imageDescription?: string; artist?: string; copyright?: string;
  dateTimeOriginal?: number; dateTimeDigitized?: number; dateTime?: number;
  orientation?: number;
  aperture?: number; iso?: number; shutterSpeed?: number; exposureTime?: number;
  exposureProgram?: string; exposureBias?: number; meteringMode?: string;
  flash?: boolean; flashMode?: string; whiteBalance?: string;
  focalLength?: number; focalLength35mm?: number; sceneCaptureType?: string;
  contrast?: string; saturation?: string; sharpness?: string; digitalZoomRatio?: number;
  compressedBitsPerPixel?: number; gpsLatitude?: number; gpsLongitude?: number;
  gpsAltitude?: number; gpsTimestamp?: number; gpsProcessingMethod?: string;
  colorSpace?: string; pixelXDimension?: number; pixelYDimension?: number;
}

interface DocumentFormatMetadata {
  format?: string; pageCount?: number; wordCount?: number;
  characterCount?: number; lineCount?: number; title?: string;
  author?: string; creator?: string; producer?: string; subject?: string;
  keywords?: string[]; language?: string; isEncrypted?: boolean;
  creationDate?: number; modificationDate?: number;
}

type MetadataLevel = "basic" | "standard" | "full" | "raw";
type ExtractionStatus = "complete" | "partial" | "failed" | "cancelled";
type MetadataErrorCode = "PERMISSION_DENIED" | "FILE_NOT_FOUND" | "URI_UNAVAILABLE"
  | "UNSUPPORTED_FORMAT" | "CORRUPTED_FILE" | "EXTRACTION_FAILED"
  | "METADATA_UNAVAILABLE" | "API_NOT_SUPPORTED" | "MEDIA_REDACTED"
  | "TIMEOUT" | "CANCELLED" | "UNKNOWN_ERROR";

interface MetadataResult {
  metadata: DetailedMetadata;
  status: ExtractionStatus;
  warnings: string[];
  errorCode: MetadataErrorCode | null;
}

interface MetadataInspectionResult {
  uri: string;
  sources: { mediaStore: boolean; mediaMetadataRetriever: boolean; exif: boolean };
  fields: Record<string, { value: unknown; source: string }>;
  warnings: string[];
  status: ExtractionStatus;
}
```

### Artwork & Thumbnails

| Function | Returns | Description |
|----------|---------|-------------|
| `getAlbumArtwork(albumId)` | `string \| null` | Album art content URI |
| `getArtworkUri(albumId)` | `ArtworkUriResult` | Album artwork content URI via metadata service |
| `getArtworkBytes(albumId)` | `ArtworkBytesResult` | Album artwork as cached file with size |
| `getVideoThumbnail(videoId, width?, height?)` | `string \| null` | Video poster frame: writes a JPEG to the app cache and returns its `file://` URI (takes a media ID, not a path) |
| `getImageThumbnail(imageId, width?, height?)` | `string \| null` | Image thumbnail: writes a JPEG to the app cache and returns its `file://` URI (takes a media ID, not a path) |

### Loudness Gain

| Function | Returns | Description |
|----------|---------|-------------|
| `getReplayGain(uri)` | `ReplayGain \| null` | Read R128 / ReplayGain tags. Returns `null` when the file cannot be read or has no gain tags |
| `getPlaybackGainDb(uri, mode?, preampDb?)` | `number` | Gain to apply in dB. `mode` is `"track"` (default), `"album"`, or `"off"`. `preampDb` defaults to `0` |
| `resolveReplayGainDb(replayGain, mode?, preampDb?)` | `number` | Resolve a saved `ReplayGain` value without another native call |

`ReplayGain` fields: `trackGain`, `albumGain`, `trackPeak`, `albumPeak` (all `number | null`), and `source` (`"r128" | "replaygain" | null`). R128 wins over ReplayGain 1.0 when both exist. In `"album"` mode, the album gain is used first, then the track gain. `"off"` returns `preampDb`.

```typescript
import { getReplayGain, getPlaybackGainDb } from "@obsidian_north/react-native-mediastore";

const tags = await getReplayGain(song.uri);          // { trackGain, albumGain, trackPeak, albumPeak, source }
const gainDb = await getPlaybackGainDb(song.uri, "album", 1.5);
```

The Android reader scans the file head and tail for gain tags. The iOS reader scans the file head and tail only when the app can read the file as bytes (Documents files or exported asset URLs). Both return `null` or a 0 dB result when no tags are found.

### System

| Function | Returns | Description |
|----------|---------|-------------|
| `refresh()` | `void` | Invalidate all caches |
| `checkPermissions()` | `PermissionStatus` | Check current permission state |
| `requestPermissions()` | `PermissionStatus` | Request media permissions |
| `useMediaChangeEvent(callback?)` | `MediaChangeEvent \| null` | React hook for change events |
| `cancelMetadataExtraction(jobIdOrUri)` | `boolean` | Cancel an in-flight metadata extraction (accepts a job id or the URI being read) |
| `cancelAllMetadataExtraction()` | `boolean` | Cancel all in-flight metadata extractions |

On both platforms, `getMetadata()` / `getDetailedMetadata*()` / `inspectMetadata()` register a job while they run. You can pass the URI you passed to those methods to `cancelMetadataExtraction()`; the returned boolean reports whether a job was cancelled. A cancelled call resolves with status `cancelled` and error code `CANCELLED`.

---

## Migrating to 4.0

### Removed APIs

These functions are removed from the public API in 4.0:

- `getAudioMetadata`, `getAudioMetadataBatch`
- `extractArtwork`, `saveArtwork`
- `getCapabilities`

These types and helpers are also removed:

- Types: `MediaStoreAudioMetadata`, `MediaStoreArtwork`, `MediaStoreReplayGain`, `MediaStoreCapabilities`, `ArtworkSaveOptions`, `ArtworkSaveFormat`
- Helpers: `DEFAULT_ARTWORK_SAVE_OPTIONS`, `r128RawToDb`, `parseReplayGainDb`, `parseReplayGainPeak`, `parseGainTagsFromHead`

Use `getMetadata()`, `getDetailedMetadata()`, `getDetailedMetadataByUri()`, or `inspectMetadata()` for metadata.

Loudness gain stays available as a small separate API: `getReplayGain()`, `getPlaybackGainDb()`, `resolveReplayGainDb()`, and the `ReplayGain`, `ReplayGainMode`, `ReplayGainSource` types.

The native methods stay in the package for a future release. See `ROADMAP.md` for the future implementation plan.

---

## Error Codes

Every thrown error has a structured `MediaStoreError` with a typed `code`:

| Code | Meaning |
|------|---------|
| `PERMISSION_DENIED` | Required media permissions not granted |
| `QUERY_FAILED` | MediaStore / Photos query failed (database error) |
| `INVALID_ARGUMENTS` | Invalid sort field, MIME type, or filter option |
| `INVALID_SORT_FIELD` | The requested sort field is not valid for this media type |
| `INVALID_MIME_TYPE` | The MIME type filter does not match any known type |
| `UNSUPPORTED_ANDROID_VERSION` | Android version below minimum SDK (21) |
| `FILE_UNAVAILABLE` | File not found or inaccessible |
| `CURSOR_CLOSED` | Cursor was closed before iteration completed |
| `CACHE_FAILURE` | Cache operation failed |
| `FILE_NOT_FOUND` | File does not exist at the given path |
| `URI_UNAVAILABLE` | Content URI could not be queried |
| `UNSUPPORTED_FORMAT` | Media format not supported for deep extraction |
| `CORRUPTED_FILE` | File is corrupted or unreadable |
| `EXTRACTION_FAILED` | Metadata extraction failed (generic) |
| `METADATA_UNAVAILABLE` | Requested metadata not available for this file |
| `API_NOT_SUPPORTED` | Required API not available on this Android version |
| `MEDIA_REDACTED` | Metadata redacted by Android (e.g. GPS requires ACCESS_MEDIA_LOCATION) |
| `TIMEOUT` | Metadata extraction timed out |
| `CANCELLED` | Metadata extraction was cancelled |
| `UNKNOWN_ERROR` | Unexpected error |

```typescript
try {
  const songs = await getAudio();
} catch (error) {
  if (error.code === "PERMISSION_DENIED") {
    // Handle permission flow
  }
}
```

---

## Event System

The module uses Android's `ContentObserver` and iOS's `PHPhotoLibraryChangeObserver` to monitor media changes and emit events to JavaScript.

### Events

| Event | Payload | Description |
|-------|---------|-------------|
| `onMediaChange` | `{ type: "added" \| "removed" \| "modified", mediaType, itemId, uri }` | Media file indexed, deleted, or modified |

### React Hook

```typescript
import { useMediaChangeEvent } from "@obsidian_north/react-native-mediastore";

function MyComponent() {
  const lastEvent = useMediaChangeEvent((event) => {
    // React to every change
  });

  return <Text>Last change: {lastEvent?.type}</Text>;
}
```

---

## Platform Support

### Android

`getFolders()` aggregates files into folders by their `relativePath`.

```typescript
interface Folder {
  id: string;
  name: string;        // Display name (last segment)
  path: string;        // Full relative path
  fileCount: number;   // Total files in folder
  totalSize: number;   // Cumulative size in bytes
}
```

- **Grouping**: Files are grouped by `relativePath` (e.g. `Music/Artist/Album`)
- **Counts**: `fileCount` is the number of files in that folder
- **Sorting**: Supports sort fields like `name`, `dateAdded`, `dateModified`, `fileSize`
- **Filtering**: Supports `mimeTypes`, `extensions`, `folder` (deep path prefix), `minSize`/`maxSize`
- **Statistics**: Use `getFolderStatistics()` for size histograms and per-type breakdowns per folder
- **File helpers**: `getPathByUri()` resolves media URIs to file paths. The file-system helpers use `java.io.File` and work on paths the app can access (app folders, or shared storage with permission)

### iOS

iOS uses Apple's Photos Framework (`PHAsset`) for media indexing:

- **Audio, video, image** queries with metadata via `PHAsset` properties. Audio tags (title, artist, album, genre, track/disc number, year, composer, bitrate, sample rate, channels) are read from the file when a URL is available.
- **Favorites** (`getFavorites()`) returns Photos assets marked as favorite. Documents files in the app's Documents folder have no favorite flag, so they are not included on iOS.
- **Album, artist, genre** aggregation via `PHAssetCollection` + audio tags.
- **Playlists** (`getPlaylists()`) read `.m3u`, `.m3u8`, and `.pls` files from the app's Documents folder. `songCount` and `duration` count only entries that resolve to files in the app sandbox. Duration uses `#EXTINF:` (M3U) or `LengthN=` (PLS) when present; otherwise it reads the track file with `AVURLAsset`.
- **Search** matches title, file name, and display name (case/diacritic-insensitive). It covers audio, video, images, and documents. `sort`, `filter`, and `pagination` options are applied on iOS.
- **Filters and sorting** apply to `getAudio`, `getVideos`, `getImages`, `getDocuments`, `getFolders`, and `search` on iOS. Supported filters: `mimeTypes`, `extensions`, `folder`, `album`, `artist`, `minDuration`/`maxDuration`, `minSize`/`maxSize`, `minResolution`/`maxResolution`, `startDate`/`endDate`, `favoritesOnly`.
- **Thumbnail generation** via `PHImageManager.requestImage()`: writes a JPEG to the temp folder and returns its `file://` URI
- **Real-time changes** via `PHPhotoLibraryChangeObserver` for Photos media. The app's Documents folder is watched with `DispatchSource` file-system events on the root, its subfolders, and supported document files. Changes emit `onMediaChange` events with `mediaType: "document"` without polling. A rescan also runs when the app enters the foreground.
- **Background work and caching**: iOS bridge methods run on a background queue. The Documents scan is cached and refreshed on file operations, `refresh()`, and watcher changes. Audio tag metadata is cached per asset until the asset is modified.
- **Documents** come from the app's Documents folder (subfolders included). The supported extensions are the same as on Android: PDF, DOC/DOCX, XLS/XLSX, PPT/PPTX, TXT, EPUB, RTF, CSV, JSON, XML, MD, HTML, ODT/ODS/ODP/ODG, TAR, GZ, BZ2, XZ, ZST, PAGES, NUMBERS, KEY, ZIP, RAR, 7Z. iOS has no system-wide document index, so files outside the app's Documents folder are not returned. Set `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` in `Info.plist` to make this folder visible in the Files app.
- **Folders** group the app's Documents files by `relativePath`, with the same `Folder` shape as Android. Files in the Documents root use `path: "/"` and `name: "Documents"`. Photos media has no filesystem folders, so Photos items do not appear in `getFolders()` on iOS.
- **Folder statistics** (`getFolderStatistics()`) group the app's Documents files into folders with the same histogram and media type breakdown shape as Android. The root folder uses `path: "/"`. Pass `folderPath: "/"` to get only root files.
- **`relativePath`** is `""` on iOS media items. For iOS documents it is the subfolder path inside the app's Documents folder (for example, `"Reports/"`), or `""` for files in the root.
- **Item `uri`** on iOS media items is the original file name, not a playable path. `getByUri()` accepts a `PHAsset` local identifier or the item's `uri` file name (case-insensitive) for media items. iOS document `uri` is a `file://` URL.
- **Document lookup**: `getById("document", id)` and `getByUri(uri)` accept the document path, a `file://` URI, a path relative to the app's Documents folder, or a file name. `getDetailedMetadata("document", id)` accepts the same values.
- **Incremental refresh** (`refreshIncremental()`): returns `added`, `modified`, `removed`, and `timestamp` counts, plus `addedItems`, `modifiedItems`, and `removedIds`. It covers Photos media and the app's Documents folder. `removedIds` lists tracked Photos assets and Documents files that are gone.
- **Duplicates** (`getDuplicates()`): groups audio, video, and image files by size and compares MD5 hashes. Media items whose file URL cannot be resolved are skipped. Documents are not included (same as Android).

---

## Advanced Search

```typescript
import { search } from "@obsidian_north/react-native-mediastore";

const result = await search({
  query: "beatles",
  types: ["audio", "video"],
  filter: {
    artist: "Queen",
    album: "Greatest Hits",
    mimeTypes: ["audio/*"],
    minDuration: 60_000,
  },
  sort: { field: "name", order: "asc" },
  pagination: { limit: 50, cursor: "..." },
});

console.log(`${result.totalCount} results`);
```

---

## Caching

```
Request
 │
 ▼
Cache Lookup ─── HIT (within TTL) ──→ Return cached
 │
 ▼ (miss)
MediaStore Query
 │
 ▼
Store in Cache (LRU eviction)
 │
 ▼
Return result
 │
 ▼ (on change)
Observer fires cacheInvalidated
 │
 ▼
Cache cleared → next query goes to native DB
```

- **TTL**: Configurable time-to-live per query (default: 30s)
- **Eviction**: LRU-based when cache reaches max entries (100)
- **Invalidation**: Automatic on media change events
- **Refresh**: Call `refresh()` to manually clear all caches

---

## Code Examples

### Music Player Library

```typescript
import { getAudio, getAlbums, getArtists, getAlbumArtwork } from "@obsidian_north/react-native-mediastore";

async function loadLibrary() {
  const [songs, albums, artists] = await Promise.all([
    getAudio({ field: "artist", order: "asc" }),
    getAlbums(),
    getArtists(),
  ]);

  const albumArt = albums.reduce((map, album) => {
    map[album.id] = getAlbumArtwork(album.id);
    return map;
  }, {} as Record<string, Promise<string | null>>);

  return { songs, albums, artists, albumArt };
}
```

### Gallery with Thumbnails

```typescript
import { getImages, getImageThumbnail } from "@obsidian_north/react-native-mediastore";

async function loadGallery() {
  const images = await getImages(
    { field: "dateAdded", order: "desc" },
    null,
    { limit: 100 }
  );

  return images.map((img) => ({
    id: img.id,
    uri: img.uri,
    thumbnail: getImageThumbnail(img.id, 320, 320),
    width: img.width,
    height: img.height,
  }));
}
```

### File Manager File List

```typescript
import { getDocuments, getFolders } from "@obsidian_north/react-native-mediastore";

async function loadFileManager(folder?: string) {
  const [files, folders] = await Promise.all([
    getDocuments(null, { folder }),
    getFolders(null, { folder }),
  ]);
  return { files, folders };
}
```

### Search Screen

```typescript
import { search, SearchResult } from "@obsidian_north/react-native-mediastore";
import { useState, useCallback } from "react";

function useSearch() {
  const [results, setResults] = useState<SearchResult | null>(null);
  const [loading, setLoading] = useState(false);

  const query = useCallback(async (text: string) => {
    setLoading(true);
    const res = await search({ query: text, types: ["audio", "video", "image", "document"] });
    setResults(res);
    setLoading(false);
  }, []);

  return { results, loading, query };
}
```

### Infinite Scroll (Cursor-based)

```typescript
import { getAudio } from "@obsidian_north/react-native-mediastore";
import { useState, useCallback } from "react";

const PAGE_SIZE = 30;

function useInfiniteScroll() {
  const [songs, setSongs] = useState<any[]>([]);
  const [cursor, setCursor] = useState<string | undefined>();

  const loadMore = useCallback(async () => {
    const page = await getAudio(
      { field: "name", order: "asc" },
      null,
      { limit: PAGE_SIZE, cursor }
    );
    setSongs(prev => [...prev, ...page]);
  }, [cursor]);

  return { songs, loadMore };
}
```

### Pagination (Offset-based)

```typescript
import { getVideos } from "@obsidian_north/react-native-mediastore";

async function getPage(page: number, pageSize: number = 20) {
  return getVideos(
    { field: "dateAdded", order: "desc" },
    null,
    { limit: pageSize, offset: page * pageSize }
  );
}
```

### Album Browser

```typescript
import { getAlbums, getAudio, getAlbumArtwork } from "@obsidian_north/react-native-mediastore";

async function loadAlbumBrowser() {
  const albums = await getAlbums({ field: "year", order: "desc" });

  const albumDetails = await Promise.all(
    albums.map(async (album) => ({
      ...album,
      songs: await getAudio(null, { album: album.title }),
      artwork: await getAlbumArtwork(album.id),
    }))
  );

  return albumDetails;
}
```

### Playlist Browser

```typescript
import { getPlaylists, getAudio } from "@obsidian_north/react-native-mediastore";

async function loadPlaylistSongs(playlistId: string) {
  return getAudio(null, { playlistId });
}
```

### Reactive Auto-refresh

```typescript
import { getAudio, useMediaChangeEvent } from "@obsidian_north/react-native-mediastore";
import { useState, useEffect } from "react";

function useReactiveAudio() {
  const [songs, setSongs] = useState<any[]>([]);
  const refresh = async () => { setSongs(await getAudio()); };
  useEffect(() => { refresh(); }, []);
  useMediaChangeEvent(refresh);
  return songs;
}
```

### Folder Statistics

```typescript
import { getFolderStatistics } from "@obsidian_north/react-native-mediastore";

async function analyzeStorage() {
  const folders = await getFolderStatistics();

  for (const folder of folders) {
    console.log(`${folder.path}: ${folder.fileCount} files, ${folder.totalSize} bytes`);
    console.log(`  <1MB: ${folder.histogram.lessThan1MB}`);
    console.log(`  1-10MB: ${folder.histogram.from1to10MB}`);
    console.log(`  10-100MB: ${folder.histogram.from10to100MB}`);
    console.log(`  Avg size: ${folder.averageFileSize} bytes`);
    console.log(`  Audio: ${folder.mediaTypeBreakdown.audio}, Video: ${folder.mediaTypeBreakdown.video}`);
  }
}
```

### Incremental Indexing

```typescript
import { refreshIncremental, getLastRefreshTimestamp } from "@obsidian_north/react-native-mediastore";

async function syncLibrary() {
  const lastSync = await getLastRefreshTimestamp();
  const changes = await refreshIncremental(lastSync);

  console.log(`${changes.added} new items`);
  console.log(`${changes.modified} modified items`);
  console.log(`${changes.removed} removed items`);
}
```

On both platforms, `refreshIncremental()` returns `addedItems` and `modifiedItems` (full item objects) and `removedIds` (item IDs), plus the matching counts. On iOS it covers Photos media and the app's Documents folder. Removed items cannot be mapped after deletion, so they are reported as IDs only.

### Plugin System

```typescript
import { registerPlugin, getAudio, unregisterPlugin } from "@obsidian_north/react-native-mediastore";

// Register a plugin that adds star ratings based on duration
registerPlugin({
  id: "duration-rating",
  name: "Duration Rating",
  version: "1.0.0",
  extract: (item) => {
    if ("duration" in item) {
      const duration = (item as any).duration;
      const rating = duration > 300000 ? "long" : duration > 60000 ? "medium" : "short";
      return { durationRating: rating };
    }
    return {};
  },
});

// All queries now include plugin metadata
const songs = await getAudio();
// songs[0].customMetadata?.durationRating === "long" | "medium" | "short"

unregisterPlugin("duration-rating");
```

### Improved Batch Query

```typescript
import { getLibraryQuery } from "@obsidian_north/react-native-mediastore";

async function loadLibrary() {
  const result = await getLibraryQuery({
    types: ["audio", "video"],
    typePagination: {
      audio: { limit: 100, offset: 0 },
      video: { limit: 20, offset: 0 },
    },
    includeStatistics: true,
  });

  console.log(`Total: ${result.totalCount} items (${result.totalSize} bytes)`);
  console.log(`Query time: ${result.queryTime}ms`);
  console.log(`Audio: ${result.perTypeStatistics?.audio.count} items`);
  console.log(`Video: ${result.perTypeStatistics?.video.count} items`);
}
```

---

## Types

### AudioItem

```typescript
interface AudioItem {
  id: string; uri: string; title: string;
  artist: string; album: string; albumId: string;
  genre: string | null; duration: number; size: number;
  trackNumber: number; discNumber: number; year: number;
  dateAdded: number; dateModified: number;
  composer: string | null; lyrics: string | null;
  albumArtist: string | null; isFavorite: boolean;
  playCount: number; lastPlayed: number; bookmark: number;
  bitrate: number | null; sampleRate: number | null;
  channels: number | null; encoding: string | null;
  mimeType: string; fileExtension: string; relativePath: string;
  displayName: string; contentUri: string;
  // Optional catalog columns (Android).
  writer?: string | null; isMusic?: boolean; isPodcast?: boolean;
  isRingtone?: boolean; isAlarm?: boolean; isNotification?: boolean;
  cdTrackNumber?: number | null; numTracks?: number | null;
  customMetadata?: Record<string, unknown>;
}
```

### VideoItem

```typescript
interface VideoItem {
  id: string; uri: string; title: string; duration: number;
  width: number; height: number; frameRate: number | null;
  rotation: number; size: number; mimeType: string;
  relativePath: string; displayName: string; dateAdded: number;
  dateModified: number; resolution: string; orientation: number;
  colorStandard?: string | null; colorTransfer?: string | null;
  videoCodec?: string | null; bucketId?: string | null;
  bucketDisplayName?: string | null; dateTaken?: number | null;
  customMetadata?: Record<string, unknown>;
}
```

### ImageItem

```typescript
interface ImageItem {
  id: string; uri: string; title: string; width: number;
  height: number; orientation: number; cameraMake: string | null;
  cameraModel: string | null; dateTaken: number;
  gpsLatitude: number | null; gpsLongitude: number | null;
  mimeType: string; size: number; relativePath: string;
  displayName: string; dateAdded: number; dateModified: number;
  bucketId?: string | null; bucketDisplayName?: string | null;
  description?: string | null; customMetadata?: Record<string, unknown>;
}
```

### DocumentItem

```typescript
interface DocumentItem {
  id: string; uri: string; name: string; size: number;
  mimeType: string; extension: string; relativePath: string;
  dateAdded: number; dateModified: number;
  title?: string | null; isFavorite?: boolean;
  customMetadata?: Record<string, unknown>;
}
```

### Album

```typescript
interface Album {
  id: string; title: string; artist: string;
  songCount: number; duration: number;
  artworkUri: string | null; dateAdded: number; year: number | null;
}
```

### Artist

```typescript
interface Artist {
  id: string; name: string;
  albumCount: number; songCount: number;
  duration: number; dateAdded: number;
}
```

### Genre

```typescript
interface Genre {
  id: string; name: string;
  songCount: number; duration: number;
}
```

### Playlist

```typescript
interface Playlist {
  id: string; name: string;
  songCount: number; duration: number;
  dateAdded: number; dateModified: number;
}
```

### Folder

```typescript
interface Folder {
  id: string; name: string; path: string;
  fileCount: number; totalSize: number;
}
```

### SearchResult

```typescript
interface SearchResult {
  audio: AudioItem[]; videos: VideoItem[];
  images: ImageItem[]; documents: DocumentItem[];
  totalCount: number; query: string;
}
```

### LibraryResult

```typescript
interface LibraryResult {
  audio: AudioItem[]; videos: VideoItem[];
  images: ImageItem[]; documents: DocumentItem[];
  totalCount: number;
}
```

### MediaStoreStatistics

```typescript
interface MediaStoreStatistics {
  totalAudio: number; totalVideo: number;
  totalImages: number; totalDocuments: number;
  totalSize: number; totalDuration: number;
}
```

### DuplicateItem

```typescript
interface DuplicateItem {
  fileHash: string; count: number; totalSize: number;
  // Not filled by Android or iOS at runtime; keep optional.
  items?: (AudioItem | VideoItem | ImageItem | DocumentItem)[];
}
```

### SortOptions

```typescript
interface SortOptions { field: SortField; order: SortOrder; }
enum SortField { Name = "name", DateAdded = "dateAdded", DateModified = "dateModified", Duration = "duration", Artist = "artist", Album = "album", Year = "year", FileSize = "fileSize", Resolution = "resolution", Width = "width", Height = "height" }
enum SortOrder { Ascending = "asc", Descending = "desc" }
```

### FilterOptions

```typescript
interface FilterOptions {
  mimeTypes?: string[]; extensions?: string[]; folder?: string;
  album?: string; artist?: string; minDuration?: number;
  maxDuration?: number; minSize?: number; maxSize?: number;
  minResolution?: number; maxResolution?: number; startDate?: number;
  endDate?: number; includeHidden?: boolean; favoritesOnly?: boolean;
  playlistId?: string;
}
```

### PaginationOptions

```typescript
interface PaginationOptions { limit?: number; offset?: number; cursor?: string; }
```

### SearchOptions

```typescript
interface SearchOptions {
  query: string; types?: ("audio" | "video" | "image" | "document")[];
  sort?: SortOptions; filter?: FilterOptions; pagination?: PaginationOptions;
}
```

### MediaChangeEvent

```typescript
interface MediaChangeEvent {
  type: "added" | "removed" | "modified";
  mediaType: "audio" | "video" | "image" | "document";
  itemId: string; uri: string;
}
```

### PermissionStatus

```typescript
interface PermissionStatus {
  granted: boolean;
  audio: boolean;
  video: boolean;
  images: boolean;
  status?: string;   // iOS: "authorized", "limited", "denied", "restricted", "notDetermined", "unknown"
  limited?: boolean; // iOS: true when Photo Library access is limited
}
```

### MediaStoreError

```typescript
type ErrorCode =
  | "PERMISSION_DENIED" | "QUERY_FAILED" | "INVALID_ARGUMENTS"
  | "INVALID_SORT_FIELD" | "INVALID_MIME_TYPE"
  | "UNSUPPORTED_ANDROID_VERSION" | "FILE_UNAVAILABLE"
  | "CURSOR_CLOSED" | "CACHE_FAILURE"
  | "FILE_NOT_FOUND" | "URI_UNAVAILABLE" | "UNSUPPORTED_FORMAT"
  | "CORRUPTED_FILE" | "EXTRACTION_FAILED" | "METADATA_UNAVAILABLE"
  | "API_NOT_SUPPORTED" | "MEDIA_REDACTED" | "TIMEOUT" | "CANCELLED"
  | "UNKNOWN_ERROR";
interface MediaStoreError { code: ErrorCode; message: string; details?: string; }
```

### SizeHistogram

```typescript
interface SizeHistogram {
  lessThan1MB: number;
  from1to10MB: number;
  from10to100MB: number;
  from100MBto1GB: number;
  greaterThan1GB: number;
}
```

### FolderStatistics

```typescript
interface FolderStatistics {
  id: string; name: string; path: string;
  fileCount: number; totalSize: number;
  histogram: SizeHistogram;
  mediaTypeBreakdown: MediaTypeBreakdown;
  averageFileSize: number;
}
interface MediaTypeBreakdown {
  audio: number; video: number; image: number; document: number;
}
```

### IncrementalChanges

```typescript
interface IncrementalChanges {
  added: number; modified: number;
  removed: number; timestamp: number;
  addedItems?: (AudioItem | VideoItem | ImageItem | DocumentItem)[];
  modifiedItems?: (AudioItem | VideoItem | ImageItem | DocumentItem)[];
  removedIds?: string[];
}
```

### MetadataPlugin

```typescript
interface MetadataPlugin {
  id: string; name: string; version: string;
  extract: (item: AudioItem | VideoItem | ImageItem | DocumentItem)
    => Record<string, unknown> | Promise<Record<string, unknown>>;
}
```

### LibraryQueryOptions

```typescript
interface LibraryQueryOptions {
  sort?: SortOptions; filter?: FilterOptions;
  pagination?: PaginationOptions;
  types?: ("audio" | "video" | "image" | "document")[];
  typePagination?: {
    audio?: PaginationOptions; video?: PaginationOptions;
    image?: PaginationOptions; document?: PaginationOptions;
  };
  includeStatistics?: boolean;
}
```

### LibraryQueryResult

```typescript
interface LibraryQueryResult {
  audio: AudioItem[]; videos: VideoItem[];
  images: ImageItem[]; documents: DocumentItem[];
  // Totals and perTypeStatistics cover the items returned by this call,
  // so they follow typePagination / pagination limits.
  totalCount: number; totalSize: number;
  perTypeStatistics?: LibraryPerTypeStatistics;
  queryTime: number;
}
interface LibraryPerTypeStatistics {
  audio: { count: number; totalSize: number; totalDuration: number };
  video: { count: number; totalSize: number; totalDuration: number };
  image: { count: number; totalSize: number };
  document: { count: number; totalSize: number };
}
```

---

## Supported Document Types

| Format | MIME Type |
|--------|-----------|
| PDF | `application/pdf` |
| DOC | `application/msword` |
| DOCX | `application/vnd.openxmlformats-officedocument.wordprocessingml.document` |
| XLS | `application/vnd.ms-excel` |
| XLSX | `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet` |
| PPT | `application/vnd.ms-powerpoint` |
| PPTX | `application/vnd.openxmlformats-officedocument.presentationml.presentation` |
| ODT | `application/vnd.oasis.opendocument.text` |
| ODS | `application/vnd.oasis.opendocument.spreadsheet` |
| ODP | `application/vnd.oasis.opendocument.presentation` |
| ODG | `application/vnd.oasis.opendocument.graphics` |
| PAGES | `application/x-iwork-pages-sffpages` |
| NUMBERS | `application/x-iwork-numbers-sffnumbers` |
| KEY | `application/x-iwork-keynote-sffkey` |
| TXT | `text/plain` |
| MD | `text/markdown` |
| HTML | `text/html` |
| EPUB | `application/epub+zip` |
| RTF | `application/rtf` |
| CSV | `text/csv` |
| JSON | `application/json` |
| XML | `application/xml`, `text/xml` |
| TAR | `application/x-tar` |
| GZ | `application/gzip` |
| BZ2 | `application/x-bzip2` |
| XZ | `application/x-xz` |
| ZST | `application/zstd` |
| ZIP | `application/zip` |
| RAR | `application/x-rar-compressed` |
| 7Z | `application/x-7z-compressed` |

Android reads documents from MediaStore. iOS reads the supported document files in the app's Documents folder (subfolders included). iOS has no system-wide document index.

## File System Operations

The module includes file system CRUD operations on Android and iOS. You do not need an external package like `react-native-fs` or `expo-file-system` for basic file management.

- **Android:** paths use `java.io.File`. Use paths the app can access: app-specific folders (`context.filesDir`, `context.cacheDir`, or external app folders) or shared storage paths when the app has the needed permission. `content://` URIs are not file paths for these helpers; call `getPathByUri()` to try to convert one.
- **iOS:** use paths inside the app sandbox (Documents, Caches, tmp).

### Capabilities

| Operation | Description |
|-----------|-------------|
| `fileExists(filePath)` | Check if a file or directory exists |
| `readDirectory(dirPath)` | List immediate children of a directory |
| `readDirectoryRecursive(dirPath)` | List all files recursively in a directory |
| `fileSize(filePath)` | Get file size in bytes |
| `createFile(filePath)` | Create a new empty file |
| `renameFile(oldPath, newPath)` | Rename/move a file |
| `deleteFile(filePath)` | Delete a file |
| `copyFile(srcPath, dstPath)` | Copy a file |
| `moveFile(srcPath, dstPath)` | Move/rename a file |
| `getDirectoryStatistics(dirPath)` | Get folder statistics: file count, total size, histogram |
| `getMimeType(filePath)` | Auto-detect MIME type from file extension |
| `getFileExtension(filePath)` | Get file extension from path |
| `readFileContents(filePath)` | Read file contents as string |
| `writeFileContents(filePath, data)` | Write data to file |

### Usage Example

```typescript
import { 
  getAudio, 
  getPathByUri,
  readDirectory,
  fileSize,
  createFile,
  renameFile,
  deleteFile,
  copyFile,
  getDirectoryStatistics,
  getMimeType,
  getFileExtension,
  readFileContents,
  writeFileContents
} from "@obsidian_north/react-native-mediastore";

// Discover media
const audio = await getAudio();

// Get file path from URI (Android and iOS)
const path = await getPathByUri(audio[0].uri);

// File system operations (Android and iOS)
await fileExists(path);              // true/false
const items = await readDirectory(path);  // [{name, path, isDirectory}]
const allItems = await readDirectoryRecursive(path);  // all files recursively
const size = await fileSize(path);       // bytes in number
await createFile(newPath);             // creates empty file
await renameFile(old, new);            // rename/move
await deleteFile(path);                // delete
await copyFile(src, dst);              // copy
await moveFile(src, dst);              // move
const stats = await getDirectoryStatistics(path);
// { fileCount, totalSize, folderCount, histogram: {lessThan1MB, from1to10MB, ...} }
const mime = await getMimeType(path);  // "audio/mpeg"
const ext = await getFileExtension(path); // "mp3"
const contents = await readFileContents(path); // string | null
await writeFileContents(path, "Hello world"); // write data
```

### Integration with Media Discovery

On Android and iOS, `getPathByUri` works with the media queries:

```typescript
// Both platforms: get all audio, then resolve their file paths
const songs = await getAudio();
const songPaths = await Promise.all(songs.map(s => getPathByUri(s.uri)));

// List a directory (Android: an app folder; iOS: a sandbox folder)
const docsDir = await readDirectoryRecursive(documentsPath);
```

---

## FAQ

**Q: Does it work in Expo Go?**
**A:** No. Requires native module support (Expo Dev Build or bare React Native).

**Q: Does it work with Expo Dev Build?**
**A:** Yes.

**Q: Does it work on iOS?**
**A:** Yes. iOS 13.0+ is supported via the Photos Framework (`PHAsset`). On iOS, `getDocuments()` reads the supported document files in the app's Documents folder.

**Q: Can I delete files?**
**A:** Yes, on Android and iOS. `deleteFile(filePath)` deletes a file or a folder with all contents. The app needs access to the path.

**Q: Can I rename files?**
**A:** Yes, on Android and iOS. `renameFile(oldPath, newPath)` creates missing parent folders for the new path.

**Q: Can I create new files?**
**A:** Yes, on Android and iOS. `createFile(filePath)` creates an empty file and its parent folders. It returns the path, or `""` on failure.

**Q: Can I read/write file contents?**
**A:** Yes, on Android and iOS. Use `readFileContents(filePath)` to read as string, and `writeFileContents(filePath, data)` to write text or bytes.

**Q: Can I list directory contents?**
**A:** Yes, on Android and iOS. Use `readDirectory(dirPath)` for immediate children, or `readDirectoryRecursive(dirPath)` for recursive listing.

**Q: Can I get file size and statistics?**
**A:** Yes, on Android and iOS. Use `fileSize(filePath)` for individual file size, or `getDirectoryStatistics(dirPath)` for folder-level statistics.

**Q: Can I detect MIME types from files?**
**A:** Yes, on Android and iOS. `getMimeType(filePath)` uses the file extension.

**Q: Can I get file extensions?**
**A:** Yes, on Android and iOS. `getFileExtension(filePath)` returns the lowercase extension.

---

## AI Integration (RouterPlus)

Server-side AI calls go through the RouterPlus gateway at `https://api.routerplus.com/v1`. The helper in `scripts/routerplus.js` reads the API key from `ROUTERPLUS_API_KEY` and sends `max_tokens` on every request. Do not import it from the React Native app: keep the key on a server or a local script.

RouterPlus has no free credit. Before the first test call, add at least $25 at https://app.routerplus.com/console/billing. RouterPlus matches your first $100. The helper never pays for you.

Setup:

1. Create a key at https://app.routerplus.com/console/keys.
2. Copy `.env.example` to `.env` (git-ignored) and set `ROUTERPLUS_API_KEY`, or set `ROUTERPLUS_API_KEY` in your environment.
3. Run the helper and confirm that you added credit:

```bash
npm run routerplus -- "Reply with OK"
```

Optional environment variables: `ROUTERPLUS_MODEL` (default `gpt-4o-mini`) and `ROUTERPLUS_BASE_URL` (default `https://api.routerplus.com/v1`).

If RouterPlus returns HTTP 429 with `insufficient_quota`, add credit at https://app.routerplus.com/console/billing. The helper does not retry that error.

---

## Project Structure

```
react-native-mediastore/
 ├── android/
 │   └── src/main/java/com/obsidian_north/mediastore/
 │       ├── MediaStoreModule.kt
 │       ├── MediaStorePackage.kt
 │       ├── MediaStoreRepository.kt
 │       ├── MediaStoreQueryBuilder.kt
 │       ├── MediaStoreMapper.kt
 │       ├── MediaStoreObserver.kt
 │       ├── MediaStorePermissions.kt
 │       ├── MediaStoreCache.kt
 │       ├── artwork/
 │       │   ├── ArtworkExtractor.kt
 │       │   └── ArtworkSaver.kt
 │       ├── metadata/
 │       │   ├── Media3InspectorExtractor.kt
 │       │   ├── MetadataService.kt
 │       │   ├── MetadataNormalizer.kt
 │       │   ├── MetadataCache.kt
 │       │   ├── MetadataQueue.kt
 │       │   ├── common/
 │       │   │   ├── MetadataValueUtils.kt
 │       │   │   ├── MetadataReader.kt
 │       │   │   └── MetadataErrorCode.kt
 │       │   ├── audio/
 │       │   │   ├── AudioMetadataExtractor.kt
 │       │   │   ├── R128Parser.kt
 │       │   │   ├── ReplayGainReader.kt
 │       │   │   └── UnifiedAudioMetadataReader.kt
 │       │   ├── video/
 │       │   │   └── VideoMetadataExtractor.kt
 │       │   └── image/
 │       │       ├── ImageMetadataExtractor.kt
 │       │       └── ExifMetadataExtractor.kt
 │       ├── models/
 │       │   ├── Options.kt
 │       │   ├── MediaRecords.kt
 │       │   ├── CollectionRecords.kt
 │       │   ├── FolderRecords.kt
 │       │   └── ResultRecords.kt
 │       ├── utils/
 │       │   ├── CursorUtils.kt
 │       │   ├── MimeUtils.kt
 │       │   ├── DurationUtils.kt
 │       │   ├── ArtworkUtils.kt
 │       │   └── MediaStoreMetadataExtractor.kt
 │       └── extensions/
 │           ├── CursorExtensions.kt
 │           ├── ContentResolverExtensions.kt
 │           └── UriExtensions.kt
 ├── ios/
 │   ├── RNMediaStore.podspec
 │   ├── MediaStoreModule.swift
 │   ├── MediaStoreModule.m
 │   ├── MediaStoreRepository.swift
 │   ├── MediaStoreObserver.swift
 │   └── MediaStorePermissions.swift
 ├── src/
 │   ├── index.ts
 │   ├── MediaStoreModule.ts
 │   ├── MediaStoreModule.types.ts
 │   └── metadata.types.ts
 ├── docs/
 │   └── metadata-architecture.md
 │   ├── scripts/
 │   │   └── routerplus.js
 │   ├── .env.example
 ├── build/
 ├── __tests__/
 │   ├── index.test.ts
 │   ├── metadata.test.ts
 │   └── types.test.ts
 ├── example/
 │   ├── app/ (Music, Gallery, Documents, Search tabs)
 │   └── package.json
 ├── .github/workflows/
 │   ├── ci.yml
 │   └── release.yml
 ├── react-native.config.js
 ├── package.json
 └── tsconfig.json
```

---

## Roadmap

```
2.0 — Expo Module (legacy)
  ✓ iOS support (Photos Framework: PHAsset, PHImageManager, PHPhotoLibraryChangeObserver)
  ✓ Thumbnail generation (video + image) with configurable dimensions
  ✓ Album artwork extraction via ContentResolver / PHImageManager
  ✓ Batch library query (getLibrary)
  ✓ Reactive subscriptions (useMediaChangeEvent hook)
  ✓ Duplicate detection via size + MD5 hash
  ✓ Document statistics in getStatistics
  ✓ Cache auto-invalidation on media change events
  ✓ Pagination actually applied (limit/offset/cursor)
  ✓ SQL injection prevention (escapeSql)
  ✓ ExifInterface for camera make/model metadata

2.1 — Expo Module (legacy)
  ✓ Folder statistics (size histograms)
  ✓ Incremental indexing (delta-only refresh)
  ✓ Plugin hooks for custom metadata
  ✓ Batch library query improvements

3.2
  ✓ Migrated from Expo Module to pure React Native native module
  ✓ No dependency on expo-modules-core
  ✓ Compatible with RN CLI, Expo prebuild, and EAS Build
  ✓ Strongly typed native module spec — concrete return types, no Record<string, any>
  ✓ Zero Expo references in native code
  ✓ Android model layer rebuilt for RN bridge pattern
  ✓ Cleaner public API — no unnecessary type casts
  ✓ Comprehensive deep metadata (getDetailedMetadata / getDetailedMetadataByUri)
  ✓ Rich catalog columns on bulk queries
  ✓ Robust album artwork — embedded picture extraction on Android 10+

3.3 (2026-08-17)
   ✓ Metadata subsystem architecture — dedicated metadata/ package with audio/video/image extractors
   ✓ AudioMetadataExtractor — MediaMetadataRetriever id3 tags + MediaExtractor format analysis
   ✓ VideoMetadataExtractor — dimensions, rotation, frameRate, captureFrameRate, hasAudio/hasVideo
   ✓ ImageMetadataExtractor + ExifMetadataExtractor — full EXIF pipeline with GPS redaction awareness
   ✓ MetadataNormalizer — unified schema across all extraction sources
   ✓ MetadataCache — deep metadata LRU cache with generation-based staleness detection
   ✓ MetadataQueue — bounded concurrent extraction with cancellation support
   ✓ MetadataValueUtils — safe parsers for clean/dirty metadata values
   ✓ MetadataReader abstraction — sealed class over Map/Cursor/MediaFormat
   ✓ MetadataErrorCode — structured error codes for metadata operations
   ✓ getMetadata(uri, { level }) — metadata level control (basic/standard/full)
   ✓ inspectMetadata(uri) — diagnostics with per-field provenance
   ✓ getArtworkUri / getArtworkBytes — artwork subsystem
   ✓ Cancellation API — cancelMetadataExtraction / cancelAllMetadataExtraction
   ✓ GPS location redaction awareness (ACCESS_MEDIA_LOCATION)
   ✓ Audio identity tags in deep metadata (title, artist, album, genre, track, disc, year)
   ✓ Metadata architecture document (docs/metadata-architecture.md)

3.3.1 (2026-08-25)
  ✓ Fixed `npm run prepare` by adding the missing `Spec` methods
  ✓ iOS bridges for deep metadata / artwork / diagnostics
  ✓ JS unwrap for `getDetailedMetadata`
  ✓ `DetailedMetadata.raw` + index signature for strict type tests
  ✓ Version bump to `3.3.1`

3.6.x (2026-09)
  ✓ Native metadata and artwork engine (vNext native code)
  ✓ Capabilities endpoint with accurate platform flags
  ✓ R128 / ReplayGain tag scan fixes for MP3 and MP4
  ✓ iOS compile/registration fixes and missing iOS exports
  ✓ JS `getLibrary` batching and file helper argument fix

4.0.1 (Current — 2026-12-17)
  ✓ Reverted the thirteen-labs rebrand to obsidian_north (package scope, author, native package names, docs)

4.0.0 (2026-12-17)
  ✓ Removed the vNext audio metadata and artwork API from JS (native code kept)
  ✓ Small loudness gain API: `getReplayGain`, `getPlaybackGainDb`, `resolveReplayGainDb`
  ✓ File-system helpers and `getPathByUri` work on Android and iOS
  ✓ iOS playlists, folders, folder statistics, lookups, and Documents watcher
  ✓ `refreshIncremental` returns added, modified, and removed items on both platforms
  ✓ Metadata extraction cancellation works on iOS
  ✓ Native parity check script; CI compile jobs for Android and iOS
  ✓ Android API-level guards for older versions (bitrate, favorites, folder filters)

Future
  ☐ Device test pass on Android and iOS
  ☐ AI semantic search
  ☐ Smart albums / auto-playlists
  ☐ EXIF utilities (editing GPS, date)
  ☐ Waveform extraction (audio)
  ☐ Face clustering (images)
  ☐ OCR indexing (documents)
  ☐ Desktop (Electron / Tauri)
  ☐ Cloud sync abstraction
```

---

## Developers

Built and maintained by:

<div align="center">

<table>
  <tr>
    <td align="center" width="50%">
      <img src="./obsidian-northern.png" width="180" alt="Obsidian Northern" />
      <br />
      <strong>Obsidian Northern</strong>
    </td>
  </tr>
</table>

</div>

---

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

---

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for release history.

---

## License

MIT
