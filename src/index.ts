import React from "react";
import { NativeEventEmitter } from "react-native";
import NativeModule from "./MediaStoreModule";
import type {
  AudioItem,
  VideoItem,
  ImageItem,
  DocumentItem,
  Album,
  Artist,
  Genre,
  Playlist,
  Folder,
  SearchResult,
  SortOptions,
  FilterOptions,
  PaginationOptions,
  SearchOptions,
  MediaStoreStatistics,
  DuplicateItem,
  MediaChangeEvent,
  PermissionStatus,
  ReplayGain,
  ReplayGainMode,
  ReplayGainSource,
  MediaStoreError,
  LibraryResult,
  ArtworkResult,
  ThumbnailOptions,
  SizeHistogram,
  FolderStatistics,
  IncrementalChanges,
  IncrementalItem,
  MetadataPlugin,
  LibraryQueryOptions,
  LibraryQueryResult,
} from "./MediaStoreModule.types";
import type {
  DetailedMetadata,
  MediaMetaType,
  AudioFormatMetadata,
  VideoFormatMetadata,
  ImageFormatMetadata,
  ExifMetadata,
  DocumentFormatMetadata,
  MetadataLevel,
  ExtractionStatus,
  MetadataErrorCode,
  MetadataExtractionResult,
  MetadataSource,
  MetadataField,
  MetadataInspection,
  MetadataOptions,
  ArtworkMetadata,
  ImageLocation,
} from "./metadata.types";
import type {
  MetadataResult,
  ArtworkUriResult,
  ArtworkBytesResult,
  MetadataInspectionResult,
} from "./MediaStoreModule.types";

export type {
  AudioItem,
  VideoItem,
  ImageItem,
  DocumentItem,
  Album,
  Artist,
  Genre,
  Playlist,
  Folder,
  SearchResult,
  SortOptions,
  FilterOptions,
  PaginationOptions,
  SearchOptions,
  MediaStoreStatistics,
  DuplicateItem,
  MediaChangeEvent,
  PermissionStatus,
  ReplayGain,
  ReplayGainMode,
  ReplayGainSource,
  MediaStoreError,
  LibraryResult,
  ArtworkResult,
  ThumbnailOptions,
  SizeHistogram,
  FolderStatistics,
  IncrementalChanges,
  IncrementalItem,
  MetadataPlugin,
  LibraryQueryOptions,
  LibraryQueryResult,
};

export type {
  DetailedMetadata,
  MediaMetaType,
  AudioFormatMetadata,
  VideoFormatMetadata,
  ImageFormatMetadata,
  ExifMetadata,
  DocumentFormatMetadata,
  MetadataLevel,
  ExtractionStatus,
  MetadataErrorCode,
  MetadataExtractionResult,
  MetadataSource,
  MetadataField,
  MetadataInspection,
  MetadataOptions,
  ArtworkMetadata,
  ImageLocation,
  MetadataResult,
  ArtworkUriResult,
  ArtworkBytesResult,
  MetadataInspectionResult,
};

export { SortOrder, SortField } from "./MediaStoreModule.types";

const registeredPlugins: Map<string, MetadataPlugin> = new Map();

const eventEmitter = new NativeEventEmitter(NativeModule);

export async function getAudio(
  sort?: SortOptions,
  filter?: FilterOptions,
  pagination?: PaginationOptions
): Promise<AudioItem[]> {
  const result = await NativeModule.getAudio(
    sort ?? null,
    filter ?? null,
    pagination ?? null
  );
  return applyPlugins(result);
}

export async function getVideos(
  sort?: SortOptions,
  filter?: FilterOptions,
  pagination?: PaginationOptions
): Promise<VideoItem[]> {
  const result = await NativeModule.getVideos(
    sort ?? null,
    filter ?? null,
    pagination ?? null
  );
  return applyPlugins(result);
}

export async function getImages(
  sort?: SortOptions,
  filter?: FilterOptions,
  pagination?: PaginationOptions
): Promise<ImageItem[]> {
  const result = await NativeModule.getImages(
    sort ?? null,
    filter ?? null,
    pagination ?? null
  );
  return applyPlugins(result);
}

/**
 * Fetch documents.
 *
 * Android reads documents from MediaStore. iOS has no system document index,
 * so iOS reads supported document files from the app's Documents folder
 * (including subfolders).
 */
export async function getDocuments(
  sort?: SortOptions,
  filter?: FilterOptions,
  pagination?: PaginationOptions
): Promise<DocumentItem[]> {
  const result = await NativeModule.getDocuments(
    sort ?? null,
    filter ?? null,
    pagination ?? null
  );
  return applyPlugins(result);
}

export async function getAlbums(
  sort?: SortOptions,
  filter?: FilterOptions,
  pagination?: PaginationOptions
): Promise<Album[]> {
  return NativeModule.getAlbums(sort ?? null, filter ?? null, pagination ?? null);
}

export async function getArtists(
  sort?: SortOptions,
  pagination?: PaginationOptions
): Promise<Artist[]> {
  return NativeModule.getArtists(sort ?? null, pagination ?? null);
}

export async function getGenres(
  sort?: SortOptions,
  pagination?: PaginationOptions
): Promise<Genre[]> {
  return NativeModule.getGenres(sort ?? null, pagination ?? null);
}

/**
 * Fetch playlists.
 *
 * Android reads MediaStore playlists. iOS reads `.m3u`, `.m3u8`, and `.pls`
 * files from the app's Documents folder.
 */
export async function getPlaylists(
  sort?: SortOptions,
  pagination?: PaginationOptions
): Promise<Playlist[]> {
  return NativeModule.getPlaylists(sort ?? null, pagination ?? null);
}

/**
 * Group files into folders by `relativePath`.
 *
 * Android groups all indexed files. iOS has no filesystem folders for Photos
 * media, so iOS groups the document files in the app's Documents folder. Files
 * in the Documents root use `path: "/"` on iOS.
 */
export async function getFolders(
  sort?: SortOptions,
  filter?: FilterOptions,
  pagination?: PaginationOptions
): Promise<Folder[]> {
  return NativeModule.getFolders(sort ?? null, filter ?? null, pagination ?? null);
}

/**
 * Search audio, video, images, and documents.
 *
 * On iOS, documents are the supported document files in the app's Documents
 * folder.
 */
export async function search(
  options: SearchOptions
): Promise<SearchResult> {
  const result = await NativeModule.search(options);
  return {
    audio: await applyPlugins(result.audio),
    videos: await applyPlugins(result.videos),
    images: await applyPlugins(result.images),
    documents: await applyPlugins(result.documents),
    totalCount: result.totalCount,
    query: result.query,
  };
}

/**
 * Look up an item by ID.
 *
 * Android uses MediaStore IDs. iOS uses `PHAsset` local identifiers for media
 * and file paths for documents.
 */
export async function getById(
  mediaType: "audio" | "video" | "image" | "document",
  id: string
): Promise<AudioItem | VideoItem | ImageItem | DocumentItem | null> {
  const result = await NativeModule.getById(mediaType, id);
  if (!result) return null;
  const items = await applyPlugins([result]);
  return items[0] ?? null;
}

/**
 * Look up an item by URI.
 *
 * Android uses a content URI. iOS accepts a `PHAsset` local identifier, an
 * item's `uri` file name, or a document path, name, or `file://` URL.
 */
export async function getByUri(uri: string): Promise<AudioItem | VideoItem | ImageItem | DocumentItem | null> {
  const result = await NativeModule.getByUri(uri);
  if (!result) return null;
  const items = await applyPlugins([result]);
  return items[0] ?? null;
}

export async function getDetailedMetadata(
  mediaType: MediaMetaType,
  id: string
): Promise<DetailedMetadata | null> {
  const result: unknown = await NativeModule.getDetailedMetadata(mediaType, id);
  return unwrapDetailedMetadata(result);
}

export async function getDetailedMetadataByUri(
  uri: string
): Promise<DetailedMetadata | null> {
  const result: unknown = await NativeModule.getDetailedMetadataByUri(uri);
  return unwrapDetailedMetadata(result);
}

function unwrapDetailedMetadata(value: unknown): DetailedMetadata | null {
  if (value == null) return null;
  if (typeof value === "object" && value !== null && "metadata" in (value as Record<string, unknown>)) {
    const wrapper = value as { metadata?: unknown };
    return (wrapper.metadata as DetailedMetadata) ?? null;
  }
  return value as DetailedMetadata;
}

export async function getMetadata(
  uri: string,
  options?: MetadataOptions
): Promise<MetadataResult> {
  return NativeModule.getMetadata(uri, options ?? null);
}

export async function getArtworkUri(
  albumId: string
): Promise<ArtworkUriResult> {
  return NativeModule.getArtworkUri(albumId);
}

export async function getArtworkBytes(
  albumId: string
): Promise<ArtworkBytesResult> {
  return NativeModule.getArtworkBytes(albumId);
}

export async function inspectMetadata(
  uri: string
): Promise<MetadataInspectionResult> {
  return NativeModule.inspectMetadata(uri);
}

export async function cancelMetadataExtraction(jobId: string): Promise<boolean> {
  return NativeModule.cancelMetadataExtraction(jobId);
}

export async function cancelAllMetadataExtraction(): Promise<boolean> {
  return NativeModule.cancelAllMetadataExtraction();
}

export async function getRecent(
  mediaType?: "audio" | "video" | "image" | "document",
  limit?: number
): Promise<(AudioItem | VideoItem | ImageItem | DocumentItem)[]> {
  const result = await NativeModule.getRecent(mediaType ?? null, limit ?? null);
  return applyPlugins(result);
}

export async function getFavorites(
  mediaType?: "audio" | "video" | "image" | "document",
  sort?: SortOptions,
  pagination?: PaginationOptions
): Promise<(AudioItem | VideoItem | ImageItem | DocumentItem)[]> {
  const result = await NativeModule.getFavorites(
    mediaType ?? null,
    sort ?? null,
    pagination ?? null
  );
  return applyPlugins(result);
}

export async function getLargestFiles(
  mediaType?: "audio" | "video" | "image" | "document",
  limit?: number
): Promise<(AudioItem | VideoItem | ImageItem | DocumentItem)[]> {
  const result = await NativeModule.getLargestFiles(mediaType ?? null, limit ?? null);
  return applyPlugins(result);
}

export async function getDuplicates(
  mediaType?: "audio" | "video" | "image" | "document"
): Promise<DuplicateItem[]> {
  return NativeModule.getDuplicates(mediaType ?? null);
}

export async function getStatistics(): Promise<MediaStoreStatistics> {
  return NativeModule.getStatistics();
}

export async function refresh(): Promise<void> {
  return NativeModule.refresh();
}

export async function checkPermissions(): Promise<PermissionStatus> {
  return NativeModule.checkPermissions();
}

export async function requestPermissions(): Promise<PermissionStatus> {
  return NativeModule.requestPermissions();
}

export function useMediaChangeEvent(
  onMediaChange?: (event: MediaChangeEvent) => void
): MediaChangeEvent | null {
  const [event, setEvent] = React.useState<MediaChangeEvent | null>(null);

  React.useEffect(() => {
    const subscription = eventEmitter.addListener("onMediaChange", (e: MediaChangeEvent) => {
      setEvent(e);
      if (onMediaChange) {
        onMediaChange(e);
      }
    });
    return () => subscription.remove();
  }, [onMediaChange]);

  return event;
}

export async function getLibrary(
  sort?: SortOptions,
  filter?: FilterOptions,
  pagination?: PaginationOptions
): Promise<LibraryResult> {
  // Neither Android nor iOS exposes a native `getLibrary`, so batch the four
  // existing queries. This keeps the documented API working on both platforms
  // with the same sorting, filtering, pagination, and plugin behavior as the
  // individual getters.
  const { audio, videos, images, documents, totalCount } =
    await getLibraryQuery({ sort, filter, pagination });
  return { audio, videos, images, documents, totalCount };
}

export async function getLibraryQuery(
  options?: LibraryQueryOptions
): Promise<LibraryQueryResult> {
  const startTime = Date.now();
  const opts = options ?? {};
  const types = opts.types ?? ["audio", "video", "image", "document"];
  const typePag = opts.typePagination ?? {};

  const results = await Promise.all([
    types.includes("audio")
      ? NativeModule.getAudio(
          opts.sort ?? null,
          opts.filter ?? null,
          typePag.audio ?? opts.pagination ?? null
        ).then((r) => applyPlugins(r))
      : Promise.resolve([] as AudioItem[]),
    types.includes("video")
      ? NativeModule.getVideos(
          opts.sort ?? null,
          opts.filter ?? null,
          typePag.video ?? opts.pagination ?? null
        ).then((r) => applyPlugins(r))
      : Promise.resolve([] as VideoItem[]),
    types.includes("image")
      ? NativeModule.getImages(
          opts.sort ?? null,
          opts.filter ?? null,
          typePag.image ?? opts.pagination ?? null
        ).then((r) => applyPlugins(r))
      : Promise.resolve([] as ImageItem[]),
    types.includes("document")
      ? NativeModule.getDocuments(
          opts.sort ?? null,
          opts.filter ?? null,
          typePag.document ?? opts.pagination ?? null
        ).then((r) => applyPlugins(r))
      : Promise.resolve([] as DocumentItem[]),
  ]);

  const [audio, videos, images, documents] = results;
  const totalCount = audio.length + videos.length + images.length + documents.length;
  const totalSize =
    audio.reduce((s: number, i: AudioItem) => s + i.size, 0) +
    videos.reduce((s: number, i: VideoItem) => s + i.size, 0) +
    images.reduce((s: number, i: ImageItem) => s + i.size, 0) +
    documents.reduce((s: number, i: DocumentItem) => s + i.size, 0);

  const result: LibraryQueryResult = {
    audio,
    videos,
    images,
    documents,
    totalCount,
    totalSize,
    queryTime: Date.now() - startTime,
  };

  if (opts.includeStatistics) {
    result.perTypeStatistics = {
      audio: {
        count: audio.length,
        totalSize: audio.reduce((s: number, i: AudioItem) => s + i.size, 0),
        totalDuration: audio.reduce((s: number, i: AudioItem) => s + i.duration, 0),
      },
      video: {
        count: videos.length,
        totalSize: videos.reduce((s: number, i: VideoItem) => s + i.size, 0),
        totalDuration: videos.reduce((s: number, i: VideoItem) => s + i.duration, 0),
      },
      image: {
        count: images.length,
        totalSize: images.reduce((s: number, i: ImageItem) => s + i.size, 0),
      },
      document: {
        count: documents.length,
        totalSize: documents.reduce((s: number, i: DocumentItem) => s + i.size, 0),
      },
    };
  }

  return result;
}

export async function getAlbumArtwork(
  albumId: string
): Promise<string | null> {
  return NativeModule.getAlbumArtwork(albumId);
}

export async function getVideoThumbnail(
  videoId: string,
  width?: number,
  height?: number
): Promise<string | null> {
  return NativeModule.getVideoThumbnail(
    videoId,
    width ?? null,
    height ?? null
  );
}

export async function getImageThumbnail(
  imageId: string,
  width?: number,
  height?: number
): Promise<string | null> {
  return NativeModule.getImageThumbnail(
    imageId,
    width ?? null,
    height ?? null
  );
}

export async function getFolderStatistics(
  folderPath?: string
): Promise<FolderStatistics[]> {
  return NativeModule.getFolderStatistics(folderPath ?? null);
}

export async function refreshIncremental(
  lastTimestamp?: number
): Promise<IncrementalChanges> {
  return NativeModule.refreshIncremental(lastTimestamp ?? null);
}

export async function getLastRefreshTimestamp(): Promise<number> {
  return NativeModule.getLastRefreshTimestamp();
}

/**
 * Get the file path for a media URI. Returns `null` when the path is not available.
 *
 * Android: content URI (`content://media/...`), `file://` URI, or an existing path.
 * iOS: `PHAsset` local identifier, `file://` URI, or an existing path.
 */
export async function getPathByUri(uri: string): Promise<string | null> {
  return NativeModule.getPathByUri(uri);
}

function toFiniteNumber(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

/**
 * Read the loudness gain tags (R128 / ReplayGain 1.0) for an audio file.
 * Returns `null` when the file cannot be read or has no gain tags.
 */
export async function getReplayGain(uri: string): Promise<ReplayGain | null> {
  const fn = NativeModule.getReplayGain;
  if (typeof fn !== "function") return null;
  const raw: unknown = await fn.call(NativeModule, uri);
  if (raw == null || typeof raw !== "object") return null;
  const data = raw as Record<string, unknown>;
  const source: ReplayGainSource | null =
    data.source === "r128" || data.source === "replaygain" ? data.source : null;
  const gain: ReplayGain = {
    trackGain: toFiniteNumber(data.trackGain),
    albumGain: toFiniteNumber(data.albumGain),
    trackPeak: toFiniteNumber(data.trackPeak),
    albumPeak: toFiniteNumber(data.albumPeak),
    source,
  };
  if (
    gain.trackGain === null &&
    gain.albumGain === null &&
    gain.trackPeak === null &&
    gain.albumPeak === null
  ) {
    return null;
  }
  return gain;
}

/**
 * Resolve the playback gain in dB from a `ReplayGain` object.
 *
 * `track` uses the track gain. `album` uses the album gain first, then the
 * track gain. `off` returns `preampDb`. Missing gain values count as 0 dB.
 */
export function resolveReplayGainDb(
  replayGain: ReplayGain | null | undefined,
  mode: ReplayGainMode = "track",
  preampDb = 0
): number {
  if (mode === "off") return preampDb;
  if (replayGain == null) return preampDb;
  const gain =
    mode === "album"
      ? replayGain.albumGain ?? replayGain.trackGain ?? 0
      : replayGain.trackGain ?? 0;
  return gain + preampDb;
}

/**
 * Read gain tags and return the playback gain in dB to apply to a file.
 * Returns `preampDb` (default 0) when the file has no gain tags.
 */
export async function getPlaybackGainDb(
  uri: string,
  mode: ReplayGainMode = "track",
  preampDb = 0
): Promise<number> {
  const replayGain = await getReplayGain(uri);
  return resolveReplayGainDb(replayGain, mode, preampDb);
}

/** Check if a file or directory exists. */
export async function fileExists(filePath: string): Promise<boolean> {
  return NativeModule.fileExists(filePath);
}

/** List the immediate children of a directory. */
export async function readDirectory(dirPath: string): Promise<Array<{name: string, path: string, isDirectory: boolean}>> {
  return NativeModule.readDirectory(dirPath);
}

/** List all files and folders below a directory, recursively. */
export async function readDirectoryRecursive(dirPath: string): Promise<Array<{name: string, path: string, isDirectory: boolean}>> {
  return NativeModule.readDirectoryRecursive(dirPath);
}

/** Get the size of a file in bytes. Returns 0 when the file does not exist. */
export async function fileSize(filePath: string): Promise<number> {
  return NativeModule.fileSize(filePath);
}

/** Create a new empty file and its parent folders. Returns the path, or "" on failure. */
export async function createFile(filePath: string): Promise<string> {
  return NativeModule.createFile(filePath);
}

/** Rename or move a file. Returns the new path, or "" on failure. */
export async function renameFile(oldPath: string, newPath: string): Promise<string> {
  return NativeModule.renameFile(oldPath, newPath);
}

/** Delete a file or folder. Folders are deleted with all contents. Returns true on success. */
export async function deleteFile(filePath: string): Promise<boolean> {
  return NativeModule.deleteFile(filePath);
}

/** Copy a file. Returns the destination path, or "" on failure. */
export async function copyFile(srcPath: string, dstPath: string): Promise<string> {
  return NativeModule.copyFile(srcPath, dstPath);
}

/** Move or rename a file. Returns the destination path, or "" on failure. */
export async function moveFile(srcPath: string, dstPath: string): Promise<string> {
  return NativeModule.moveFile(srcPath, dstPath);
}

/** Get file count, total size, folder count, and the size histogram for a directory. */
export async function getDirectoryStatistics(dirPath: string): Promise<{
  fileCount: number;
  totalSize: number;
  folderCount: number;
  histogram: {lessThan1MB: number, from1to10MB: number, from10to100MB: number, from100MBto1GB: number, greaterThan1GB: number}
}> {
  return NativeModule.getDirectoryStatistics(dirPath);
}

/** Detect a MIME type from the file extension. Unknown types return "application/octet-stream". */
export async function getMimeType(filePath: string): Promise<string> {
  return NativeModule.getMimeType(filePath);
}

/** Get the lowercase file extension from a path. */
export async function getFileExtension(filePath: string): Promise<string> {
  return NativeModule.getFileExtension(filePath);
}

/** Read a file as UTF-8 text. Returns `null` when the file cannot be read. */
export async function readFileContents(filePath: string): Promise<string | null> {
  return NativeModule.readFileContents(filePath);
}

/** Write text or bytes to a file, creating parent folders when needed. */
export async function writeFileContents(
  filePath: string,
  data: string | Uint8Array
): Promise<boolean> {
  return NativeModule.writeFileContents(filePath, data);
}

export function registerPlugin(plugin: MetadataPlugin): void {
  if (!plugin.id || !plugin.name || !plugin.version || typeof plugin.extract !== "function") {
    throw new Error("Invalid plugin: must have id, name, version, and extract function");
  }
  registeredPlugins.set(plugin.id, plugin);
}

export function unregisterPlugin(pluginId: string): boolean {
  return registeredPlugins.delete(pluginId);
}

export function getRegisteredPlugins(): MetadataPlugin[] {
  return Array.from(registeredPlugins.values());
}

async function applyPlugins<T extends AudioItem | VideoItem | ImageItem | DocumentItem>(
  items: T[]
): Promise<T[]> {
  if (registeredPlugins.size === 0) return items;

  const out: T[] = [];
  for (const item of items) {
    const copy = { ...item } as unknown as Record<string, unknown>;
    const custom: Record<string, unknown> = {};

    for (const plugin of registeredPlugins.values()) {
      try {
        const result = await plugin.extract(item);
        if (result && typeof result === "object") {
          Object.assign(custom, result);
        }
      } catch (_e) {
      }
    }

    if (Object.keys(custom).length > 0) {
      const existing = copy.customMetadata as Record<string, unknown> | undefined;
      copy.customMetadata = { ...(existing ?? {}), ...custom };
    }

    out.push(copy as unknown as T);
  }
  return out;
}
