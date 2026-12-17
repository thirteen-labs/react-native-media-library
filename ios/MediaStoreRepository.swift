import Photos
import AVFoundation
import UIKit
import ImageIO
import PDFKit
import CoreMedia
import CryptoKit

class MediaStoreRepository {
  private let imageManager = PHCachingImageManager()
  static var lastRefreshTimestamp: Double = Date().timeIntervalSince1970 * 1000
  private static var knownAssetIds: Set<String> = []
  private static var knownDocumentPaths: Set<String> = []

  // Shared caches. Bridge calls run on background queues and create a new
  // repository instance each time, so shared state is static and locked.
  private static let cacheLock = NSLock()
  private static var documentCacheItems: [[String: Any?]]?
  private static var documentCacheDate: Date = .distantPast
  private static var documentCacheRootMtime: Date?
  private static var audioMetadataCache: [String: (modified: Double, metadata: [String: Any?])] = [:]
  private static let documentCacheTTL: TimeInterval = 2.0
  private static let audioMetadataCacheLimit = 2000

  /// Reset in-memory refresh state. Called by `refresh()`.
  static func resetRefreshState() {
    knownAssetIds = []
    knownDocumentPaths = []
    lastRefreshTimestamp = Date().timeIntervalSince1970 * 1000
    invalidateDocumentCache()
    cacheLock.lock()
    audioMetadataCache.removeAll()
    cacheLock.unlock()
  }

  /// Drop the cached Documents scan. The next query rescans the folder.
  static func invalidateDocumentCache() {
    cacheLock.lock()
    documentCacheItems = nil
    documentCacheDate = .distantPast
    documentCacheRootMtime = nil
    cacheLock.unlock()
  }

  private static func storeAudioMetadataCache(key: String, modified: Double, metadata: [String: Any?]) {
    cacheLock.lock()
    if audioMetadataCache.count >= audioMetadataCacheLimit {
      audioMetadataCache.removeAll()
    }
    audioMetadataCache[key] = (modified, metadata)
    cacheLock.unlock()
  }

  // MARK: - Public PHAsset file URL helpers (replaces private KVC value(forKey:"URL"))

  /// Synchronous fallback for iOS 13-15 (private KVC) — kept for legacy sync paths only.
  /// On iOS 16+ prefer `assetFileURLAsync`.
  private func syncAssetFileURL(for asset: PHAsset) -> URL? {
    let resources = PHAssetResource.assetResources(for: asset)
    guard let resource = resources.first else { return nil }
    // Private KVC retained only for sync legacy fallback; async path uses PHContentEditingInput.
    // swiftlint:disable:next force_cast
    return (resource as AnyObject).value(forKey: "privateFileURL") as? URL
      ?? (resource as AnyObject).value(forKey: "URL") as? URL
      ?? (resource as AnyObject).value(forKey: "fileURL") as? URL
  }

  /// Public async helper — uses PHContentEditingInput.fullSizeImageURL (no private KVC).
  @available(iOS 15.0, *)
  private func asyncAssetFileURL(for asset: PHAsset) async -> URL? {
    await withCheckedContinuation { cont in
      let opts = PHContentEditingInputRequestOptions()
      opts.isNetworkAccessAllowed = true
      opts.canHandleAdjustmentData = { _ in true }
      asset.requestContentEditingInput(with: opts) { input, _ in
        if let url = input?.fullSizeImageURL {
          cont.resume(returning: url)
        } else if let avAsset = input?.avAsset as? AVURLAsset {
          cont.resume(returning: avAsset.url)
        } else {
          // Fallback to private KVC only if public input yields nil
          let resources = PHAssetResource.assetResources(for: asset)
          let url = (resources.first as AnyObject?)?.value(forKey: "URL") as? URL
          cont.resume(returning: url)
        }
      }
    }
  }

  private func filename(for asset: PHAsset) -> String {
    // Public: PHAssetResource.originalFilename vs private KVC value(forKey:"filename")
    if let name = PHAssetResource.assetResources(for: asset).first?.originalFilename, !name.isEmpty {
      return name
    }
    return (asset as AnyObject).value(forKey: "filename") as? String ?? ""
  }

  // MARK: - Audio

  func getAudio(sort: Any?, filter: Any?, pagination: Any?) -> [[String: Any?]] {
    let results = PHAsset.fetchAssets(with: .audio, options: nil)
    var items: [[String: Any?]] = []

    results.enumerateObjects { asset, _, _ in
      let metadata = self.getAudioMetadata(for: asset)
      items.append(self.mapAudioAsset(asset, metadata: metadata))
    }

    let filtered = applyItemFilter(items, filter: filter)
    return applyPagination(applySorting(filtered, sort: sort), pagination: pagination)
  }

  // MARK: - Videos

  func getVideos(sort: Any?, filter: Any?, pagination: Any?) -> [[String: Any?]] {
    let results = PHAsset.fetchAssets(with: .video, options: nil)
    var items: [[String: Any?]] = []

    results.enumerateObjects { asset, _, _ in
      items.append(self.mapVideoAsset(asset))
    }

    let filtered = applyItemFilter(items, filter: filter)
    return applyPagination(applySorting(filtered, sort: sort), pagination: pagination)
  }

  // MARK: - Images

  func getImages(sort: Any?, filter: Any?, pagination: Any?) -> [[String: Any?]] {
    let results = PHAsset.fetchAssets(with: .image, options: nil)
    var items: [[String: Any?]] = []

    results.enumerateObjects { asset, _, _ in
      let metadata = self.getImageMetadata(for: asset)
      items.append(self.mapImageAsset(asset, metadata: metadata))
    }

    let filtered = applyItemFilter(items, filter: filter)
    return applyPagination(applySorting(filtered, sort: sort), pagination: pagination)
  }

  // MARK: - Documents (iOS: files in the app's Documents folder)

  /// Supported document extensions and their MIME types. Matches the Android
  /// `MimeUtils.documentMimeTypes` list so both platforms return the same types.
  static let documentExtensionToMime: [String: String] = [
    "pdf": "application/pdf",
    "doc": "application/msword",
    "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "xls": "application/vnd.ms-excel",
    "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "ppt": "application/vnd.ms-powerpoint",
    "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    "txt": "text/plain",
    "epub": "application/epub+zip",
    "rtf": "application/rtf",
    "csv": "text/csv",
    "json": "application/json",
    "xml": "application/xml",
    "md": "text/markdown",
    "html": "text/html",
    "htm": "text/html",
    "odt": "application/vnd.oasis.opendocument.text",
    "ods": "application/vnd.oasis.opendocument.spreadsheet",
    "odp": "application/vnd.oasis.opendocument.presentation",
    "odg": "application/vnd.oasis.opendocument.graphics",
    "tar": "application/x-tar",
    "gz": "application/gzip",
    "bz2": "application/x-bzip2",
    "xz": "application/x-xz",
    "zst": "application/zstd",
    "pages": "application/x-iwork-pages-sffpages",
    "numbers": "application/x-iwork-numbers-sffnumbers",
    "key": "application/x-iwork-keynote-sffkey",
    "zip": "application/zip",
    "rar": "application/x-rar-compressed",
    "7z": "application/x-7z-compressed"
  ]

  /// Scan the app's Documents folder (recursively) for supported document files.
  /// Returns the cached scan when it is fresh and the root folder is unchanged.
  private func scanDocumentItems() -> [[String: Any?]] {
    let rootMtime = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      .flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }

    MediaStoreRepository.cacheLock.lock()
    let cachedItems = MediaStoreRepository.documentCacheItems
    let cachedDate = MediaStoreRepository.documentCacheDate
    let cachedMtime = MediaStoreRepository.documentCacheRootMtime
    MediaStoreRepository.cacheLock.unlock()

    if let items = cachedItems,
       Date().timeIntervalSince(cachedDate) < MediaStoreRepository.documentCacheTTL,
       cachedMtime == rootMtime {
      return items
    }
    return MediaStoreRepository.scanDocumentsFresh()
  }

  /// Force a Documents folder scan and replace the cache. Used by the
  /// document watcher and by `scanDocumentItems()` on a cache miss.
  @discardableResult
  static func scanDocumentsFresh() -> [[String: Any?]] {
    let fm = FileManager.default
    guard let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return [] }
    let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
    let rootMtime = (try? docsURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate

    guard let enumerator = fm.enumerator(at: docsURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
      return []
    }

    let rootPath = docsURL.standardizedFileURL.path
    var items: [[String: Any?]] = []

    for case let fileURL as URL in enumerator {
      let ext = fileURL.pathExtension.lowercased()
      guard let mime = documentExtensionToMime[ext] else { continue }
      let values = try? fileURL.resourceValues(forKeys: Set(keys))
      guard values?.isRegularFile == true else { continue }

      let path = fileURL.standardizedFileURL.path
      var relative = path.hasPrefix(rootPath) ? String(path.dropFirst(rootPath.count)) : ""
      while relative.hasPrefix("/") { relative.removeFirst() }

      let relativePath: String
      if let slash = relative.lastIndex(of: "/") {
        relativePath = String(relative[..<slash]) + "/"
      } else {
        relativePath = ""
      }

      let name = fileURL.deletingPathExtension().lastPathComponent
      let created = (values?.creationDate ?? Date()).timeIntervalSince1970 * 1000
      let modified = (values?.contentModificationDate ?? values?.creationDate ?? Date()).timeIntervalSince1970 * 1000

      items.append([
        "id": path,
        "uri": fileURL.absoluteString,
        "name": name,
        "title": name,
        "size": Double(values?.fileSize ?? 0),
        "mimeType": mime,
        "extension": ext,
        "relativePath": relativePath,
        "dateAdded": created,
        "dateModified": modified,
        "isFavorite": false
      ])
    }

    cacheLock.lock()
    documentCacheItems = items
    documentCacheDate = Date()
    documentCacheRootMtime = rootMtime
    cacheLock.unlock()

    return items
  }

  private func applyItemFilter(_ items: [[String: Any?]], filter: Any?) -> [[String: Any?]] {
    guard let f = filter as? [String: Any?] else { return items }
    let minSize = (f["minSize"] as? NSNumber)?.doubleValue
    let maxSize = (f["maxSize"] as? NSNumber)?.doubleValue
    let minDuration = (f["minDuration"] as? NSNumber)?.doubleValue
    let maxDuration = (f["maxDuration"] as? NSNumber)?.doubleValue
    let minResolution = (f["minResolution"] as? NSNumber)?.doubleValue
    let maxResolution = (f["maxResolution"] as? NSNumber)?.doubleValue
    let startDate = (f["startDate"] as? NSNumber)?.doubleValue
    let endDate = (f["endDate"] as? NSNumber)?.doubleValue
    let folder = f["folder"] as? String
    let album = f["album"] as? String
    let artist = f["artist"] as? String
    let favoritesOnly = (f["favoritesOnly"] as? Bool) ?? false
    let exts = f["extensions"] as? [String] ?? []
    let mimes = f["mimeTypes"] as? [String] ?? []
    let wantedExts = exts.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }

    return items.filter { item in
      let size = (item["size"] as? NSNumber)?.doubleValue ?? 0
      if let v = minSize, size < v { return false }
      if let v = maxSize, size > v { return false }
      if let v = minDuration {
        if let d = (item["duration"] as? NSNumber)?.doubleValue, d < v { return false }
      }
      if let v = maxDuration {
        if let d = (item["duration"] as? NSNumber)?.doubleValue, d > v { return false }
      }
      if minResolution != nil || maxResolution != nil {
        guard let w = (item["width"] as? NSNumber)?.doubleValue,
              let h = (item["height"] as? NSNumber)?.doubleValue else { return false }
        let pixels = w * h
        if let v = minResolution, pixels < v { return false }
        if let v = maxResolution, pixels > v { return false }
      }
      if let v = startDate {
        if let added = (item["dateAdded"] as? NSNumber)?.doubleValue, added < v { return false }
      }
      if let v = endDate {
        if let added = (item["dateAdded"] as? NSNumber)?.doubleValue, added > v { return false }
      }
      if let v = folder, !v.isEmpty {
        let rel = item["relativePath"] as? String ?? ""
        if !rel.hasPrefix(v) { return false }
      }
      if let v = album, !v.isEmpty {
        if (item["album"] as? String) != v { return false }
      }
      if let v = artist, !v.isEmpty {
        if (item["artist"] as? String) != v { return false }
      }
      if favoritesOnly {
        if (item["isFavorite"] as? Bool) != true { return false }
      }
      if !wantedExts.isEmpty {
        let ext = ((item["fileExtension"] as? String)
          ?? (item["extension"] as? String)
          ?? (((item["uri"] as? String) ?? "") as NSString).pathExtension).lowercased()
        if !wantedExts.contains(ext) { return false }
      }
      if !mimes.isEmpty {
        let mime = (item["mimeType"] as? String ?? "").lowercased()
        let matched = mimes.contains { pattern in
          let p = pattern.lowercased()
          if p.hasSuffix("/*") { return mime.hasPrefix(String(p.dropLast())) }
          return mime == p
        }
        if !matched { return false }
      }
      return true
    }
  }

  private func applyDocumentFilter(_ items: [[String: Any?]], filter: Any?) -> [[String: Any?]] {
    guard let filterDict = filter as? [String: Any?] else { return items }

    return items.filter { item in
      if let minSize = filterDict["minSize"] as? Double,
         let size = item["size"] as? Double, size < minSize { return false }
      if let maxSize = filterDict["maxSize"] as? Double,
         let size = item["size"] as? Double, size > maxSize { return false }
      if let startDate = filterDict["startDate"] as? Double,
         let added = item["dateAdded"] as? Double, added < startDate { return false }
      if let endDate = filterDict["endDate"] as? Double,
         let added = item["dateAdded"] as? Double, added > endDate { return false }
      if let folder = filterDict["folder"] as? String, !folder.isEmpty {
        let relativePath = item["relativePath"] as? String ?? ""
        if !documentFolderMatches(relativePath, prefix: folder) { return false }
      }
      if let exts = filterDict["extensions"] as? [String], !exts.isEmpty,
         let ext = item["extension"] as? String {
        let wanted = exts.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
        if !wanted.contains(ext.lowercased()) { return false }
      }
      if let mimes = filterDict["mimeTypes"] as? [String], !mimes.isEmpty,
         let mime = item["mimeType"] as? String {
        let matched = mimes.contains { pattern in
          if pattern.hasSuffix("/*") {
            return mime.hasPrefix(String(pattern.dropLast()))
          }
          return mime.caseInsensitiveCompare(pattern) == .orderedSame
        }
        if !matched { return false }
      }
      return true
    }
  }

  func getDocuments(sort: Any?, filter: Any?, pagination: Any?) -> [[String: Any?]] {
    let items = applyDocumentFilter(scanDocumentItems(), filter: filter)
    return applyPagination(applySorting(items, sort: sort), pagination: pagination)
  }

  /// Match a document by id/path, file URL, relative path inside Documents,
  /// or bare file name (case-insensitive).
  private func findDocument(matching raw: String) -> [String: Any?]? {
    let items = scanDocumentItems()
    if let item = items.first(where: {
      ($0["id"] as? String) == raw || ($0["uri"] as? String) == raw
    }) { return item }

    if let url = URL(string: raw), url.scheme == "file" {
      let path = url.standardizedFileURL.path
      if let item = items.first(where: { ($0["id"] as? String) == path }) { return item }
    } else if raw.contains("/") || FileManager.default.fileExists(atPath: raw) {
      let path = URL(fileURLWithPath: raw).standardizedFileURL.path
      if let item = items.first(where: { ($0["id"] as? String) == path }) { return item }
    }

    let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let decoded = trimmed.removingPercentEncoding ?? trimmed
    let relative = decoded.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard !relative.isEmpty else { return nil }
    let wantedLower = relative.lowercased()
    let nameLower = (relative as NSString).lastPathComponent.lowercased()
    return items.first(where: { item in
      let fileName = ((item["name"] as? String ?? "") + "." + (item["extension"] as? String ?? ""))
      let rel = ((item["relativePath"] as? String ?? "") + fileName)
      if rel.lowercased() == wantedLower { return true }
      return fileName.lowercased() == nameLower
    })
  }

  private func findDocument(id: String) -> [String: Any?]? {
    return findDocument(matching: id)
  }

  private func findDocument(uri: String) -> [String: Any?]? {
    return findDocument(matching: uri)
  }

  // MARK: - Albums

  func getAlbums(sort: Any?, filter: Any?, pagination: Any?) -> [[String: Any?]] {
    var albumTypes: [PHAssetCollectionType] = [.album, .smartAlbum]
    if let filterDict = filter as? [String: Any?],
       let favoritesOnly = filterDict["favoritesOnly"] as? Bool, favoritesOnly {
      albumTypes = [.smartAlbum]
    }

    var items: [[String: Any?]] = []
    var seen = Set<String>()

    for type in albumTypes {
      let collections = PHAssetCollection.fetchAssetCollections(with: type, options: nil)
      collections.enumerateObjects { collection, _, _ in
        let id = collection.localIdentifier
        if seen.contains(id) { return }
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.audio.rawValue)

        let assets = PHAsset.fetchAssets(in: collection, options: fetchOptions)
        if assets.count > 0 {
          seen.insert(id)
          var artist = ""
          if let first = assets.firstObject {
            let meta = self.getAudioMetadata(for: first)
            artist = meta["artist"] as? String ?? ""
          }
          items.append([
            "id": id,
            "title": collection.localizedTitle ?? "",
            "artist": artist,
            "songCount": assets.count,
            "duration": self.calculateTotalDuration(assets: assets),
            "artworkUri": self.getAlbumArtworkUri(collection: collection),
            "dateAdded": (collection.startDate ?? Date()).timeIntervalSince1970 * 1000,
            "year": collection.startDate?.year
          ])
        }
      }
    }

    let filtered = applyItemFilter(items, filter: filter)
    return applyPagination(applySorting(filtered, sort: sort), pagination: pagination)
  }

  // MARK: - Artists

  func getArtists(sort: Any?, pagination: Any?) -> [[String: Any?]] {
    let results = PHAsset.fetchAssets(with: .audio, options: nil)
    var artistMap: [String: [String: Any?]] = [:]
    var albumsByArtist: [String: Set<String>] = [:]

    results.enumerateObjects { asset, _, _ in
      let meta = self.getAudioMetadata(for: asset)
      let artist = (meta["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown Artist"
      let album = meta["album"] as? String ?? ""
      let durationMs = Double(Int(asset.duration * 1000))
      if var existing = artistMap[artist] {
        existing["songCount"] = (existing["songCount"] as? Int ?? 0) + 1
        existing["duration"] = (existing["duration"] as? Double ?? 0) + durationMs
        artistMap[artist] = existing
      } else {
        artistMap[artist] = [
          "id": artist,
          "name": artist,
          "albumCount": 0,
          "songCount": 1,
          "duration": durationMs,
          "dateAdded": (asset.creationDate ?? Date()).timeIntervalSince1970 * 1000
        ]
      }
      if !album.isEmpty {
        albumsByArtist[artist, default: []].insert(album)
      }
    }

    var items = Array(artistMap.values)
    for i in items.indices {
      let name = items[i]["name"] as? String ?? ""
      items[i]["albumCount"] = albumsByArtist[name]?.count ?? 0
    }
    return applyPagination(applySorting(items, sort: sort), pagination: pagination)
  }

  // MARK: - Genres

  func getGenres(sort: Any?, pagination: Any?) -> [[String: Any?]] {
    let results = PHAsset.fetchAssets(with: .audio, options: nil)
    var genreMap: [String: [String: Any?]] = [:]

    results.enumerateObjects { asset, _, _ in
      let meta = self.getAudioMetadata(for: asset)
      let genre = (meta["genre"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown"
      let durationMs = Double(Int(asset.duration * 1000))
      if var existing = genreMap[genre] {
        existing["songCount"] = (existing["songCount"] as? Int ?? 0) + 1
        existing["duration"] = (existing["duration"] as? Double ?? 0) + durationMs
        genreMap[genre] = existing
      } else {
        genreMap[genre] = [
          "id": genre,
          "name": genre,
          "songCount": 1,
          "duration": durationMs
        ]
      }
    }

    let items = Array(genreMap.values)
    return applyPagination(applySorting(items, sort: sort), pagination: pagination)
  }

  // MARK: - Playlists (iOS: .m3u/.m3u8/.pls files in the app's Documents folder)

  private static let playlistExtensions: Set<String> = ["m3u", "m3u8", "pls"]

  /// Scan the app's Documents folder for playlist files and count the tracks
  /// that resolve to files in the app sandbox.
  private func scanPlaylistFiles() -> [[String: Any?]] {
    let fm = FileManager.default
    guard let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return [] }
    let keys: [URLResourceKey] = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey]
    guard let enumerator = fm.enumerator(at: docsURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
      return []
    }

    let rootPath = docsURL.standardizedFileURL.path
    var allFiles: [(url: URL, values: URLResourceValues?)] = []
    var byPath: [String: URL] = [:]
    var byName: [String: URL] = [:]

    for case let fileURL as URL in enumerator {
      let values = try? fileURL.resourceValues(forKeys: Set(keys))
      guard values?.isRegularFile == true else { continue }
      let path = fileURL.standardizedFileURL.path
      allFiles.append((fileURL, values))
      byPath[path] = fileURL
      var relative = path.hasPrefix(rootPath) ? String(path.dropFirst(rootPath.count)) : path
      while relative.hasPrefix("/") { relative.removeFirst() }
      byPath[relative] = fileURL
      byName[fileURL.lastPathComponent.lowercased()] = fileURL
    }

    var items: [[String: Any?]] = []
    for entry in allFiles {
      let fileURL = entry.url
      let ext = fileURL.pathExtension.lowercased()
      guard MediaStoreRepository.playlistExtensions.contains(ext) else { continue }
      let values = entry.values
      let tracks = playlistTrackDurations(for: fileURL, byPath: byPath, byName: byName)
      let name = fileURL.deletingPathExtension().lastPathComponent
      let created = (values?.creationDate ?? Date()).timeIntervalSince1970 * 1000
      let modified = (values?.contentModificationDate ?? values?.creationDate ?? Date()).timeIntervalSince1970 * 1000

      items.append([
        "id": fileURL.standardizedFileURL.path,
        "name": name,
        "songCount": tracks.count,
        "duration": tracks.reduce(0.0) { $0 + $1 },
        "dateAdded": created,
        "dateModified": modified
      ])
    }
    return items
  }

  /// Resolve playlist entries to files and return their duration in ms.
  private func playlistTrackDurations(for url: URL, byPath: [String: URL], byName: [String: URL]) -> [Double] {
    let entries: [(path: String, lengthMs: Double?)]
    if url.pathExtension.lowercased() == "pls" {
      entries = parsePlsPlaylist(url)
    } else {
      entries = parseM3uPlaylist(url)
    }

    var durations: [Double] = []
    let baseDir = url.deletingLastPathComponent()
    for entry in entries {
      guard let trackURL = resolvePlaylistEntry(entry.path, baseDir: baseDir, byPath: byPath, byName: byName) else { continue }
      if let known = entry.lengthMs {
        durations.append(known)
      } else {
        durations.append(trackDurationMs(trackURL) ?? 0.0)
      }
    }
    return durations
  }

  private func resolvePlaylistEntry(_ raw: String, baseDir: URL, byPath: [String: URL], byName: [String: URL]) -> URL? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let fm = FileManager.default
    var candidates: [URL] = []
    if let candidate = URL(string: trimmed), candidate.isFileURL {
      candidates.append(candidate)
    } else if trimmed.hasPrefix("/") {
      candidates.append(URL(fileURLWithPath: trimmed))
    } else {
      candidates.append(baseDir.appendingPathComponent(trimmed))
      if let exact = byPath[trimmed] { candidates.append(exact) }
      let decoded = trimmed.removingPercentEncoding ?? trimmed
      if let exact = byPath[decoded] { candidates.append(exact) }
      let name = (decoded as NSString).lastPathComponent
      if let match = byName[name.lowercased()] { candidates.append(match) }
    }
    for candidate in candidates {
      let path = candidate.standardizedFileURL.path
      if fm.fileExists(atPath: path) {
        return byPath[path] ?? URL(fileURLWithPath: path)
      }
    }
    return nil
  }

  private func readPlaylistText(_ url: URL) -> String? {
    if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
    if let data = try? Data(contentsOf: url) { return String(data: data, encoding: .isoLatin1) }
    return nil
  }

  /// Parse M3U/M3U8. `#EXTINF:<seconds>,<title>` gives the track length.
  private func parseM3uPlaylist(_ url: URL) -> [(path: String, lengthMs: Double?)] {
    guard let text = readPlaylistText(url) else { return [] }
    var entries: [(path: String, lengthMs: Double?)] = []
    var pendingDuration: Double?
    for rawLine in text.components(separatedBy: .newlines) {
      let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
      if line.isEmpty { continue }
      if line.hasPrefix("#") {
        if line.uppercased().hasPrefix("#EXTINF:") {
          let body = String(line.dropFirst("#EXTINF:".count))
          let secondsText = body.split(separator: ",", maxSplits: 1).first.map(String.init) ?? ""
          if let seconds = Double(secondsText.trimmingCharacters(in: .whitespaces)), seconds >= 0 {
            pendingDuration = seconds * 1000
          }
        }
        continue
      }
      entries.append((path: line, lengthMs: pendingDuration))
      pendingDuration = nil
    }
    return entries
  }

  /// Parse PLS: `FileN=<path>` with optional `LengthN=<seconds>`.
  private func parsePlsPlaylist(_ url: URL) -> [(path: String, lengthMs: Double?)] {
    guard let text = readPlaylistText(url) else { return [] }
    var files: [Int: String] = [:]
    var lengths: [Int: Double] = [:]
    for rawLine in text.components(separatedBy: .newlines) {
      let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let eq = line.firstIndex(of: "=") else { continue }
      let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
      let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
      if key.hasPrefix("file"), let number = Int(key.dropFirst(4)) {
        files[number] = value
      } else if key.hasPrefix("length"), let number = Int(key.dropFirst(6)) {
        if let seconds = Double(value), seconds >= 0 { lengths[number] = seconds * 1000 }
      }
    }
    var entries: [(path: String, lengthMs: Double?)] = []
    for number in files.keys.sorted() {
      guard let path = files[number] else { continue }
      entries.append((path: path, lengthMs: lengths[number]))
    }
    return entries
  }

  private func trackDurationMs(_ url: URL) -> Double? {
    let seconds = AVURLAsset(url: url).duration.seconds
    return seconds.isFinite ? seconds * 1000 : nil
  }

  func getPlaylists(sort: Any?, pagination: Any?) -> [[String: Any?]] {
    let items = scanPlaylistFiles()
    return applyPagination(applySorting(items, sort: sort), pagination: pagination)
  }

  // MARK: - Folders (iOS: group app Documents files by relativePath, like Android)

  private static let rootFolderPath = "/"

  /// Map a document `relativePath` to a folder path. Root files use `"/"`.
  private func folderPathFor(_ relativePath: String) -> String {
    return relativePath.isEmpty ? MediaStoreRepository.rootFolderPath : relativePath
  }

  private func folderName(for path: String) -> String {
    if path == MediaStoreRepository.rootFolderPath { return "Documents" }
    let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
    return trimmed.split(separator: "/").last.map(String.init) ?? trimmed
  }

  private func documentFolderMatches(_ relativePath: String, prefix: String) -> Bool {
    if prefix == MediaStoreRepository.rootFolderPath { return relativePath.isEmpty }
    return relativePath.hasPrefix(prefix)
  }

  func getFolders(sort: Any?, filter: Any?, pagination: Any?) -> [[String: Any?]] {
    var folderMap: [String: [String: Any?]] = [:]

    for item in applyDocumentFilter(scanDocumentItems(), filter: filter) {
      let relative = item["relativePath"] as? String ?? ""
      let path = folderPathFor(relative)
      let size = (item["size"] as? NSNumber)?.doubleValue ?? 0
      if var folder = folderMap[path] {
        folder["fileCount"] = (folder["fileCount"] as? Int ?? 0) + 1
        folder["totalSize"] = (folder["totalSize"] as? Double ?? 0) + size
        folderMap[path] = folder
      } else {
        folderMap[path] = [
          "id": path,
          "name": folderName(for: path),
          "path": path,
          "fileCount": 1,
          "totalSize": size
        ]
      }
    }

    return applyPagination(applySorting(Array(folderMap.values), sort: sort), pagination: pagination)
  }

  // MARK: - Folder Statistics

  func getFolderStatistics(folderPath: String?) -> [[String: Any?]] {
    var folderMap: [String: [String: Any?]] = [:]

    for item in scanDocumentItems() {
      let relative = item["relativePath"] as? String ?? ""
      if let prefix = folderPath, !prefix.isEmpty, !documentFolderMatches(relative, prefix: prefix) { continue }
      let path = folderPathFor(relative)

      let size = (item["size"] as? NSNumber)?.doubleValue ?? 0
      let mime = (item["mimeType"] as? String ?? "").lowercased()

      if var folder = folderMap[path] {
        folder["fileCount"] = (folder["fileCount"] as? Int ?? 0) + 1
        folder["totalSize"] = (folder["totalSize"] as? Double ?? 0) + size
        var histogram = folder["histogram"] as? [String: Int] ?? [:]
        incrementHistogram(&histogram, size: size)
        folder["histogram"] = histogram
        var breakdown = folder["mediaTypeBreakdown"] as? [String: Int] ?? [:]
        incrementBreakdown(&breakdown, mime: mime)
        folder["mediaTypeBreakdown"] = breakdown
        folderMap[path] = folder
      } else {
        var histogram = [
          "lessThan1MB": 0, "from1to10MB": 0,
          "from10to100MB": 0, "from100MBto1GB": 0, "greaterThan1GB": 0
        ]
        incrementHistogram(&histogram, size: size)
        var breakdown = ["audio": 0, "video": 0, "image": 0, "document": 0]
        incrementBreakdown(&breakdown, mime: mime)
        folderMap[path] = [
          "id": path,
          "name": folderName(for: path),
          "path": path,
          "fileCount": 1,
          "totalSize": size,
          "histogram": histogram,
          "mediaTypeBreakdown": breakdown,
          "averageFileSize": 0.0
        ]
      }
    }

    return folderMap.values.map { folder in
      var out = folder
      let count = out["fileCount"] as? Int ?? 0
      let total = out["totalSize"] as? Double ?? 0
      out["averageFileSize"] = count > 0 ? total / Double(count) : 0.0
      return out
    }
  }

  private func incrementHistogram(_ histogram: inout [String: Int], size: Double) {
    if size < 1_048_576 { histogram["lessThan1MB", default: 0] += 1 }
    else if size < 10_485_760 { histogram["from1to10MB", default: 0] += 1 }
    else if size < 104_857_600 { histogram["from10to100MB", default: 0] += 1 }
    else if size < 1_073_741_824 { histogram["from100MBto1GB", default: 0] += 1 }
    else { histogram["greaterThan1GB", default: 0] += 1 }
  }

  private func incrementBreakdown(_ breakdown: inout [String: Int], mime: String) {
    if mime.hasPrefix("audio/") { breakdown["audio", default: 0] += 1 }
    else if mime.hasPrefix("video/") { breakdown["video", default: 0] += 1 }
    else if mime.hasPrefix("image/") { breakdown["image", default: 0] += 1 }
    else { breakdown["document", default: 0] += 1 }
  }

  // MARK: - Incremental Refresh

  func refreshIncremental(lastTimestamp: Double?) -> [String: Any?] {
    let since = lastTimestamp ?? MediaStoreRepository.lastRefreshTimestamp
    let sinceDate = Date(timeIntervalSince1970: since / 1000)
    var addedItems: [[String: Any?]] = []
    var modifiedItems: [[String: Any?]] = []
    var removedIds: [String] = []

    let fetchOptions = PHFetchOptions()
    fetchOptions.predicate = NSPredicate(format: "modificationDate >= %@", sinceDate as NSDate)

    let audioResult = PHAsset.fetchAssets(with: .audio, options: fetchOptions)
    let videoResult = PHAsset.fetchAssets(with: .video, options: fetchOptions)
    let imageResult = PHAsset.fetchAssets(with: .image, options: fetchOptions)

    for result in [audioResult, videoResult, imageResult] {
      result.enumerateObjects { asset, _, _ in
        guard let item = self.mapAsset(asset) else { return }
        if MediaStoreRepository.knownAssetIds.contains(asset.localIdentifier) {
          modifiedItems.append(item)
        } else {
          addedItems.append(item)
          MediaStoreRepository.knownAssetIds.insert(asset.localIdentifier)
        }
      }
    }

    // Documents in the app's Documents folder.
    let documents = scanDocumentItems()
    var currentDocPaths = Set<String>()
    for item in documents {
      guard let path = item["id"] as? String else { continue }
      currentDocPaths.insert(path)
      if MediaStoreRepository.knownDocumentPaths.contains(path) {
        let modified = (item["dateModified"] as? NSNumber)?.doubleValue ?? 0
        if modified >= since { modifiedItems.append(item) }
      } else {
        addedItems.append(item)
        MediaStoreRepository.knownDocumentPaths.insert(path)
      }
    }
    removedIds.append(contentsOf: MediaStoreRepository.knownDocumentPaths.subtracting(currentDocPaths))

    // Removed photos: only for asset identifiers seen in earlier refreshes.
    var present = Set<String>()
    for type in [PHAssetMediaType.audio, PHAssetMediaType.video, PHAssetMediaType.image] {
      let all = PHAsset.fetchAssets(with: type, options: nil)
      all.enumerateObjects { asset, _, _ in present.insert(asset.localIdentifier) }
    }
    removedIds.append(contentsOf: MediaStoreRepository.knownAssetIds.subtracting(present))
    MediaStoreRepository.knownAssetIds = MediaStoreRepository.knownAssetIds.intersection(present)
    MediaStoreRepository.knownDocumentPaths = currentDocPaths

    MediaStoreRepository.lastRefreshTimestamp = Date().timeIntervalSince1970 * 1000

    return [
      "added": addedItems.count,
      "modified": modifiedItems.count,
      "removed": removedIds.count,
      "timestamp": MediaStoreRepository.lastRefreshTimestamp,
      "addedItems": addedItems,
      "modifiedItems": modifiedItems,
      "removedIds": removedIds
    ]
  }

  // MARK: - Search

  func search(options: [String: Any?]) -> [String: Any?] {
    let query = (options["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else {
      return ["audio": [], "videos": [], "images": [], "documents": [], "totalCount": 0, "query": query]
    }

    let types = options["types"] as? [String] ?? ["audio", "video", "image", "document"]
    let filter: Any? = options["filter"] ?? nil
    let sort: Any? = options["sort"] ?? nil
    let pagination: Any? = options["pagination"] ?? nil
    let lowered = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)

    func matches(_ item: [String: Any?]) -> Bool {
      let title = (item["title"] as? String ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      if title.contains(lowered) { return true }
      let name = (item["name"] as? String ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      if name.contains(lowered) { return true }
      if let uri = item["uri"] as? String {
        let filename = (uri as NSString).lastPathComponent.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if filename.contains(lowered) { return true }
      }
      let displayName = (item["displayName"] as? String ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      return displayName.contains(lowered)
    }

    func finish(_ items: [[String: Any?]]) -> [[String: Any?]] {
      let matched = self.applyItemFilter(items.filter(matches), filter: filter)
      return self.applyPagination(self.applySorting(matched, sort: sort), pagination: pagination)
    }

    var audioItems: [[String: Any?]] = []
    var videoItems: [[String: Any?]] = []
    var imageItems: [[String: Any?]] = []
    var documentItems: [[String: Any?]] = []

    if types.contains("audio") {
      let results = PHAsset.fetchAssets(with: .audio, options: nil)
      results.enumerateObjects { asset, _, _ in
        let metadata = self.getAudioMetadata(for: asset)
        audioItems.append(self.mapAudioAsset(asset, metadata: metadata))
      }
      audioItems = finish(audioItems)
    }

    if types.contains("video") {
      let results = PHAsset.fetchAssets(with: .video, options: nil)
      results.enumerateObjects { asset, _, _ in
        videoItems.append(self.mapVideoAsset(asset))
      }
      videoItems = finish(videoItems)
    }

    if types.contains("image") {
      let results = PHAsset.fetchAssets(with: .image, options: nil)
      results.enumerateObjects { asset, _, _ in
        let metadata = self.getImageMetadata(for: asset)
        imageItems.append(self.mapImageAsset(asset, metadata: metadata))
      }
      imageItems = finish(imageItems)
    }

    if types.contains("document") {
      documentItems = finish(scanDocumentItems())
    }

    let totalCount = audioItems.count + videoItems.count + imageItems.count + documentItems.count

    return [
      "audio": audioItems,
      "videos": videoItems,
      "images": imageItems,
      "documents": documentItems,
      "totalCount": totalCount,
      "query": query
    ]
  }

  // MARK: - Lookups

  func getById(mediaType: String, id: String) -> [String: Any?]? {
    if mediaType == "document" { return findDocument(id: id) }
    let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
    guard let asset = fetchResult.firstObject else { return nil }

    switch mediaType {
    case "audio":
      let metadata = getAudioMetadata(for: asset)
      return mapAudioAsset(asset, metadata: metadata)
    case "video":
      return mapVideoAsset(asset)
    case "image":
      let metadata = getImageMetadata(for: asset, includeCameraDetails: true)
      return mapImageAsset(asset, metadata: metadata)
    default:
      return nil
    }
  }

  private func mapAsset(_ asset: PHAsset) -> [String: Any?]? {
    switch asset.mediaType {
    case .audio:
      let metadata = getAudioMetadata(for: asset)
      return mapAudioAsset(asset, metadata: metadata)
    case .video:
      return mapVideoAsset(asset)
    case .image:
      let metadata = getImageMetadata(for: asset)
      return mapImageAsset(asset, metadata: metadata)
    default:
      return nil
    }
  }

  func getByUri(uri: String) -> [String: Any?]? {
    if let document = findDocument(uri: uri) { return document }
    // Try a PHAsset local identifier first.
    let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [uri], options: nil)
    if let asset = fetchResult.firstObject {
      return mapAsset(asset)
    }
    // Media item `uri` values on iOS are original file names. Match them
    // case-insensitively, including the file name part of a path or file URL.
    let raw: String
    if let url = URL(string: uri), url.isFileURL {
      raw = url.lastPathComponent
    } else {
      raw = (uri as NSString).lastPathComponent
    }
    let wanted = raw.removingPercentEncoding ?? raw
    guard !wanted.isEmpty else { return nil }
    for type in [PHAssetMediaType.audio, PHAssetMediaType.video, PHAssetMediaType.image] {
      let results = PHAsset.fetchAssets(with: type, options: nil)
      var match: PHAsset?
      results.enumerateObjects { asset, _, stop in
        let original = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? ""
        if original.caseInsensitiveCompare(wanted) == .orderedSame {
          match = asset
          stop.pointee = true
        }
      }
      if let asset = match { return mapAsset(asset) }
    }
    return nil
  }

  func getPathByUri(uri: String) -> String? {
    // Try as file URL first
    if let fileURL = URL(string: uri), fileURL.scheme == "file" {
      return fileURL.path
    }
    // Try as PHAsset local identifier
    let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [uri], options: nil)
    guard let asset = fetchResult.firstObject else {
      // Fallback: try the local identifier as a path
      if FileManager.default.fileExists(atPath: uri) { return uri }
      return nil
    }
    if let url = syncAssetFileURL(for: asset) {
      return url.path
    }
    if FileManager.default.fileExists(atPath: uri) { return uri }
    return nil
  }

  // MARK: - Detailed Metadata

  func getDetailedMetadata(mediaType: String, id: String) -> [String: Any?]? {
    if FileManager.default.fileExists(atPath: id) || URL(string: id)?.scheme == "file" {
      return getDetailedMetadataByUri(uri: id)
    }
    if mediaType == "document" {
      guard let doc = findDocument(id: id), let path = doc["id"] as? String else { return nil }
      return getDetailedMetadataByUri(uri: path)
    }
    let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
    guard let asset = fetchResult.firstObject else { return nil }

    let resources = PHAssetResource.assetResources(for: asset)
    guard let resource = resources.first else { return nil }
    guard let url = syncAssetFileURL(for: asset) else { return nil }

    let assetMediaType: String = {
      switch asset.mediaType {
      case .audio: return "audio"
      case .video: return "video"
      case .image: return "image"
      default: return "document"
      }
    }()
    let resolvedMediaType = (mediaType != assetMediaType) ? assetMediaType : mediaType
    let mime = resource.uniformTypeIdentifier ?? mimeTypeFromExtension(url.pathExtension)

    return extractMetadata(for: url, mediaType: resolvedMediaType, mimeType: mime)
  }

  func getDetailedMetadataByUri(uri: String) -> [String: Any?]? {
    var resolvedUrl: URL?
    var resolvedMediaType: String?
    var resolvedMime: String?

    if let candidate = URL(string: uri), candidate.scheme == "file" {
      resolvedUrl = candidate
      resolvedMime = mimeTypeFromExtension(candidate.pathExtension)
      resolvedMediaType = mediaTypeFromExtension(candidate.pathExtension)
    } else if URL(string: uri)?.scheme == nil {
      // Plain filesystem path or a PHAsset local identifier (no scheme).
      let fileCandidate = URL(fileURLWithPath: uri)
      if FileManager.default.fileExists(atPath: fileCandidate.path) {
        resolvedUrl = fileCandidate
        resolvedMime = mimeTypeFromExtension(fileCandidate.pathExtension)
        resolvedMediaType = mediaTypeFromExtension(fileCandidate.pathExtension)
      } else {
        // Treat as a PHAsset local identifier.
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [uri], options: nil)
        guard let asset = fetchResult.firstObject else { return nil }
        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = resources.first else { return nil }
        guard let url = syncAssetFileURL(for: asset) else { return nil }
        resolvedUrl = url
        resolvedMime = resource.uniformTypeIdentifier ?? mimeTypeFromExtension(url.pathExtension)
        resolvedMediaType = {
          switch asset.mediaType {
          case .audio: return "audio"
          case .video: return "video"
          case .image: return "image"
          default: return "document"
          }
        }()
      }
    }

    guard let url = resolvedUrl else { return nil }
    let mediaType = resolvedMediaType ?? "document"
    let mime = resolvedMime ?? ""

    return extractMetadata(for: url, mediaType: mediaType, mimeType: mime)
  }

  // MARK: - Modern async variants (iOS 16+ AVAsyncProperty)

  @available(iOS 16.0, *)
  func getDetailedMetadataAsync(mediaType: String, id: String) async -> [String: Any?]? {
    if mediaType == "document" || FileManager.default.fileExists(atPath: id) || URL(string: id)?.scheme == "file" {
      var resolvedId = id
      if !FileManager.default.fileExists(atPath: id), URL(string: id)?.scheme != "file" {
        guard let doc = findDocument(id: id), let path = doc["id"] as? String else { return nil }
        resolvedId = path
      }
      let url: URL
      if let candidate = URL(string: resolvedId), candidate.scheme == "file" {
        url = candidate
      } else {
        url = URL(fileURLWithPath: resolvedId)
      }
      let mime = documentExtensionToMime[url.pathExtension.lowercased()] ?? mimeTypeFromExtension(url.pathExtension)
      return await extractMetadataAsync(for: url, mediaType: "document", mimeType: mime)
    }
    let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
    guard let asset = fetchResult.firstObject else { return nil }
    let resources = PHAssetResource.assetResources(for: asset)
    guard let resource = resources.first else { return nil }
    guard let url = await asyncAssetFileURL(for: asset) ?? syncAssetFileURL(for: asset) else { return nil }
    let assetMediaType: String = {
      switch asset.mediaType {
      case .audio: return "audio"
      case .video: return "video"
      case .image: return "image"
      default: return "document"
      }
    }()
    let resolvedMediaType = (mediaType != assetMediaType) ? assetMediaType : mediaType
    let mime = resource.uniformTypeIdentifier ?? mimeTypeFromExtension(url.pathExtension)
    return await extractMetadataAsync(for: url, mediaType: resolvedMediaType, mimeType: mime)
  }

  @available(iOS 16.0, *)
  func getDetailedMetadataByUriAsync(uri: String) async -> [String: Any?]? {
    var resolvedUrl: URL?
    var resolvedMediaType: String?
    var resolvedMime: String?
    if let candidate = URL(string: uri), candidate.scheme == "file" {
      resolvedUrl = candidate
      resolvedMime = mimeTypeFromExtension(candidate.pathExtension)
      resolvedMediaType = mediaTypeFromExtension(candidate.pathExtension)
    } else if URL(string: uri)?.scheme == nil {
      let fileCandidate = URL(fileURLWithPath: uri)
      if FileManager.default.fileExists(atPath: fileCandidate.path) {
        resolvedUrl = fileCandidate
        resolvedMime = mimeTypeFromExtension(fileCandidate.pathExtension)
        resolvedMediaType = mediaTypeFromExtension(fileCandidate.pathExtension)
      } else {
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [uri], options: nil)
        guard let asset = fetchResult.firstObject else { return nil }
        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = resources.first else { return nil }
        guard let url = await asyncAssetFileURL(for: asset) ?? syncAssetFileURL(for: asset) else { return nil }
        resolvedUrl = url
        resolvedMime = resource.uniformTypeIdentifier ?? mimeTypeFromExtension(url.pathExtension)
        resolvedMediaType = {
          switch asset.mediaType {
          case .audio: return "audio"
          case .video: return "video"
          case .image: return "image"
          default: return "document"
          }
        }()
      }
    }
    guard let url = resolvedUrl else { return nil }
    let mediaType = resolvedMediaType ?? "document"
    let mime = resolvedMime ?? ""
    return await extractMetadataAsync(for: url, mediaType: mediaType, mimeType: mime)
  }

  // MARK: - Recent

  func getRecent(mediaType: String?, limit: Int?) -> [[String: Any?]] {
    let actualLimit = limit ?? 50
    let types = mediaType != nil ? [mediaType!] : ["audio", "video", "image", "document"]
    var items: [[String: Any?]] = []

    if types.contains("audio") {
      let results = PHAsset.fetchAssets(with: .audio, options: nil)
      results.enumerateObjects { asset, _, _ in
        let metadata = self.getAudioMetadata(for: asset)
        items.append(self.mapAudioAsset(asset, metadata: metadata))
      }
    }
    if types.contains("video") {
      let results = PHAsset.fetchAssets(with: .video, options: nil)
      results.enumerateObjects { asset, _, _ in items.append(self.mapVideoAsset(asset)) }
    }
    if types.contains("image") {
      let results = PHAsset.fetchAssets(with: .image, options: nil)
      results.enumerateObjects { asset, _, _ in
        let metadata = self.getImageMetadata(for: asset)
        items.append(self.mapImageAsset(asset, metadata: metadata))
      }
    }
    if types.contains("document") {
      items.append(contentsOf: scanDocumentItems())
    }

    let recentSort: [String: Any?] = ["field": "dateAdded", "order": "desc"]
    let sorted = applySorting(items, sort: recentSort)
    return Array(sorted.prefix(actualLimit))
  }

  // MARK: - Favorites

  func getFavorites(mediaType: String?, sort: Any?, pagination: Any?) -> [[String: Any?]] {
    let types = mediaType != nil ? [mediaType!] : ["audio", "video", "image", "document"]
    var items: [[String: Any?]] = []

    func collect(_ type: PHAssetMediaType) {
      let fetchOptions = PHFetchOptions()
      fetchOptions.predicate = NSPredicate(format: "favorite == YES")
      let results = PHAsset.fetchAssets(with: type, options: fetchOptions)
      results.enumerateObjects { asset, _, _ in
        switch asset.mediaType {
        case .audio:
          let metadata = self.getAudioMetadata(for: asset)
          items.append(self.mapAudioAsset(asset, metadata: metadata))
        case .video:
          items.append(self.mapVideoAsset(asset))
        case .image:
          let metadata = self.getImageMetadata(for: asset)
          items.append(self.mapImageAsset(asset, metadata: metadata))
        default:
          break
        }
      }
    }

    if types.contains("audio") { collect(.audio) }
    if types.contains("video") { collect(.video) }
    if types.contains("image") { collect(.image) }
    // Documents in the app's Documents folder have no favorite flag (all false),
    // so no document items are returned here.

    return applyPagination(applySorting(items, sort: sort), pagination: pagination)
  }

  // MARK: - Largest Files

  func getLargestFiles(mediaType: String?, limit: Int?) -> [[String: Any?]] {
    let actualLimit = limit ?? 50
    let types = mediaType != nil ? [mediaType!] : ["audio", "video", "image", "document"]
    var items: [[String: Any?]] = []

    if types.contains("audio") {
      let results = PHAsset.fetchAssets(with: .audio, options: nil)
      results.enumerateObjects { asset, _, _ in
        let metadata = self.getAudioMetadata(for: asset)
        items.append(self.mapAudioAsset(asset, metadata: metadata))
      }
    }
    if types.contains("video") {
      let results = PHAsset.fetchAssets(with: .video, options: nil)
      results.enumerateObjects { asset, _, _ in items.append(self.mapVideoAsset(asset)) }
    }
    if types.contains("image") {
      let results = PHAsset.fetchAssets(with: .image, options: nil)
      results.enumerateObjects { asset, _, _ in
        let metadata = self.getImageMetadata(for: asset)
        items.append(self.mapImageAsset(asset, metadata: metadata))
      }
    }
    if types.contains("document") {
      items.append(contentsOf: scanDocumentItems())
    }

    let sizeSort: [String: Any?] = ["field": "fileSize", "order": "desc"]
    let sorted = applySorting(items, sort: sizeSort)
    return Array(sorted.prefix(actualLimit))
  }

  // MARK: - Duplicates

  func getDuplicates(mediaType: String?) -> [[String: Any?]] {
    // Same type coverage as Android: audio, video, image (no documents).
    let types = mediaType != nil ? [mediaType!] : ["audio", "video", "image"]
    var bySize: [Int64: [URL]] = [:]

    func addAssets(_ type: PHAssetMediaType) {
      let results = PHAsset.fetchAssets(with: type, options: nil)
      results.enumerateObjects { asset, _, _ in
        let size = self.getAssetFileSize(asset)
        guard size > 0, let url = self.syncAssetFileURL(for: asset) else { return }
        bySize[Int64(size), default: []].append(url)
      }
    }

    if types.contains("audio") { addAssets(.audio) }
    if types.contains("video") { addAssets(.video) }
    if types.contains("image") { addAssets(.image) }
    if types.contains("document") {
      // Documents are not part of duplicate detection on Android either.
      return []
    }

    var duplicates: [[String: Any?]] = []
    for (size, urls) in bySize where urls.count >= 2 {
      var byHash: [String: Int] = [:]
      for url in urls {
        guard let hash = md5File(url) else { continue }
        byHash[hash, default: 0] += 1
      }
      for (hash, count) in byHash where count >= 2 {
        duplicates.append([
          "fileHash": hash,
          "count": count,
          "totalSize": Double(size) * Double(count)
        ])
      }
    }

    return duplicates.sorted {
      ($0["count"] as? Int ?? 0) > ($1["count"] as? Int ?? 0)
    }
  }

  private func md5File(_ url: URL) -> String? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer {
      if #available(iOS 13.4, *) { try? handle.close() }
      else { handle.closeFile() }
    }
    var hasher = Insecure.MD5()
    while true {
      let data: Data?
      if #available(iOS 13.4, *) {
        data = try? handle.read(upToCount: 64 * 1024)
      } else {
        data = handle.readData(ofLength: 64 * 1024)
      }
      guard let chunk = data, !chunk.isEmpty else { break }
      hasher.update(data: chunk)
    }
    let digest = hasher.finalize()
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  // MARK: - Statistics

  func getStatistics() -> [String: Any?] {
    let audioResult = PHAsset.fetchAssets(with: .audio, options: nil)
    let videoResult = PHAsset.fetchAssets(with: .video, options: nil)
    let imageResult = PHAsset.fetchAssets(with: .image, options: nil)

    var totalDuration: Double = 0

    audioResult.enumerateObjects { asset, _, _ in
      totalDuration += asset.duration
    }

    videoResult.enumerateObjects { asset, _, _ in
      totalDuration += asset.duration
    }

    let documents = scanDocumentItems()
    let documentSize = documents.reduce(0.0) { $0 + ((($1["size"] as? NSNumber)?.doubleValue) ?? 0) }

    return [
      "totalAudio": audioResult.count,
      "totalVideo": videoResult.count,
      "totalImages": imageResult.count,
      "totalDocuments": documents.count,
      "totalSize": calculateTotalSize(assets: audioResult) + calculateTotalSize(assets: videoResult) + calculateTotalSize(assets: imageResult) + documentSize,
      "totalDuration": totalDuration * 1000
    ]
  }

  // MARK: - Artwork

  func getAlbumArtwork(albumId: String) -> String? {
    let fetchResult = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil)
    guard let collection = fetchResult.firstObject else { return nil }

    let assets = PHAsset.fetchAssets(in: collection, options: nil)
    guard let firstAsset = assets.firstObject else { return nil }

    let options = PHImageRequestOptions()
    options.synchronous = true
    options.deliveryMode = .fastFormat
    options.resizeMode = .fast

    var resultUri: String?

    PHImageManager.default().requestImage(
      for: firstAsset,
      targetSize: CGSize(width: 300, height: 300),
      contentMode: .aspectFill,
      options: options
    ) { image, _ in
      if let image = image, let data = image.jpegData(compressionQuality: 0.8) {
        let tempDir = FileManager.default.temporaryDirectory
        let fileUrl = tempDir.appendingPathComponent("artwork_\(albumId).jpg")
        try? data.write(to: fileUrl)
        resultUri = fileUrl.absoluteString
      }
    }

    return resultUri
  }

  // MARK: - Thumbnails

  func getThumbnail(assetId: String, mediaType: PHAssetMediaType, width: Int?, height: Int?) -> String? {
    let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil)
    guard let asset = fetchResult.firstObject else { return nil }

    let targetWidth = CGFloat(width ?? 320)
    let targetHeight = CGFloat(height ?? 240)

    let options = PHImageRequestOptions()
    options.synchronous = true
    options.deliveryMode = .fastFormat
    options.resizeMode = .fast

    var resultUri: String?

    PHImageManager.default().requestImage(
      for: asset,
      targetSize: CGSize(width: targetWidth, height: targetHeight),
      contentMode: .aspectFill,
      options: options
    ) { image, _ in
      if let image = image, let data = image.jpegData(compressionQuality: 0.85) {
        let tempDir = FileManager.default.temporaryDirectory
        let typeName = mediaType == .video ? "video" : "image"
        let fileUrl = tempDir.appendingPathComponent("\(typeName)_\(assetId)_\(Int(targetWidth))x\(Int(targetHeight)).jpg")
        try? data.write(to: fileUrl)
        resultUri = fileUrl.absoluteString
      }
    }

    return resultUri
  }

  // MARK: - Private Helpers

  private func mapAudioAsset(_ asset: PHAsset, metadata: [String: Any?]?) -> [String: Any?] {
    var uri: String?
    let resources = PHAssetResource.assetResources(for: asset)
    if let resource = resources.first {
      uri = resource.originalFilename
    }
    let album = metadata?["album"] as? String ?? ""

    return [
      "id": asset.localIdentifier,
      "uri": uri ?? "",
      "title": metadata?["title"] as? String ?? filename(for: asset),
      "artist": metadata?["artist"] as? String ?? "",
      "album": album,
      "albumId": album,
      "genre": metadata?["genre"] as? String,
      "duration": Int(asset.duration * 1000),
      "size": getAssetFileSize(asset),
      "trackNumber": metadata?["trackNumber"] as? Int ?? 0,
      "discNumber": metadata?["discNumber"] as? Int ?? 0,
      "year": metadata?["year"] as? Int ?? asset.creationDate?.year ?? 0,
      "dateAdded": (asset.creationDate ?? Date()).timeIntervalSince1970 * 1000,
      "dateModified": (asset.modificationDate ?? Date()).timeIntervalSince1970 * 1000,
      "composer": metadata?["composer"] as? String,
      "lyrics": metadata?["lyrics"] as? String,
      "albumArtist": metadata?["albumArtist"] as? String,
      "isFavorite": asset.isFavorite,
      "playCount": 0,
      "lastPlayed": 0,
      "bookmark": 0,
      "bitrate": metadata?["bitrate"] as? Int,
      "sampleRate": metadata?["sampleRate"] as? Int,
      "channels": metadata?["channels"] as? Int,
      "encoding": nil,
      "mimeType": metadata?["mimeType"] as? String ?? getMimeType(for: asset),
      "fileExtension": ((uri ?? "") as NSString).pathExtension,
      "relativePath": "",
      "displayName": uri ?? "",
      "contentUri": asset.localIdentifier
    ]
  }

  private func mapVideoAsset(_ asset: PHAsset) -> [String: Any?] {
    var uri: String?
    let resources = PHAssetResource.assetResources(for: asset)
    if let resource = resources.first {
      uri = resource.originalFilename
    }
    let name = filename(for: asset)

    return [
      "id": asset.localIdentifier,
      "uri": uri ?? "",
      "title": name,
      "duration": Int(asset.duration * 1000),
      "width": asset.pixelWidth,
      "height": asset.pixelHeight,
      "frameRate": nil,
      "rotation": 0,
      "size": getAssetFileSize(asset),
      "mimeType": getMimeType(for: asset),
      "relativePath": "",
      "displayName": name,
      "dateAdded": (asset.creationDate ?? Date()).timeIntervalSince1970 * 1000,
      "dateModified": (asset.modificationDate ?? Date()).timeIntervalSince1970 * 1000,
      "resolution": "\(asset.pixelWidth)x\(asset.pixelHeight)",
      "orientation": 0
    ]
  }

  private func mapImageAsset(_ asset: PHAsset, metadata: [String: Any?]?) -> [String: Any?] {
    var uri: String?
    let resources = PHAssetResource.assetResources(for: asset)
    if let resource = resources.first {
      uri = resource.originalFilename
    }
    let name = filename(for: asset)

    return [
      "id": asset.localIdentifier,
      "uri": uri ?? "",
      "title": name,
      "width": asset.pixelWidth,
      "height": asset.pixelHeight,
      "orientation": metadata?["orientation"] as? Int ?? 0,
      "cameraMake": metadata?["cameraMake"] as? String,
      "cameraModel": metadata?["cameraModel"] as? String,
      "dateTaken": (asset.creationDate ?? Date()).timeIntervalSince1970 * 1000,
      "gpsLatitude": metadata?["latitude"] as? Double,
      "gpsLongitude": metadata?["longitude"] as? Double,
      "mimeType": getMimeType(for: asset),
      "size": getAssetFileSize(asset),
      "relativePath": "",
      "displayName": name,
      "dateAdded": (asset.creationDate ?? Date()).timeIntervalSince1970 * 1000,
      "dateModified": (asset.modificationDate ?? Date()).timeIntervalSince1970 * 1000
    ]
  }

  private func getAudioMetadata(for asset: PHAsset) -> [String: Any?] {
    let cacheKey = asset.localIdentifier
    let modified = (asset.modificationDate ?? Date.distantPast).timeIntervalSince1970

    MediaStoreRepository.cacheLock.lock()
    let cached = MediaStoreRepository.audioMetadataCache[cacheKey]
    MediaStoreRepository.cacheLock.unlock()
    if let cached = cached, cached.modified == modified {
      return cached.metadata
    }

    var metadata: [String: Any?] = [:]

    let resources = PHAssetResource.assetResources(for: asset)
    if let resource = resources.first {
      metadata["mimeType"] = mimeTypeFromResource(resource, fallbackPath: resource.originalFilename)
    }

    guard let url = syncAssetFileURL(for: asset) else {
      MediaStoreRepository.storeAudioMetadataCache(key: cacheKey, modified: modified, metadata: metadata)
      return metadata
    }
    let av = AVURLAsset(url: url)
    var title: String?; var artist: String?; var album: String?; var albumArtist: String?
    var genre: String?; var composer: String?; var lyrics: String?
    var trackNumber: Int?; var discNumber: Int?; var year: Int?

    for item in av.commonMetadata {
      guard let key = item.commonKey?.rawValue else { continue }
      let value = item.stringValue
      switch key {
      case "title": if title == nil { title = value }
      case "artist": if artist == nil { artist = value }
      case "albumName": if album == nil { album = value }
      case "type": if genre == nil { genre = value }
      case "creator": if composer == nil { composer = value }
      default: break
      }
    }
    for format in av.availableMetadataFormats {
      for item in av.metadata(forFormat: format) {
        let k = (item.key as? String ?? item.identifier?.rawValue ?? "").uppercased()
        let v = item.stringValue
        if k.contains("ALBUMARTIST") || k.contains("ALBUM ARTIST") { if albumArtist == nil { albumArtist = v } }
        if k.contains("TRACKNUMBER") || k == "TRK" { if trackNumber == nil { trackNumber = parseLeadingInt(v) } }
        if k.contains("DISCNUMBER") || k == "DISK" { if discNumber == nil { discNumber = parseLeadingInt(v) } }
        if k.contains("LYRICS") || k.contains("UNSYNCEDLYRICS") { if lyrics == nil { lyrics = v } }
        if k.contains("DATE") || k.contains("YEAR") { if year == nil { year = parseLeadingInt(v) } }
      }
    }

    if let v = title { metadata["title"] = v }
    if let v = artist { metadata["artist"] = v }
    if let v = album { metadata["album"] = v }
    if let v = albumArtist { metadata["albumArtist"] = v }
    if let v = genre { metadata["genre"] = v }
    if let v = composer { metadata["composer"] = v }
    if let v = lyrics { metadata["lyrics"] = v }
    if let v = trackNumber { metadata["trackNumber"] = v }
    if let v = discNumber { metadata["discNumber"] = v }
    if let v = year { metadata["year"] = v }

    for track in av.tracks where track.mediaType == .audio {
      if let af = track.formatDescriptions.first as? CMFormatDescription {
        let exts = af.extensions as? [AnyHashable: Any] ?? [:]
        if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(af)?.pointee {
          if asbd.mSampleRate > 0 { metadata["sampleRate"] = Int(asbd.mSampleRate) }
          if asbd.mChannelsPerFrame > 0 { metadata["channels"] = Int(asbd.mChannelsPerFrame) }
        }
        if let br = exts[kCMFormatDescriptionExtension_AudioBitRate] as? NSNumber {
          metadata["bitrate"] = br.intValue
        }
      }
      break
    }
    MediaStoreRepository.storeAudioMetadataCache(key: cacheKey, modified: modified, metadata: metadata)
    return metadata
  }

  private func parseLeadingInt(_ value: String?) -> Int? {
    guard let value = value else { return nil }
    let digits = value.prefix { $0.isNumber }
    return Int(digits)
  }

  private func getImageMetadata(for asset: PHAsset, includeCameraDetails: Bool = false) -> [String: Any?] {
    var metadata: [String: Any?] = [:]
    metadata["latitude"] = asset.location?.coordinate.latitude
    metadata["longitude"] = asset.location?.coordinate.longitude
    if includeCameraDetails, let url = syncAssetFileURL(for: asset) {
      let detailed = extractImageMetadata(for: url)
      if let exif = detailed["exif"] as? [String: Any?] {
        if let make = exif["make"] as? String { metadata["cameraMake"] = make }
        if let model = exif["model"] as? String { metadata["cameraModel"] = model }
        if let orientation = exif["orientation"] as? Int { metadata["orientation"] = orientation }
        if let lat = exif["gpsLatitude"] as? Double { metadata["latitude"] = lat }
        if let lon = exif["gpsLongitude"] as? Double { metadata["longitude"] = lon }
      }
    }
    return metadata
  }

  private func getAudioArtist(for asset: PHAsset) -> String? {
    return getAudioMetadata(for: asset)["artist"] as? String
  }

  private func getAudioGenre(for asset: PHAsset) -> String? {
    return getAudioMetadata(for: asset)["genre"] as? String
  }

  private func getMimeType(for asset: PHAsset) -> String {
    let resources = PHAssetResource.assetResources(for: asset)
    guard let resource = resources.first else { return "" }
    return mimeTypeFromResource(resource, fallbackPath: resource.originalFilename)
  }

  private func mimeTypeFromResource(_ resource: PHAssetResource, fallbackPath: String) -> String {
    let uti = resource.uniformTypeIdentifier.lowercased()
    switch uti {
    case "public.mp3": return "audio/mpeg"
    case "public.mpeg-4-audio", "com.apple.m4a-audio": return "audio/mp4"
    case "com.microsoft.waveform-audio": return "audio/wav"
    case "public.aiff-audio": return "audio/aiff"
    case "org.xiph.flac", "public.flac": return "audio/flac"
    case "public.aac-audio": return "audio/aac"
    case "public.mpeg-4": return "video/mp4"
    case "com.apple.quicktime-movie": return "video/quicktime"
    case "public.jpeg": return "image/jpeg"
    case "public.png": return "image/png"
    case "public.heic", "public.heif": return "image/heic"
    case "com.compuserve.gif": return "image/gif"
    case "public.tiff": return "image/tiff"
    default:
      let fromExt = mimeTypeFromExtension((fallbackPath as NSString).pathExtension, default: "")
      return fromExt.isEmpty ? resource.uniformTypeIdentifier : fromExt
    }
  }

  private func getAssetFileSize(_ asset: PHAsset) -> Double {
    let resources = PHAssetResource.assetResources(for: asset)
    guard let resource = resources.first else { return 0 }
    return Double(resource.fileSize)
  }

  private func calculateTotalSize(assets: PHFetchResult<PHAsset>) -> Double {
    var totalSize: Double = 0
    assets.enumerateObjects { asset, _, _ in
      totalSize += self.getAssetFileSize(asset)
    }
    return totalSize
  }

  private func calculateTotalDuration(assets: PHFetchResult<PHAsset>) -> Double {
    var totalDuration: Double = 0
    assets.enumerateObjects { asset, _, _ in
      totalDuration += asset.duration
    }
    return totalDuration * 1000
  }

  private func getAlbumArtworkUri(collection: PHAssetCollection) -> String? {
    let assets = PHAsset.fetchAssets(in: collection, options: nil)
    guard let firstAsset = assets.firstObject else { return nil }
    return firstAsset.localIdentifier
  }

  private func mapMediaType(_ type: String) -> PHAssetMediaType {
    switch type {
    case "audio": return .audio
    case "video": return .video
    case "image": return .image
    default: return .unknown
    }
  }

  private func applyFilterOptions(_ options: PHFetchOptions, filter: Any?) {
    guard let filterDict = filter as? [String: Any?] else { return }

    if let startDate = filterDict["startDate"] as? Double {
      let date = Date(timeIntervalSince1970: startDate / 1000)
      options.predicate = NSPredicate(format: "creationDate >= %@", date as NSDate)
    }
    if let endDate = filterDict["endDate"] as? Double {
      let date = Date(timeIntervalSince1970: endDate / 1000)
      if let existing = options.predicate {
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
          existing,
          NSPredicate(format: "creationDate <= %@", date as NSDate)
        ])
      } else {
        options.predicate = NSPredicate(format: "creationDate <= %@", date as NSDate)
      }
    }
  }

  private func applySortOptions(_ options: PHFetchOptions, sort: Any?, mediaType: PHAssetMediaType) {
    guard let sortDict = sort as? [String: Any?] else { return }

    let field = sortDict["field"] as? String ?? "name"
    let ascending = (sortDict["order"] as? String ?? "asc") == "asc"

    let sortKey: String
    switch field {
    case "dateAdded": sortKey = "creationDate"
    case "dateModified": sortKey = "modificationDate"
    case "name": sortKey = "filename"
    case "duration": sortKey = "duration"
    default: sortKey = "creationDate"
    }

    options.sortDescriptors = [NSSortDescriptor(key: sortKey, ascending: ascending)]
  }

  private func applySorting(_ items: [[String: Any?]], sort: Any?) -> [[String: Any?]] {
    guard let sortDict = sort as? [String: Any?] else { return items }

    let rawField = sortDict["field"] as? String ?? "name"
    let hasRawField = items.first?.keys.contains(rawField) ?? false
    let field: String
    if hasRawField {
      field = rawField
    } else if rawField == "fileSize" {
      field = "size"
    } else if rawField == "name" {
      field = "title"
    } else {
      field = rawField
    }
    let ascending = (sortDict["order"] as? String ?? "asc") == "asc"

    return items.sorted { a, b in
      let aVal: Any? = a[field] ?? nil
      let bVal: Any? = b[field] ?? nil

      if let aNum = aVal as? NSNumber, let bNum = bVal as? NSNumber {
        let av = aNum.doubleValue
        let bv = bNum.doubleValue
        return ascending ? av < bv : av > bv
      }
      if let aStr = aVal as? String, let bStr = bVal as? String {
        let order = aStr.localizedCaseInsensitiveCompare(bStr)
        return ascending ? order == .orderedAscending : order == .orderedDescending
      }
      return false
    }
  }

  private func applyPagination(_ items: [[String: Any?]], pagination: Any?) -> [[String: Any?]] {
    guard let paginationDict = pagination as? [String: Any?] else { return items }

    var result = items

    if let offset = paginationDict["offset"] as? Int, offset > 0 {
      result = Array(result.dropFirst(offset))
    }

    if let limit = paginationDict["limit"] as? Int, limit > 0 {
      result = Array(result.prefix(limit))
    }

    return result
  }

  // MARK: - Detailed Metadata Extraction

  private func extractMetadata(for url: URL, mediaType: String, mimeType: String) -> [String: Any?] {
    var result: [String: Any?] = [:]
    result["mediaType"] = mediaType
    result["mimeType"] = mimeType
    result["fileSize"] = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
      ?? (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0

    if mediaType == "audio" || mediaType == "video" {
      let av = extractAudioVideoMetadata(for: url, mimeType: mimeType)
      if let durationMs = av["durationMs"] { result["durationMs"] = durationMs }
      if let containerFormat = av["containerFormat"] { result["containerFormat"] = containerFormat }
      if let audio = av["audio"] as? [String: Any?] { result["audio"] = compact(audio) }
      if let video = av["video"] as? [String: Any?] { result["video"] = compact(video) }
    } else if mediaType == "image" {
      result["image"] = compact(extractImageMetadata(for: url))
    } else {
      result["document"] = compact(extractDocumentMetadata(for: url))
    }

    return compact(result)
  }

  // Legacy synchronous path (pre-iOS 16). Kept for fallback when async not available.
  // Deprecated in Swift since iOS 16: use extractAudioVideoMetadataAsync instead.
  private func extractAudioVideoMetadata(for url: URL, mimeType: String) -> [String: Any?] {
    let asset = AVURLAsset(url: url)
    var result: [String: Any?] = [:]

    let durationSeconds = asset.duration.seconds
    result["durationMs"] = durationSeconds.isFinite ? Int(durationSeconds * 1000) : nil
    result["containerFormat"] = containerFormat(from: mimeType, pathExtension: url.pathExtension)

    var audioDict: [String: Any?]?
    var videoDict: [String: Any?]?

    for track in asset.tracks {
      if track.mediaType == .audio {
        var ad: [String: Any?] = [:]
        ad["language"] = track.languageCode
        if let af = track.formatDescriptions.first as? CMFormatDescription {
          let exts = af.extensions as? [AnyHashable: Any] ?? [:]
          if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(af)?.pointee {
            if asbd.mSampleRate > 0 { ad["sampleRate"] = Int(asbd.mSampleRate) }
            if asbd.mChannelsPerFrame > 0 { ad["channels"] = Int(asbd.mChannelsPerFrame) }
            if asbd.mBitsPerChannel > 0 { ad["bitsPerSample"] = Int(asbd.mBitsPerChannel) }
          }
          if let bitrate = exts[kCMFormatDescriptionExtension_AudioBitRate] as? NSNumber
            ?? exts[kCMFormatDescriptionExtension_BitRate] as? NSNumber {
            ad["bitrate"] = bitrate.intValue
          }
          if let formatName = exts[kCMFormatDescriptionExtension_FormatName] as? String {
            ad["codecMime"] = formatName
            ad["codec"] = normalizeAudioCodec(formatName: formatName)
          }
          if let channels = ad["channels"] as? Int {
            ad["channelLayout"] = channelLayout(for: channels)
          }
        }
        audioDict = ad
      } else if track.mediaType == .video {
        var vd: [String: Any?] = [:]
        if track.nominalFrameRate > 0 { vd["frameRate"] = Double(track.nominalFrameRate) }
        vd["rotation"] = rotationDegrees(from: track.preferredTransform)
        vd["language"] = track.languageCode
        if let vf = track.formatDescriptions.first as? CMFormatDescription {
          let exts = vf.extensions as? [AnyHashable: Any] ?? [:]
          let dims = CMVideoFormatDescriptionGetDimensions(vf)
          if dims.width > 0 { vd["width"] = Int(dims.width) }
          if dims.height > 0 { vd["height"] = Int(dims.height) }
          if let bitrate = exts[kCMFormatDescriptionExtension_VideoBitRate] as? NSNumber {
            vd["bitrate"] = bitrate.intValue
          }
          if let formatName = exts[kCMFormatDescriptionExtension_FormatName] as? String {
            vd["codecMime"] = formatName
            vd["codec"] = normalizeVideoCodec(formatName: formatName)
          }
          vd["profile"] = exts[kCMFormatDescriptionExtension_Profile] as? String
          vd["level"] = exts[kCMFormatDescriptionExtension_Level] as? String
          vd["colorSpace"] = exts[kCMFormatDescriptionExtension_ColorPrimaries] as? String
          vd["colorStandard"] = exts[kCMFormatDescriptionExtension_YCbCrMatrix] as? String
          vd["colorTransfer"] = exts[kCMFormatDescriptionExtension_TransferFunction] as? String
        }
        if vd["width"] == nil {
          let size = asset.naturalSize
          if size.width > 0 { vd["width"] = Int(size.width) }
          if size.height > 0 { vd["height"] = Int(size.height) }
        }
        videoDict = vd
      }
    }

    result["audio"] = audioDict
    result["video"] = videoDict
    return result
  }

  // MARK: Modern async AVFoundation (iOS 16+)
  // Uses AVAsyncProperty: load(.duration), load(.tracks), track.load(.formatDescriptions), etc.
  // Avoids deprecated sync access (asset.duration, asset.tracks) which blocks.

  @available(iOS 16.0, *)
  private func extractMetadataAsync(for url: URL, mediaType: String, mimeType: String) async -> [String: Any?] {
    var result: [String: Any?] = [:]
    result["mediaType"] = mediaType
    result["mimeType"] = mimeType
    result["fileSize"] = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
      ?? (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0

    if mediaType == "audio" || mediaType == "video" {
      let av = await extractAudioVideoMetadataAsync(for: url, mimeType: mimeType)
      if let durationMs = av["durationMs"] { result["durationMs"] = durationMs }
      if let containerFormat = av["containerFormat"] { result["containerFormat"] = containerFormat }
      if let audio = av["audio"] as? [String: Any?] { result["audio"] = compact(audio) }
      if let video = av["video"] as? [String: Any?] { result["video"] = compact(video) }
    } else if mediaType == "image" {
      result["image"] = compact(extractImageMetadata(for: url))
    } else {
      result["document"] = compact(extractDocumentMetadata(for: url))
    }
    return compact(result)
  }

  @available(iOS 16.0, *)
  private func extractAudioVideoMetadataAsync(for url: URL, mimeType: String) async -> [String: Any?] {
    let asset = AVURLAsset(url: url)
    var result: [String: Any?] = [:]

    // Async duration — replaces deprecated asset.duration
    do {
      let duration = try await asset.load(.duration)
      let seconds = duration.seconds
      if seconds.isFinite { result["durationMs"] = Int(seconds * 1000) }
    } catch { /* ignore, legacy fallback handles */ }

    result["containerFormat"] = containerFormat(from: mimeType, pathExtension: url.pathExtension)

    var audioDict: [String: Any?]?
    var videoDict: [String: Any?]? = [:]

    // Async tracks — replaces deprecated asset.tracks
    let tracks: [AVAssetTrack]
    do {
      tracks = try await asset.load(.tracks)
    } catch {
      // Fallback to sync if async fails (e.g. file not ready)
      return extractAudioVideoMetadata(for: url, mimeType: mimeType)
    }

    for track in tracks {
      // Async track properties
      let mediaTypeVal: AVMediaType
      let languageCode: String?
      let formatDescriptions: [Any]
      let nominalFrameRate: Float
      let preferredTransform: CGAffineTransform
      do {
        async let mt = track.load(.mediaType)
        async let lang = track.load(.languageCode)
        async let descs = track.load(.formatDescriptions)
        async let fps = track.load(.nominalFrameRate)
        async let xform = track.load(.preferredTransform)
        mediaTypeVal = try await mt
        languageCode = try await lang
        formatDescriptions = try await descs
        nominalFrameRate = try await fps
        preferredTransform = try await xform
      } catch { continue }

      if mediaTypeVal == .audio {
        var ad: [String: Any?] = [:]
        ad["language"] = languageCode
        if let af = formatDescriptions.first as? CMFormatDescription {
          let exts = af.extensions as? [AnyHashable: Any] ?? [:]
          if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(af)?.pointee {
            if asbd.mSampleRate > 0 { ad["sampleRate"] = Int(asbd.mSampleRate) }
            if asbd.mChannelsPerFrame > 0 { ad["channels"] = Int(asbd.mChannelsPerFrame) }
            if asbd.mBitsPerChannel > 0 { ad["bitsPerSample"] = Int(asbd.mBitsPerChannel) }
          }
          if let bitrate = exts[kCMFormatDescriptionExtension_AudioBitRate] as? NSNumber
            ?? exts[kCMFormatDescriptionExtension_BitRate] as? NSNumber {
            ad["bitrate"] = bitrate.intValue
          }
          if let formatName = exts[kCMFormatDescriptionExtension_FormatName] as? String {
            ad["codecMime"] = formatName
            ad["codec"] = normalizeAudioCodec(formatName: formatName)
          }
          if let channels = ad["channels"] as? Int {
            ad["channelLayout"] = channelLayout(for: channels)
          }
        }
        audioDict = ad
      } else if mediaTypeVal == .video {
        var vd: [String: Any?] = videoDict ?? [:]
        if nominalFrameRate > 0 { vd["frameRate"] = Double(nominalFrameRate) }
        vd["rotation"] = rotationDegrees(from: preferredTransform)
        vd["language"] = languageCode
        if let vf = formatDescriptions.first as? CMFormatDescription {
          let exts = vf.extensions as? [AnyHashable: Any] ?? [:]
          let dims = CMVideoFormatDescriptionGetDimensions(vf)
          if dims.width > 0 { vd["width"] = Int(dims.width) }
          if dims.height > 0 { vd["height"] = Int(dims.height) }
          if let bitrate = exts[kCMFormatDescriptionExtension_VideoBitRate] as? NSNumber {
            vd["bitrate"] = bitrate.intValue
          }
          if let formatName = exts[kCMFormatDescriptionExtension_FormatName] as? String {
            vd["codecMime"] = formatName
            vd["codec"] = normalizeVideoCodec(formatName: formatName)
          }
          vd["profile"] = exts[kCMFormatDescriptionExtension_Profile] as? String
          vd["level"] = exts[kCMFormatDescriptionExtension_Level] as? String
          vd["colorSpace"] = exts[kCMFormatDescriptionExtension_ColorPrimaries] as? String
          vd["colorStandard"] = exts[kCMFormatDescriptionExtension_YCbCrMatrix] as? String
          vd["colorTransfer"] = exts[kCMFormatDescriptionExtension_TransferFunction] as? String
        }
        // naturalSize fallback needs asset load
        if vd["width"] == nil {
          if let size = try? await asset.load(.naturalSize) {
            if size.width > 0 { vd["width"] = Int(size.width) }
            if size.height > 0 { vd["height"] = Int(size.height) }
          }
        }
        videoDict = vd
      }
    }

    if let ad = audioDict { result["audio"] = ad }
    if let vd = videoDict, !vd.isEmpty { result["video"] = vd }
    return result
  }

  private func extractImageMetadata(for url: URL) -> [String: Any?] {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
      return [:]
    }

    var result: [String: Any?] = [:]
    let type = CGImageSourceGetType(source) as String?
    result["format"] = imageFormat(from: type)

    guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
      return compact(result)
    }

    result["width"] = props[kCGImagePropertyPixelWidth as String] as? Int
    result["height"] = props[kCGImagePropertyPixelHeight as String] as? Int
    result["bitsPerSample"] = props[kCGImagePropertyDepth as String] as? Int
    result["colorSpace"] = props[kCGImagePropertyColorModel as String] as? String

    let exifDict = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
    let tiffDict = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
    let gpsDict = props[kCGImagePropertyGPSDictionary as String] as? [String: Any]

    var exif: [String: Any?] = [:]
    exif["make"] = tiffDict?[kCGImagePropertyTIFFMake as String] as? String
    exif["model"] = tiffDict?[kCGImagePropertyTIFFModel as String] as? String
    exif["software"] = tiffDict?[kCGImagePropertyTIFFSoftware as String] as? String
    exif["imageDescription"] = tiffDict?[kCGImagePropertyTIFFImageDescription as String] as? String
    exif["artist"] = tiffDict?[kCGImagePropertyTIFFArtist as String] as? String
    exif["copyright"] = tiffDict?[kCGImagePropertyTIFFCopyright as String] as? String

    exif["dateTimeOriginal"] = exifDateTime(exifDict?[kCGImagePropertyExifDateTimeOriginal as String] as? String)
    exif["dateTimeDigitized"] = exifDateTime(exifDict?[kCGImagePropertyExifDateTimeDigitized as String] as? String)
    exif["orientation"] = exifDict?[kCGImagePropertyExifOrientation as String] as? Int
    exif["aperture"] = exifDict?[kCGImagePropertyExifFNumber as String] as? Double
    if let isoArray = exifDict?[kCGImagePropertyExifISOSpeedRatings as String] as? [Int],
       let iso = isoArray.first {
      exif["iso"] = iso
    }
    exif["shutterSpeed"] = exifDict?[kCGImagePropertyExifShutterSpeedValue as String] as? Double
    exif["exposureTime"] = exifDict?[kCGImagePropertyExifExposureTime as String] as? Double
    if let ep = exifDict?[kCGImagePropertyExifExposureProgram as String] as? Int {
      exif["exposureProgram"] = exposureProgramString(ep)
    }
    exif["exposureBias"] = exifDict?[kCGImagePropertyExifExposureBiasValue as String] as? Double
    if let mm = exifDict?[kCGImagePropertyExifMeteringMode as String] as? Int {
      exif["meteringMode"] = meteringModeString(mm)
    }
    if let flash = exifDict?[kCGImagePropertyExifFlash as String] as? Int {
      exif["flash"] = (flash & 1) != 0
      exif["flashMode"] = flashModeString(flash)
    }
    if let wb = exifDict?[kCGImagePropertyExifWhiteBalance as String] as? Int {
      exif["whiteBalance"] = wb == 0 ? "Auto" : "Manual"
    }
    exif["focalLength"] = exifDict?[kCGImagePropertyExifFocalLength as String] as? Double
    exif["focalLength35mm"] = exifDict?[kCGImagePropertyExifFocalLenIn35mmFilm as String] as? Int
    if let sct = exifDict?[kCGImagePropertyExifSceneCaptureType as String] as? Int {
      exif["sceneCaptureType"] = sceneCaptureTypeString(sct)
    }
    if let c = exifDict?[kCGImagePropertyExifContrast as String] as? Int {
      exif["contrast"] = contrastString(c)
    }
    if let s = exifDict?[kCGImagePropertyExifSaturation as String] as? Int {
      exif["saturation"] = saturationString(s)
    }
    if let sh = exifDict?[kCGImagePropertyExifSharpness as String] as? Int {
      exif["sharpness"] = sharpnessString(sh)
    }
    exif["digitalZoomRatio"] = exifDict?[kCGImagePropertyExifDigitalZoomRatio as String] as? Double
    exif["compressedBitsPerPixel"] = exifDict?[kCGImagePropertyExifCompressedBitsPerPixel as String] as? Double
    exif["pixelXDimension"] = exifDict?[kCGImagePropertyExifPixelXDimension as String] as? Int
    exif["pixelYDimension"] = exifDict?[kCGImagePropertyExifPixelYDimension as String] as? Int
    if let cs = exifDict?[kCGImagePropertyExifColorSpace as String] as? Int {
      exif["colorSpace"] = colorSpaceString(cs)
    }

    if let lat = gpsDict?[kCGImagePropertyGPSLatitude as String] as? Double,
       let latRef = gpsDict?[kCGImagePropertyGPSLatitudeRef as String] as? String {
      exif["gpsLatitude"] = lat * (latRef == "S" ? -1.0 : 1.0)
    }
    if let lon = gpsDict?[kCGImagePropertyGPSLongitude as String] as? Double,
       let lonRef = gpsDict?[kCGImagePropertyGPSLongitudeRef as String] as? String {
      exif["gpsLongitude"] = lon * (lonRef == "W" ? -1.0 : 1.0)
    }
    exif["gpsAltitude"] = gpsDict?[kCGImagePropertyGPSAltitude as String] as? Double
    if let gpsTime = gpsDict?[kCGImagePropertyGPSTimeStamp as String] as? String,
       let gpsDate = gpsDict?[kCGImagePropertyGPSDateStamp as String] as? String {
      exif["gpsTimestamp"] = exifDateTime("\(gpsDate) \(gpsTime)")
    }
    exif["gpsProcessingMethod"] = gpsDict?[kCGImagePropertyGPSProcessingMethod as String] as? String

    result["exif"] = compact(exif)
    return compact(result)
  }

  private func extractDocumentMetadata(for url: URL) -> [String: Any?] {
    var result: [String: Any?] = [:]
    result["format"] = url.pathExtension.lowercased()

    if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
      if let creation = attrs[.creationDate] as? Date {
        result["creationDate"] = Int(creation.timeIntervalSince1970 * 1000)
      }
      if let modification = attrs[.modificationDate] as? Date {
        result["modificationDate"] = Int(modification.timeIntervalSince1970 * 1000)
      }
    }

    let ext = url.pathExtension.lowercased()

    if ext == "pdf" {
      if #available(iOS 11.0, *) {
        if let doc = PDFDocument(url: url) {
          result["pageCount"] = doc.pageCount
          result["isEncrypted"] = doc.isEncrypted
        }
      }
    } else if ["txt", "md", "csv", "json"].contains(ext) {
      if let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue,
         size > 0, size <= 5_000_000 {
        if let content = try? String(contentsOf: url, encoding: .utf8) {
          result["characterCount"] = content.count
          result["wordCount"] = content.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.count
          result["lineCount"] = content.components(separatedBy: .newlines).count
        }
      }
    }

    return result
  }

  // MARK: - File System Operations

  func fileExists(atPath path: String) -> Bool {
    FileManager.default.fileExists(atPath: path)
  }

  func readDirectory(atPath path: String) -> [[String: Any?]]? {
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return nil }
    let base = URL(fileURLWithPath: path)
    return names.map { name in
      let fullPath = base.appendingPathComponent(name).path
      var isDir: ObjCBool = false
      let exists = FileManager.default.fileExists(atPath: fullPath, isDirectory: &isDir)
      return [
        "name": name,
        "path": fullPath,
        "isDirectory": exists && isDir.boolValue,
        "isSymlink": false
      ]
    }
  }

  func readDirectoryRecursive(atPath path: String) -> [[String: Any?]] {
    var result: [[String: Any?]] = []
    enumerateItems(atPath: path, &result)
    return result
  }

  private func enumerateItems(atPath path: String, _ result: inout [[String: Any?]]) {
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return }
    let base = URL(fileURLWithPath: path)
    for name in names {
      let fullPath = base.appendingPathComponent(name).path
      var isDir: ObjCBool = false
      let exists = FileManager.default.fileExists(atPath: fullPath, isDirectory: &isDir)
      let isDirectory = exists && isDir.boolValue
      result.append([
        "name": name,
        "path": fullPath,
        "isDirectory": isDirectory,
        "isSymlink": false
      ])
      if isDirectory {
        enumerateItems(atPath: fullPath, &result)
      }
    }
  }

  func fileSize(atPath path: String) -> Int64? {
    do {
      guard let size = try FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber else { return nil }
      return size.int64Value
    } catch { return nil }
  }

  func createFile(atPath path: String, contents data: Data?, attributes: [FileAttributeKey: Any]? = nil) -> Bool {
    let parent = (path as NSString).deletingLastPathComponent
    if !parent.isEmpty { try? FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true) }
    let created = FileManager.default.createFile(atPath: path, contents: data ?? Data(), attributes: attributes)
    MediaStoreRepository.invalidateDocumentCache()
    return created
  }

  func renameItem(atPath oldPath: String, to newPath: String) -> Bool {
    let parent = (newPath as NSString).deletingLastPathComponent
    if !parent.isEmpty { try? FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true) }
    MediaStoreRepository.invalidateDocumentCache()
    do { try FileManager.default.moveItem(atPath: oldPath, toPath: newPath); return true }
    catch { return false }
  }

  func deleteItem(atPath path: String) -> Bool {
    MediaStoreRepository.invalidateDocumentCache()
    do { try FileManager.default.removeItem(atPath: path); return true }
    catch { return false }
  }

  func copyItem(atPath srcPath: String, to dstPath: String) -> Bool {
    let parent = (dstPath as NSString).deletingLastPathComponent
    if !parent.isEmpty { try? FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true) }
    MediaStoreRepository.invalidateDocumentCache()
    do { try FileManager.default.copyItem(atPath: srcPath, toPath: dstPath); return true }
    catch { return false }
  }

  func directoryStatistics(atPath path: String) -> [String: Any?] {
    var fileCount = 0
    var totalSize: Int64 = 0
    var folderCount = 0
    var histogram = [
      "lessThan1MB": 0, "from1to10MB": 0,
      "from10to100MB": 0, "from100MBto1GB": 0, "greaterThan1GB": 0
    ]

    let fm = FileManager.default
    guard let enumerator = fm.enumerator(atPath: path) else {
      return ["fileCount": 0, "totalSize": 0, "folderCount": 0, "histogram": histogram]
    }
    let base = URL(fileURLWithPath: path)
    while let name = enumerator.nextObject() as? String {
      let fullPath = base.appendingPathComponent(name).path
      var isDir: ObjCBool = false
      guard fm.fileExists(atPath: fullPath, isDirectory: &isDir) else { continue }
      if isDir.boolValue {
        folderCount += 1
        continue
      }
      fileCount += 1
      var size: Int64 = 0
      if let attributes = try? fm.attributesOfItem(atPath: fullPath),
         let number = attributes[.size] as? NSNumber {
        size = number.int64Value
      }
      totalSize += size
      if size < 1_048_576 { histogram["lessThan1MB", default: 0] += 1 }
      else if size < 10_485_760 { histogram["from1to10MB", default: 0] += 1 }
      else if size < 104_857_600 { histogram["from10to100MB", default: 0] += 1 }
      else if size < 1_073_741_824 { histogram["from100MBto1GB", default: 0] += 1 }
      else { histogram["greaterThan1GB", default: 0] += 1 }
    }

    return [
      "fileCount": fileCount,
      "totalSize": totalSize,
      "folderCount": folderCount,
      "histogram": histogram
    ]
  }

  func mimeType(forPath path: String) -> String {
    let ext = (path as NSString).pathExtension.lowercased()
    return mimeTypeFromExtension(ext, default: "application/octet-stream")
  }

  func fileExtension(forPath path: String) -> String {
    (path as NSString).pathExtension.lowercased()
  }

  // MARK: - File Reading

  func readFileContents(atPath path: String, encoding: String.Encoding = .utf8) -> String? {
    do { return try String(contentsOfFile: path, encoding: encoding) }
    catch { return nil }
  }

  func writeFileContents(_ data: Data, toPath path: String, atomically: Bool = true) -> Bool {
    let parent = (path as NSString).deletingLastPathComponent
    if !parent.isEmpty { try? FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true) }
    MediaStoreRepository.invalidateDocumentCache()
    do { try data.write(to: URL(fileURLWithPath: path), atomically: atomically); return true }
    catch { return false }
  }

  /// Read only the R128 / ReplayGain loudness tags for a file.
  /// Returns nil when the file cannot be read or has no gain tags.
  func getReplayGain(uri: String) -> [String: Any?]? {
    guard let url = resolveAudioFileURL(uri),
          FileManager.default.fileExists(atPath: url.path) else { return nil }
    let gain = readReplayGainTags(url: url)
    if gain["source"] as? String == nil { return nil }
    return compact(gain)
  }

  // MARK: - vNext: unified audio metadata + artwork engine

  /// Unified per-file metadata. Native owns R128 Q8.8 → dB normalization.
  func getUnifiedAudioMetadata(uri: String) -> [String: Any?]? {
    guard let url = resolveAudioFileURL(uri) else { return nil }
    let asset = AVURLAsset(url: url)
    var title: String?; var artist: String?; var album: String?
    var albumArtist: String?; var genre: String?; var composer: String?
    var trackNumber: Int?; var discNumber: Int?; var year: Int?
    for item in asset.commonMetadata {
      guard let key = item.commonKey?.rawValue else { continue }
      let value = item.stringValue
      switch key {
      case "title": if title == nil { title = value }
      case "artist": if artist == nil { artist = value }
      case "albumName": if album == nil { album = value }
      case "type": if genre == nil { genre = value }
      case "creator": if composer == nil { composer = value }
      default: break
      }
    }
    // iTunes-style extras via available metadata formats (best-effort).
    for format in asset.availableMetadataFormats {
      for item in asset.metadata(forFormat: format) {
        let k = (item.key as? String ?? item.identifier?.rawValue ?? "").uppercased()
        let v = item.stringValue
        if k.contains("ALBUMARTIST") { if albumArtist == nil { albumArtist = v } }
        if k.contains("TRACKNUMBER") || k == "TRK" { if trackNumber == nil { trackNumber = Int(v ?? "") } }
        if k.contains("DISCNUMBER") || k == "DISK" { if discNumber == nil { discNumber = Int(v ?? "") } }
      }
    }
    let durationMs: Int? = {
      let s = asset.duration.seconds
      return s.isFinite && s > 0 ? Int(s * 1000) : nil
    }()
    var bitrate: Int?; var sampleRate: Int?; var channels: Int?
    for track in asset.tracks where track.mediaType == .audio {
      if let af = track.formatDescriptions.first as? CMFormatDescription {
        let exts = af.extensions as? [AnyHashable: Any] ?? [:]
        if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(af)?.pointee {
          if asbd.mSampleRate > 0 { sampleRate = Int(asbd.mSampleRate) }
          if asbd.mChannelsPerFrame > 0 { channels = Int(asbd.mChannelsPerFrame) }
        }
        if let br = exts[kCMFormatDescriptionExtension_AudioBitRate] as? NSNumber { bitrate = br.intValue }
      }
      break
    }
    let replayGain = readReplayGainTags(url: url)
    let artwork = extractArtworkFile(uri: uri, lightweight: true)
    // NOTE: no `as Any` on optionals — boxed nils bridge unreliably.
    // compact() strips nils; the TS normalizer maps missing keys to null.
    var out: [String: Any?] = [
      "uri": uri,
      "title": title, "artist": artist, "album": album,
      "albumArtist": albumArtist, "genre": genre, "year": year,
      "trackNumber": trackNumber, "discNumber": discNumber,
      "duration": durationMs, "bitrate": bitrate,
      "sampleRate": sampleRate, "channels": channels,
      "composer": composer,
      "artwork": artwork, "replayGain": replayGain,
    ]
    return compact(out)
  }

  /// Extract embedded artwork to a cache file. lightweight=true returns
  /// availability only (for batch scans).
  func extractArtworkFile(uri: String, lightweight: Bool = false) -> [String: Any?]? {
    guard let url = resolveAudioFileURL(uri) else { return nil }
    let asset = AVURLAsset(url: url)
    var imageData: Data?
    for item in asset.commonMetadata where item.commonKey?.rawValue == "artwork" {
      if let data = item.dataValue { imageData = data; break }
    }
    if imageData == nil {
      // Fallback: first 2MB head scan cannot yield image bytes; report absent.
      return nil
    }
    guard let data = imageData, !data.isEmpty else { return nil }
    if lightweight {
      return ["uri": uri, "mimeType": nil, "width": nil, "height": nil, "size": nil]
    }
    let mime = artworkMime(data: data)
    let ext = mime == "image/png" ? "png" : "jpg"
    let fileUrl = FileManager.default.temporaryDirectory.appendingPathComponent("art_\(abs(uri.hashValue)).\(ext)")
    do { try data.write(to: fileUrl) } catch { return nil }
    var w: Int?; var h: Int?
    if let src = CGImageSourceCreateWithData(data as CFData, nil),
       let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] {
      w = props[kCGImagePropertyPixelWidth as String] as? Int
      h = props[kCGImagePropertyPixelHeight as String] as? Int
    }
    var art: [String: Any?] = ["uri": fileUrl.absoluteString, "mimeType": mime, "width": w, "height": h, "size": data.count]
    return compact(art)
  }

  /// Persist artwork with format preservation by default.
  func saveArtworkFile(sourceUri: String, destUri: String?, options: [String: Any]?) -> [String: Any?]? {
    let preserve = (options?["preserveFormat"] as? Bool) ?? true
    let format = ((options?["format"] as? String) ?? "original").lowercased()
    let quality = (options?["quality"] as? Double) ?? 0.85
    // Resolve source bytes: embedded artwork first, then raw file.
    var data: Data?
    if let art = extractArtworkFile(uri: sourceUri), let artUri = art["uri"] as? String,
       let url = URL(string: artUri), let d = try? Data(contentsOf: url) {
      data = d
    } else if let url = URL(string: sourceUri), let d = try? Data(contentsOf: url) {
      data = d
    } else {
      let path = sourceUri.hasPrefix("file://") ? URL(string: sourceUri)?.path ?? sourceUri : sourceUri
      data = try? Data(contentsOf: URL(fileURLWithPath: path))
    }
    guard let bytes = data, !bytes.isEmpty, let image = UIImage(data: bytes) else { return nil }
    let sourceMime = artworkMime(data: bytes)
    let targetMime: String = {
      if preserve && (format == "original" || format.isEmpty) { return sourceMime }
      switch format {
      case "original": return sourceMime
      case "jpeg", "jpg": return "image/jpeg"
      case "png": return "image/png"
      default: return sourceMime
      }
    }()
    let outData: Data? = targetMime == "image/png" ? image.pngData() : image.jpegData(compressionQuality: CGFloat(quality))
    guard let final = outData else { return nil }
    let ext = targetMime == "image/png" ? "png" : "jpg"
    let outUrl: URL = {
      if let d = destUri, !d.isEmpty {
        let p = d.hasPrefix("file://") ? URL(string: d)?.path ?? d : d
        return URL(fileURLWithPath: p)
      }
      return FileManager.default.temporaryDirectory.appendingPathComponent("saved_\(abs(sourceUri.hashValue)).\(ext)")
    }()
    do { try final.write(to: outUrl) } catch { return nil }
    var w: Int?; var h: Int?
    if let src = CGImageSourceCreateWithData(final as CFData, nil),
       let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] {
      w = props[kCGImagePropertyPixelWidth as String] as? Int
      h = props[kCGImagePropertyPixelHeight as String] as? Int
    }
    var saved: [String: Any?] = ["uri": outUrl.absoluteString, "mimeType": targetMime, "width": w, "height": h, "size": final.count]
    return compact(saved)
  }

  private func resolveAudioFileURL(_ uri: String) -> URL? {
    if let url = URL(string: uri), url.scheme == "file" { return url }
    if URL(string: uri)?.scheme == nil {
      let fileURL = URL(fileURLWithPath: uri)
      if FileManager.default.fileExists(atPath: fileURL.path) { return fileURL }
      if let assetURL = syncAssetFileURL(forAssetId: uri) { return assetURL }
    }
    return URL(string: uri)
  }

  private func syncAssetFileURL(forAssetId id: String) -> URL? {
    let result = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
    guard let asset = result.firstObject else { return nil }
    return syncAssetFileURL(for: asset)
  }

  /// Scan a container for R128 / ReplayGain tags.
  ///
  /// The separator between a tag name and its value is not always `=`:
  /// Vorbis comments use `KEY=value`, ID3v2 TXXX frames use
  /// `KEY\0<encoding byte>value`, and MP4 freeform `----` atoms use
  /// `KEY<4 flag bytes>value`. A `\s*=\s*` separator matched only the Vorbis
  /// case, so MP3 and MP4 silently produced empty gain. The value is anchored to
  /// a numeric shape so binary padding cannot be mistaken for a gain.
  /// Mirrored in `ReplayGainReader.kt` and tested via `parseGainTagsFromHead`
  /// in `src/audioMetadata.types.ts`.
  private func readReplayGainTags(url: URL) -> [String: Any?] {
    // MP4 keeps the `moov` atom -- and the freeform gain tags inside it -- at
    // the end of the file as often as the start, so the tail is scanned too.
    if let head = readLatin1(url: url, offset: 0, length: Self.replayGainHeadBytes) {
      let parsed = parseGainTags(head)
      if parsed["source"] as? String != nil { return parsed }
    }
    let total = Self.fileSize(url: url)
    if total > Self.replayGainHeadBytes {
      let tailLength = min(total, Self.replayGainTailBytes)
      if let tail = readLatin1(url: url, offset: total - tailLength, length: tailLength) {
        let parsed = parseGainTags(tail)
        if parsed["source"] as? String != nil { return parsed }
      }
    }
    return emptyGain()
  }

  private static let replayGainHeadBytes: Int = 2 * 1024 * 1024
  private static let replayGainTailBytes: Int = 2 * 1024 * 1024

  private static func fileSize(url: URL) -> Int64 {
    let values = try? url.resourceValues(forKeys: [.fileSizeKey])
    if let size = values?.fileSize { return Int64(size) }
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
  }

  /// Read up to `length` bytes from `offset` as Latin-1 text.
  private func readLatin1(url: URL, offset: Int64, length: Int) -> String? {
    guard length > 0, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    // FileHandle.seek/read(upToCount:) / close() need iOS 13.4+; fall back on 13.0-13.3.
    defer {
      if #available(iOS 13.4, *) { try? handle.close() }
      else { handle.closeFile() }
    }
    let data: Data
    if #available(iOS 13.4, *) {
      do {
        try handle.seek(toOffset: UInt64(offset))
        data = (try handle.read(upToCount: length)) ?? Data()
      } catch { return nil }
    } else {
      handle.seek(toFileOffset: offset)
      data = handle.readData(ofLength: length)
    }
    guard !data.isEmpty else { return nil }
    return String(data: data, encoding: .isoLatin1)
  }

  private func parseGainTags(_ head: String) -> [String: Any?] {
    var r128Track: Double?; var r128Album: Double?; var rgTrack: Double?; var rgAlbum: Double?
    var trackPeak: Double?; var albumPeak: Double?
    let pattern = "(?i)(R128_TRACK_GAIN|R128_ALBUM_GAIN|REPLAYGAIN_TRACK_GAIN|REPLAYGAIN_ALBUM_GAIN|REPLAYGAIN_TRACK_PEAK|REPLAYGAIN_ALBUM_PEAK)(?:[ \\t]*=[ \\t]*|[^\\x20-\\x7E]{0,8})([+-]?[0-9]+(?:\\.[0-9]+)?)"
    if let regex = try? NSRegularExpression(pattern: pattern) {
      let range = NSRange(head.startIndex..., in: head)
      for match in regex.matches(in: head, range: range) {
        guard match.numberOfRanges == 3,
              let kRange = Range(match.range(at: 1), in: head),
              let vRange = Range(match.range(at: 2), in: head) else { continue }
        let key = String(head[kRange]).uppercased()
        let raw = String(head[vRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        switch key {
        case "R128_TRACK_GAIN": if r128Track == nil { r128Track = r128ToDb(raw) }
        case "R128_ALBUM_GAIN": if r128Album == nil { r128Album = r128ToDb(raw) }
        case "REPLAYGAIN_TRACK_GAIN": if rgTrack == nil { rgTrack = gainToDb(raw) }
        case "REPLAYGAIN_ALBUM_GAIN": if rgAlbum == nil { rgAlbum = gainToDb(raw) }
        case "REPLAYGAIN_TRACK_PEAK": if trackPeak == nil { trackPeak = Double(raw) }
        case "REPLAYGAIN_ALBUM_PEAK": if albumPeak == nil { albumPeak = Double(raw) }
        default: break
        }
      }
    }
    let hasR128 = r128Track != nil || r128Album != nil
    let hasRg = rgTrack != nil || rgAlbum != nil || trackPeak != nil || albumPeak != nil
    if !hasR128 && !hasRg { return emptyGain() }
    return compact([
      "trackGain": (r128Track ?? rgTrack),
      "albumGain": (r128Album ?? rgAlbum),
      "trackPeak": trackPeak, "albumPeak": albumPeak,
      "source": hasR128 ? "r128" : "replaygain",
    ])
  }

  private func r128ToDb(_ raw: String) -> Double? {
    let cleaned = raw.replacingOccurrences(of: "(?i)\\s*dB\\s*$", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    guard let v = Double(cleaned) else { return nil }
    if !cleaned.contains(".") && abs(v) >= 64 { return v / 256.0 }
    return v
  }

  private func gainToDb(_ raw: String) -> Double? {
    let cleaned = raw.replacingOccurrences(of: "(?i)\\s*dB\\s*$", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    return Double(cleaned)
  }

  private func emptyGain() -> [String: Any?] {
    ["trackGain": nil, "albumGain": nil, "trackPeak": nil, "albumPeak": nil, "source": nil]
  }

  private func artworkMime(data: Data) -> String {
    if data.count >= 3 && data[0] == 0xFF && data[1] == 0xD8 { return "image/jpeg" }
    if data.count >= 8 && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47 { return "image/png" }
    if data.count >= 12 && data[0] == 0x52 && data[8] == 0x57 { return "image/webp" }
    if data.count >= 6 && data[0] == 0x47 && data[1] == 0x49 && data[2] == 0x46 { return "image/gif" }
    return "image/jpeg"
  }

  private func compact(_ dict: [String: Any?]) -> [String: Any?] {
    var result: [String: Any?] = [:]
    for (key, value) in dict where value != nil {
      result[key] = value
    }
    return result
  }

  private static let extensionMimeMap: [String: String] = [
    "mp3": "audio/mpeg", "m4a": "audio/x-m4a", "wav": "audio/wav",
    "flac": "audio/flac", "ogg": "audio/ogg", "aac": "audio/aac",
    "wma": "audio/x-ms-wma", "aiff": "audio/x-aiff", "aif": "audio/x-aiff",
    "opus": "audio/opus", "caf": "audio/x-caf",
    "mp4": "video/mp4", "m4v": "video/x-m4v", "mkv": "video/x-matroska",
    "webm": "video/webm", "avi": "video/x-msvideo", "mov": "video/quicktime",
    "wmv": "video/x-ms-wmv", "3gp": "video/3gpp", "mpg": "video/mpeg",
    "mpeg": "video/mpeg", "flv": "video/x-flv", "ts": "video/mp2t",
    "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png",
    "webp": "image/webp", "gif": "image/gif", "bmp": "image/bmp",
    "heic": "image/heic", "heif": "image/heif", "avif": "image/avif",
    "tiff": "image/tiff", "tif": "image/tiff", "svg": "image/svg+xml",
    "pdf": "application/pdf", "doc": "application/msword",
    "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "xls": "application/vnd.ms-excel",
    "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "ppt": "application/vnd.ms-powerpoint",
    "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    "txt": "text/plain", "epub": "application/epub+zip", "rtf": "application/rtf",
    "csv": "text/csv", "json": "application/json", "xml": "application/xml",
    "md": "text/markdown", "html": "text/html", "htm": "text/html",
    "odt": "application/vnd.oasis.opendocument.text",
    "ods": "application/vnd.oasis.opendocument.spreadsheet",
    "odp": "application/vnd.oasis.opendocument.presentation",
    "odg": "application/vnd.oasis.opendocument.graphics",
    "tar": "application/x-tar", "gz": "application/gzip",
    "bz2": "application/x-bzip2", "xz": "application/x-xz", "zst": "application/zstd",
    "pages": "application/x-iwork-pages-sffpages",
    "numbers": "application/x-iwork-numbers-sffnumbers",
    "key": "application/x-iwork-keynote-sffkey",
    "zip": "application/zip", "rar": "application/x-rar-compressed",
    "7z": "application/x-7z-compressed"
  ]

  private func mimeTypeFromExtension(_ ext: String, default defaultValue: String = "") -> String {
    if let mime = MediaStoreRepository.extensionMimeMap[ext.lowercased()] { return mime }
    return defaultValue
  }

  private func mediaTypeFromExtension(_ ext: String) -> String {
    switch ext.lowercased() {
    case "mp3", "m4a", "wav", "aac", "flac", "caf", "aiff", "aif", "opus", "ogg", "wma": return "audio"
    case "mp4", "m4v", "mov", "avi", "wmv", "mkv", "webm", "3gp", "mpg", "mpeg", "flv", "ts": return "video"
    case "jpg", "jpeg", "png", "heic", "heif", "gif", "tiff", "tif", "bmp", "webp", "avif", "svg": return "image"
    default: return "document"
    }
  }

  private func imageFormat(from type: String?) -> String? {
    guard let type = type else { return nil }
    switch type {
    case "public.jpeg": return "jpeg"
    case "public.png": return "png"
    case "public.heic": return "heic"
    case "com.compuserve.gif": return "gif"
    case "public.tiff": return "tiff"
    case "public.bmp": return "bmp"
    default: return nil
    }
  }

  private func containerFormat(from mimeType: String, pathExtension: String) -> String? {
    let ext = pathExtension.lowercased()
    if !ext.isEmpty { return ext }
    let lower = mimeType.lowercased()
    if lower.contains("mp4") { return "mp4" }
    if lower.contains("quicktime") || lower.contains("mov") { return "mov" }
    if lower.contains("m4a") { return "m4a" }
    return nil
  }

  private func normalizeAudioCodec(formatName: String) -> String {
    let lower = formatName.lowercased()
    if lower.contains("mp3") || lower.contains("mpeg") { return "mp3" }
    if lower.contains("aac") { return "aac" }
    if lower.contains("opus") { return "opus" }
    if lower.contains("flac") { return "flac" }
    if lower.contains("pcm") || lower.contains("lpcm") { return "pcm" }
    if lower.contains("apple lossless") || lower.contains("alac") { return "alac" }
    return lower
  }

  private func normalizeVideoCodec(formatName: String) -> String {
    let lower = formatName.lowercased()
    if lower.contains("h.264") || lower.contains("avc") || lower.contains("h264") { return "h264" }
    if lower.contains("hevc") || lower.contains("h.265") || lower.contains("h265") { return "hevc" }
    if lower.contains("vp9") { return "vp9" }
    if lower.contains("av1") { return "av1" }
    return lower
  }

  private func channelLayout(for channels: Int) -> String? {
    switch channels {
    case 1: return "mono"
    case 2: return "stereo"
    case 6: return "5.1"
    case 8: return "7.1"
    default: return nil
    }
  }

  private func rotationDegrees(from transform: CGAffineTransform) -> Int {
    let radians = atan2(transform.b, transform.a)
    var degrees = Int((radians * 180 / .pi).rounded())
    degrees = ((degrees % 360) + 360) % 360
    return degrees
  }

  private func exifDateTime(_ value: String?) -> Int? {
    guard let value = value, !value.isEmpty else { return nil }
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
    guard let date = formatter.date(from: value) else { return nil }
    return Int(date.timeIntervalSince1970 * 1000)
  }

  private func exposureProgramString(_ v: Int) -> String {
    switch v {
    case 0: return "Undefined"
    case 1: return "Manual"
    case 2: return "Normal"
    case 3: return "Aperture"
    case 4: return "Shutter"
    case 5: return "Creative"
    case 6: return "Action"
    case 7: return "Portrait"
    case 8: return "Landscape"
    default: return "Undefined"
    }
  }

  private func meteringModeString(_ v: Int) -> String {
    switch v {
    case 0: return "Unknown"
    case 1: return "Average"
    case 2: return "Center"
    case 3: return "Spot"
    case 4: return "MultiSpot"
    case 5: return "Pattern"
    case 6: return "Partial"
    default: return "Unknown"
    }
  }

  private func flashModeString(_ v: Int) -> String {
    let mode = (v >> 3) & 0x3
    switch mode {
    case 1: return "CompulsoryFire"
    case 2: return "CompulsorySuppression"
    case 3: return "Auto"
    default: return "Unknown"
    }
  }

  private func sceneCaptureTypeString(_ v: Int) -> String {
    switch v {
    case 0: return "Standard"
    case 1: return "Landscape"
    case 2: return "Portrait"
    case 3: return "Night"
    default: return "Standard"
    }
  }

  private func contrastString(_ v: Int) -> String {
    switch v {
    case 0: return "Normal"
    case 1: return "Soft"
    case 2: return "Hard"
    default: return "Normal"
    }
  }

  private func saturationString(_ v: Int) -> String {
    switch v {
    case 0: return "Normal"
    case 1: return "Low"
    case 2: return "High"
    default: return "Normal"
    }
  }

  private func sharpnessString(_ v: Int) -> String {
    switch v {
    case 0: return "Normal"
    case 1: return "Soft"
    case 2: return "Hard"
    default: return "Normal"
    }
  }

  private func colorSpaceString(_ v: Int) -> String {
    switch v {
    case 1: return "sRGB"
    case 2: return "Adobe RGB"
    case 0: return "Uncalibrated"
    default: return "Uncalibrated"
    }
  }
}

// MARK: - Metadata Job Tracker

/// Tracks in-flight metadata extractions so they can be cancelled by job id or
/// by the URI being read. Matches the Android job id format (`meta_<n>`).
final class MetadataJobTracker {
  static let shared = MetadataJobTracker()

  private final class Job {
    let uri: String
    var cancelled = false
    init(uri: String) { self.uri = uri }
  }

  private let lock = NSLock()
  private var jobs: [String: Job] = [:]
  private var counter = 0

  func beginJob(uri: String) -> String {
    lock.lock()
    counter += 1
    let id = "meta_\(counter)"
    jobs[id] = Job(uri: uri)
    lock.unlock()
    return id
  }

  func isCancelled(_ jobId: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return jobs[jobId]?.cancelled ?? false
  }

  func endJob(_ jobId: String) {
    lock.lock()
    jobs.removeValue(forKey: jobId)
    lock.unlock()
  }

  /// `jobIdOrUri` accepts a registered job id or the URI being read.
  func cancel(jobIdOrUri: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if let job = jobs[jobIdOrUri] {
      job.cancelled = true
      return true
    }
    for job in jobs.values where job.uri == jobIdOrUri {
      job.cancelled = true
      return true
    }
    return false
  }

  func cancelAll() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if jobs.isEmpty { return false }
    for job in jobs.values { job.cancelled = true }
    return true
  }
}

// MARK: - Date Extension

private extension Date {
  var year: Int {
    return Calendar.current.component(.year, from: self)
  }
}
