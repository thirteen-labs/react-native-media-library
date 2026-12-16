# Missing tasks

Gaps between the app and `@obsidian_north/react-native-mediastore` v3.6.2.
This list comes from reading `src/`, `ios/`, `android/`, and `README.md`. No device test was done.

Expo Go is not listed. The library is a native module. Every React Native app that uses it needs a native build.

## 1. RN 0.88 is not tested

- The README test matrix lists RN 0.76 and 0.85 only.
- `peerDependencies` allows `react-native >= 0.76.0`.
- Task: test the app build on RN 0.88, then add 0.88 to the README matrix.

## 2. iOS documents and folders cover only the app Documents folder

- `getDocuments` on iOS now scans the app's Documents folder (subfolders included) for the same file types as Android.
- `getFolders` on iOS now groups those app Documents files by `relativePath`, with the same `Folder` shape as Android.
- iOS has no system-wide document index. Files in the Files app outside the app's Documents folder are not returned. Photos items have no folder and are not in `getFolders`.
- `getFolderStatistics` on iOS now groups the app Documents files into folders, with the same shape as Android. It does not include Photos media.
- `missing` app-side tasks: keep folder filters and the private vault in the app unless the vault lives in the app's Documents folder. To see files from other apps, the app must copy or import them into its Documents folder first.

## 3. iOS item identity is different

- On iOS, media `uri` is the file name (`originalFilename`), not a playable path.
- `getByUri` expects a `PHAsset` local identifier or an app Documents path/`file://` URI. iOS documents are now found by `getById("document", id)`, `getByUri(uri)`, and `getDetailedMetadata("document", id)` using the document path or `file://` URI.
- iOS document `uri` is a `file://` URL. Android `contentUri` has no iOS equivalent (`contentUri` is the `PHAsset` local identifier).
- Task: add an app-side check or adapter so code that expects Android paths and content URIs also works on iOS.

## 4. The app index and flags stay in the app

- The library has no SQLite store, no prune step, and no resume positions.
- It has no write API for favorite or hidden flags. `getFavorites`, `isFavorite`, and `getPlaylists` read OS data only.
- `getDuplicates` now exists on both platforms (size + MD5, audio/video/images; no documents).
- Task: keep the `src/lib/library` index, prune step, and app-owned flags.

## 5. Scan UX stays in the app

- The library has `checkPermissions` and `requestPermissions`, and change events on both platforms.
- It has no permission flow UI, progress store or modal, Android scan notification, throttle, or queue control.
- Task: keep `src/lib/library/scan.ts`.

## 6. iOS incremental refresh returns counts only

- `refreshIncremental` on iOS returns `added`, `modified`, `removed`, and `timestamp`. It now counts Photos media and the app Documents folder. `removed` counts tracked Photos assets and Documents files that are gone. It does not return item lists.
- Task: after `refreshIncremental` on iOS, run a full query to get changed items.

## 7. Overlap with `@obsidian_north/nexa-metadata`

- Both packages offer tags, artwork, and ReplayGain.
- Task: pick one owner for each feature so the app does not keep two copies.
- This point was not checked against `nexa-metadata` source.

## 8. Playback stays with `expo-audio`

- The library has no player API. It only gives `getPlaybackGainDb` and gain helpers.
- Task: keep audio playback, queue, and lock-screen controls in `expo-audio`.

## 9. iOS search covers documents in the app Documents folder

- `search()` on iOS now matches audio, video, and images via Photos, and documents by name in the app's Documents folder.
- Task: if the app stores documents outside the app's Documents folder, they will not be found. Move them into the app's Documents folder or search them in app code.

## 10. Library-side gaps found during review

These are gaps in the library itself, not in the app.

- **Native compile jobs are new and not run yet.** `.github/workflows/ci.yml` now has `android-compile` (standalone Gradle `compileDebugKotlin` using `scripts/ci/android/`) and `ios-compile` (`swiftc -typecheck` with the iOS simulator SDK and `scripts/ci/ReactStub.swift`). Both jobs were written without a local run. Task: confirm both jobs pass on GitHub and keep them updated.
- **Thin tests.** The 51 Jest tests are mostly type-shape checks. There are no native behavioral tests. The recent fixes (`saveArtwork(uri, null, options)` and async plugin results) have no test. Task: add focused Jest tests for the JS wrappers and device tests for native paths.
- **Jest worker warning.** `npm test` prints "A worker process has failed to exit gracefully and has been force exited". Task: find and close the open handle.
- **Stale `Documentation.md`.** It says version 3.3.1, describes an Expo Module, and has escaped Markdown (`\#`, `\*\*`). Task: refresh it or remove it.
- **`getLibraryQuery` totals are page-only.** `totalCount`, `totalSize`, and `perTypeStatistics` count the returned items, not the full library. This is now in the README. Task: decide whether to add full-library totals.
- **Thumbnails are not tested on a device.** The API exists on both platforms, but no test run checked the output. Task: confirm the returned `file://` JPEG on Android and iOS.
- **New and changed iOS code is not compiled or tested.** All recent iOS parity work (documents, folders, folder statistics, search, duplicates, recent, favorites, largest files, statistics, incremental refresh, metadata, file ops) was written without Xcode or a Swift compiler on this machine. Task: build the iOS target and test each method on a device or simulator.
- **iOS Documents watcher is a poll, not file-system events.** `MediaStoreObserver` rescans the app's Documents folder every 2 seconds while a listener is active, and once when the app enters the foreground. It diffs path, modification date, and size, then emits `added`, `modified`, or `removed` with `mediaType: "document"`. Changes can arrive up to 2 seconds late. Task: replace the poll with file-system events if latency or battery use matters.
- **iOS `getPlaylists()` returns `[]`.** Photos has no playlist store, so Android MediaStore playlists have no iOS source. Task: keep playlists app-owned on iOS or map them to Photos user albums.
- **iOS Documents scan cache is short-lived.** `getDocuments`, `getFolders`, `getFolderStatistics`, `search`, `getById`, `getByUri`, and `getStatistics` reuse a cached Documents scan for 2 seconds when the root folder modification date is unchanged. File operations, `refresh()`, and the watcher clear or replace the cache. Very large Documents folders still cost a full rescan on a miss. Task: measure on large folders and add an incremental index if needed.
- **iOS audio tag reads happen on the background bridge queue and are cached.** `getAudio`, `getArtists`, `getGenres`, `search`, and `getRecent` read AVFoundation tags on a background queue. Metadata is cached per asset until the asset's modification date changes, with a 2000-entry cap that clears the cache. The first read of a large library is still slow. Task: test on a large library and add warm-up or batch prefetch if needed.
- **Android `search()` now applies `sort`, `filter`, and `pagination`.** `MediaStoreRepository.search()` applies the same options as iOS: filter per media type, SQL sort order, and offset/limit per result list. `totalCount` counts the returned items after pagination, same as iOS. Task: test on a device with filters and pagination.
- **iOS `getAudioMetadata` and `getMetadata` still use the pre-iOS 16 sync fallback inside async paths in some cases.** The target is iOS 13, so the old sync AVFoundation path stays. Task: test on iOS 13-15 and 16+ and remove deprecation warnings when iOS 13 support ends.

## Recommendations (in order)

1. Run the new CI compile jobs (`android-compile` and `ios-compile`) on GitHub and fix any errors they report. They were written without a local run.
2. Build the iOS app target in Xcode and test every changed method on a device or simulator: `getDocuments`, `getFolders`, `getFolderStatistics`, `search`, `getById`, `getByUri`, `getDetailedMetadata`, `getRecent`, `getFavorites`, `getLargestFiles`, `getDuplicates`, `getStatistics`, `refreshIncremental`, and the file operations.
3. Check the iOS Documents watcher on a device: add, edit, and delete a document and confirm `onMediaChange` fires with `mediaType: "document"` within 2 seconds.
4. Test Android `search()` with `sort`, `filter`, and `pagination` on a device, and compare the result with iOS.
5. Measure large-library startup on both platforms. If audio tag reads or Documents scans are slow, add prefetch or a persistent index.

Done from the earlier recommendations: iOS Documents watcher, background bridge queue plus caches for Documents scans and audio tags, Android `search()` options, and native compile jobs in CI.

## Not missing (report corrections)

- **Video poster frames:** `getVideoThumbnail(videoId, width?, height?)` exists on Android and iOS. It writes a JPEG and returns a `file://` URI. It takes a media ID, not a file path. Not tested on a device.
- **Playlists, favorites, duplicates:** `getPlaylists`, `getFavorites`, `isFavorite`, and `getDuplicates` exist. They read OS data and do not store app state.
