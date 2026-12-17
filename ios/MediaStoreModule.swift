import Foundation
import Photos

/// Shared result envelope used by the detailed-metadata bridge methods so
/// `unwrapDetailedMetadata()` in the JS layer can consume both variants.
private enum MetadataBridge {
  static func wrap(_ metadata: [String: Any?]) -> [String: Any] {
    return [
      "metadata": metadata,
      "status": "complete",
      "warnings": [] as [String],
      "errorCode": NSNull(),
    ]
  }

  static func failed(_ message: String) -> [String: Any] {
    return [
      "metadata": [:] as [String: Any],
      "status": "failed",
      "warnings": [message],
      "errorCode": "FILE_NOT_FOUND",
    ]
  }

  static func cancelled() -> [String: Any] {
    return [
      "metadata": [:] as [String: Any],
      "status": "cancelled",
      "warnings": ["Metadata extraction was cancelled"] as [String],
      "errorCode": "CANCELLED",
    ]
  }

  static func cancelledInspection(uri: String) -> [String: Any] {
    return [
      "uri": uri,
      "sources": ["mediaStore": false, "mediaMetadataRetriever": false, "exif": false],
      "fields": [:] as [String: Any],
      "warnings": ["Metadata extraction was cancelled"] as [String],
      "status": "cancelled",
    ]
  }
}

@objc(MediaStoreModule)
class MediaStoreModule: RCTEventEmitter {
  private var hasListeners = false
  // Heavy native work (Photos queries, AVFoundation tag reads, Documents scans,
  // file I/O) runs here so the JS thread stays free.
  private let workQueue = DispatchQueue(
    label: "com.obsidian_north.mediastore.work",
    qos: .userInitiated,
    attributes: .concurrent
  )

  private func runInBackground(_ resolve: @escaping RCTPromiseResolveBlock,
                               _ work: @escaping () -> Any?) {
    workQueue.async {
      let result = work()
      resolve(result)
    }
  }

  override func supportedEvents() -> [String] {
    return ["onMediaChange"]
  }

  override func startObserving() {
    hasListeners = true
    let observer = MediaStoreObserver.shared
    observer.startListening { [weak self] event in
      self?.sendEvent(withName: "onMediaChange", body: event)
    }
  }

  override func stopObserving() {
    hasListeners = false
    MediaStoreObserver.shared.stopListening()
  }

  // MARK: - Audio

  @objc
  func getAudio(_ sort: NSDictionary?, filter: NSDictionary?, pagination: NSDictionary?,
                resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getAudio(sort: sort, filter: filter, pagination: pagination)
    }
  }

  // MARK: - Videos

  @objc
  func getVideos(_ sort: NSDictionary?, filter: NSDictionary?, pagination: NSDictionary?,
                resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getVideos(sort: sort, filter: filter, pagination: pagination)
    }
  }

  // MARK: - Images

  @objc
  func getImages(_ sort: NSDictionary?, filter: NSDictionary?, pagination: NSDictionary?,
                resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getImages(sort: sort, filter: filter, pagination: pagination)
    }
  }

  // MARK: - Documents

  @objc
  func getDocuments(_ sort: NSDictionary?, filter: NSDictionary?, pagination: NSDictionary?,
                   resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getDocuments(sort: sort, filter: filter, pagination: pagination)
    }
  }

  // MARK: - Albums

  @objc
  func getAlbums(_ sort: NSDictionary?, filter: NSDictionary?, pagination: NSDictionary?,
                resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getAlbums(sort: sort, filter: filter, pagination: pagination)
    }
  }

  // MARK: - Artists

  @objc
  func getArtists(_ sort: NSDictionary?, pagination: NSDictionary?,
                 resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getArtists(sort: sort, pagination: pagination)
    }
  }

  // MARK: - Genres

  @objc
  func getGenres(_ sort: NSDictionary?, pagination: NSDictionary?,
                resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getGenres(sort: sort, pagination: pagination)
    }
  }

  // MARK: - Playlists

  @objc
  func getPlaylists(_ sort: NSDictionary?, pagination: NSDictionary?,
                   resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getPlaylists(sort: sort, pagination: pagination)
    }
  }

  // MARK: - Folders

  @objc
  func getFolders(_ sort: NSDictionary?, filter: NSDictionary?, pagination: NSDictionary?,
                 resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getFolders(sort: sort, filter: filter, pagination: pagination)
    }
  }

  // MARK: - Folder Statistics

  @objc
  func getFolderStatistics(_ folderPath: String?,
                          resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getFolderStatistics(folderPath: folderPath)
    }
  }

  // MARK: - Incremental Refresh

  @objc
  func refreshIncremental(_ lastTimestamp: Double?,
                         resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().refreshIncremental(lastTimestamp: lastTimestamp)
    }
  }

  // MARK: - Last Refresh Timestamp

  @objc
  func getLastRefreshTimestamp(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    resolve(MediaStoreRepository.lastRefreshTimestamp)
  }

  // MARK: - Search

  @objc
  func search(_ options: NSDictionary?,
              resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    var opts: [String: Any?] = [:]
    if let options = options {
      for (key, value) in options {
        opts[key as? String ?? ""] = value
      }
    }
    runInBackground(resolve) {
      MediaStoreRepository().search(options: opts)
    }
  }

  @objc
  func getPathByUri(_ uri: String,
                   resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getPathByUri(uri: uri)
    }
  }

  // MARK: - Lookups

  @objc
  func getById(_ mediaType: String, itemId: String,
              resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getById(mediaType: mediaType, id: itemId)
    }
  }

  @objc
  func getByUri(_ uri: String,
               resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getByUri(uri: uri)
    }
  }

  @objc
  func getDetailedMetadata(_ mediaType: String, itemId: String,
                           resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    let jobId = MetadataJobTracker.shared.beginJob(uri: itemId)
    if #available(iOS 16.0, *) {
      Task {
        defer { MetadataJobTracker.shared.endJob(jobId) }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        let repository = MediaStoreRepository()
        guard let detailed = await repository.getDetailedMetadataAsync(mediaType: mediaType, id: itemId) else {
          resolve(MetadataJobTracker.shared.isCancelled(jobId) ? MetadataBridge.cancelled() : NSNull())
          return
        }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        resolve(MetadataBridge.wrap(detailed))
      }
    } else {
      workQueue.async {
        defer { MetadataJobTracker.shared.endJob(jobId) }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        let repository = MediaStoreRepository()
        guard let detailed = repository.getDetailedMetadata(mediaType: mediaType, id: itemId) else {
          resolve(MetadataJobTracker.shared.isCancelled(jobId) ? MetadataBridge.cancelled() : NSNull())
          return
        }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        resolve(MetadataBridge.wrap(detailed))
      }
    }
  }

  @objc
  func getDetailedMetadataByUri(_ uri: String,
                                resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    let jobId = MetadataJobTracker.shared.beginJob(uri: uri)
    if #available(iOS 16.0, *) {
      Task {
        defer { MetadataJobTracker.shared.endJob(jobId) }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        let repository = MediaStoreRepository()
        guard let detailed = await repository.getDetailedMetadataByUriAsync(uri: uri) else {
          let failure = MetadataBridge.failed("File not found or unsupported")
          resolve(MetadataJobTracker.shared.isCancelled(jobId) ? MetadataBridge.cancelled() : failure)
          return
        }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        resolve(MetadataBridge.wrap(detailed))
      }
    } else {
      workQueue.async {
        defer { MetadataJobTracker.shared.endJob(jobId) }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        let repository = MediaStoreRepository()
        guard let detailed = repository.getDetailedMetadataByUri(uri: uri) else {
          let failure = MetadataBridge.failed("File not found or unsupported")
          resolve(MetadataJobTracker.shared.isCancelled(jobId) ? MetadataBridge.cancelled() : failure)
          return
        }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        resolve(MetadataBridge.wrap(detailed))
      }
    }
  }

  @objc
  func fileExists(_ path: String,
                 resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().fileExists(atPath: path)
    }
  }

  @objc
  func readDirectory(_ path: String,
                     resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().readDirectory(atPath: path) ?? []
    }
  }

  @objc
  func readDirectoryRecursive(_ path: String,
                             resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().readDirectoryRecursive(atPath: path)
    }
  }

  @objc
  func fileSize(_ path: String,
                resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().fileSize(atPath: path) ?? 0
    }
  }

  @objc
  func createFile(_ path: String,
                 resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().createFile(atPath: path, contents: Data()) ? path : ""
    }
  }

  @objc
  func renameFile(_ oldPath: String, newPath: String,
                 resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().renameItem(atPath: oldPath, to: newPath) ? newPath : ""
    }
  }

  @objc
  func deleteFile(_ path: String,
                 resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().deleteItem(atPath: path)
    }
  }

  @objc
  func copyFile(_ srcPath: String, dstPath: String,
               resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().copyItem(atPath: srcPath, to: dstPath) ? dstPath : ""
    }
  }

  @objc
  func moveFile(_ srcPath: String, dstPath: String,
               resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().renameItem(atPath: srcPath, to: dstPath) ? dstPath : ""
    }
  }

  @objc
  func getDirectoryStatistics(_ dirPath: String,
                              resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().directoryStatistics(atPath: dirPath)
    }
  }

  @objc
  func getMimeType(_ filePath: String,
                   resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().mimeType(forPath: filePath)
    }
  }

  @objc
  func getFileExtension(_ filePath: String,
                        resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().fileExtension(forPath: filePath)
    }
  }

  @objc
  func readFileContents(_ filePath: String,
                        resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().readFileContents(atPath: filePath) ?? NSNull()
    }
  }

  @objc
  func writeFileContents(_ filePath: String, data: Any,
                         resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      let repository = MediaStoreRepository()
      let bytes: Data?
      if let string = data as? String {
        bytes = string.data(using: .utf8)
      } else if let numbers = data as? [NSNumber] {
        bytes = Data(numbers.map { UInt8(truncating: $0) })
      } else if let numbers = data as? [Int] {
        bytes = Data(numbers.map { UInt8(truncating: NSNumber(value: $0)) })
      } else {
        bytes = nil
      }
      return bytes.map { repository.writeFileContents($0, toPath: filePath) } ?? false
    }
  }

  // MARK: - Recent

  @objc
  func getRecent(_ mediaType: String?, limit: Int?,
                resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getRecent(mediaType: mediaType, limit: limit)
    }
  }

  // MARK: - Favorites

  @objc
  func getFavorites(_ mediaType: String?, sort: NSDictionary?, pagination: NSDictionary?,
                   resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getFavorites(mediaType: mediaType, sort: sort, pagination: pagination)
    }
  }

  // MARK: - Largest Files

  @objc
  func getLargestFiles(_ mediaType: String?, limit: Int?,
                      resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getLargestFiles(mediaType: mediaType, limit: limit)
    }
  }

  // MARK: - Duplicates

  @objc
  func getDuplicates(_ mediaType: String?,
                    resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getDuplicates(mediaType: mediaType)
    }
  }

  // MARK: - Statistics

  @objc
  func getStatistics(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getStatistics()
    }
  }

  // MARK: - Refresh

  @objc
  func refresh(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository.resetRefreshState()
      return nil
    }
  }

  // MARK: - Permissions

  @objc
  func checkPermissions(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    let permissions = MediaStorePermissions()
    resolve(permissions.checkStatus())
  }

  @objc
  func requestPermissions(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    Task {
      let permissions = MediaStorePermissions()
      let result = await permissions.request()
      resolve(result)
    }
  }

  // MARK: - Artwork

  @objc
  func getAlbumArtwork(_ albumId: String?,
                      resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getAlbumArtwork(albumId: albumId ?? "")
    }
  }

  // MARK: - Thumbnails

  @objc
  func getVideoThumbnail(_ videoId: String, width: Int?, height: Int?,
                        resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getThumbnail(assetId: videoId, mediaType: .video, width: width, height: height)
    }
  }

  @objc
  func getImageThumbnail(_ imageId: String, width: Int?, height: Int?,
                        resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getThumbnail(assetId: imageId, mediaType: .photo, width: width, height: height)
    }
  }

  // MARK: - Deep Metadata

  @objc
  func getMetadata(_ uri: String, options: NSDictionary?,
                 resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    let level = (options?["level"] as? String) ?? "full"
    let jobId = MetadataJobTracker.shared.beginJob(uri: uri)
    if #available(iOS 16.0, *) {
      Task {
        defer { MetadataJobTracker.shared.endJob(jobId) }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        let repository = MediaStoreRepository()
        guard let detailed = await repository.getDetailedMetadataByUriAsync(uri: uri) else {
          let failure: [String: Any] = [
            "metadata": [:] as [String: Any],
            "status": "failed",
            "warnings": ["File not found or unsupported"],
            "errorCode": "FILE_NOT_FOUND"
          ] as [String: Any]
          resolve(MetadataJobTracker.shared.isCancelled(jobId) ? MetadataBridge.cancelled() : failure)
          return
        }
        var filtered = detailed
        if level == "basic" {
          let allowed: Set<String> = ["mediaType", "mimeType", "fileSize", "durationMs", "containerFormat"]
          filtered = filtered.filter { allowed.contains($0.key) }
        } else if level == "standard" {
          var out: [String: Any?] = [:]
          for key in ["mediaType", "mimeType", "fileSize", "durationMs", "containerFormat"] {
            if let v = detailed[key] { out[key] = v }
          }
          if let audio = detailed["audio"] as? [String: Any?] {
            let keep = ["title", "artist", "album", "albumArtist", "genre", "trackNumber", "discNumber", "year"]
            var sa: [String: Any?] = [:]
            for k in keep { if let v = audio[k] { sa[k] = v } }
            if !sa.isEmpty { out["audio"] = sa }
          }
          if let video = detailed["video"] as? [String: Any?] {
            let keep = ["width", "height", "rotation", "codec"]
            var sv: [String: Any?] = [:]
            for k in keep { if let v = video[k] { sv[k] = v } }
            if !sv.isEmpty { out["video"] = sv }
          }
          if let image = detailed["image"] as? [String: Any?] {
            let keep = ["width", "height", "format"]
            var si: [String: Any?] = [:]
            for k in keep { if let v = image[k] { si[k] = v } }
            if !si.isEmpty { out["image"] = si }
          }
          if let artwork = detailed["artwork"] { out["artwork"] = artwork }
          filtered = out
        }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        resolve([
          "metadata": filtered,
          "status": "complete",
          "warnings": [] as [String],
          "errorCode": NSNull()
        ] as [String: Any])
      }
    } else {
      workQueue.async {
        defer { MetadataJobTracker.shared.endJob(jobId) }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        let repository = MediaStoreRepository()
        guard let detailed = repository.getDetailedMetadataByUri(uri: uri) else {
          let failure: [String: Any] = [
            "metadata": [:] as [String: Any],
            "status": "failed",
            "warnings": ["File not found or unsupported"],
            "errorCode": "FILE_NOT_FOUND"
          ] as [String: Any]
          resolve(MetadataJobTracker.shared.isCancelled(jobId) ? MetadataBridge.cancelled() : failure)
          return
        }
        var filtered = detailed
        if level == "basic" {
          let allowed: Set<String> = ["mediaType", "mimeType", "fileSize", "durationMs", "containerFormat"]
          filtered = filtered.filter { allowed.contains($0.key) }
        } else if level == "standard" {
          var out: [String: Any?] = [:]
          for key in ["mediaType", "mimeType", "fileSize", "durationMs", "containerFormat"] {
            if let v = detailed[key] { out[key] = v }
          }
          if let audio = detailed["audio"] as? [String: Any?] {
            let keep = ["title", "artist", "album", "albumArtist", "genre", "trackNumber", "discNumber", "year"]
            var sa: [String: Any?] = [:]
            for k in keep { if let v = audio[k] { sa[k] = v } }
            if !sa.isEmpty { out["audio"] = sa }
          }
          if let video = detailed["video"] as? [String: Any?] {
            let keep = ["width", "height", "rotation", "codec"]
            var sv: [String: Any?] = [:]
            for k in keep { if let v = video[k] { sv[k] = v } }
            if !sv.isEmpty { out["video"] = sv }
          }
          if let image = detailed["image"] as? [String: Any?] {
            let keep = ["width", "height", "format"]
            var si: [String: Any?] = [:]
            for k in keep { if let v = image[k] { si[k] = v } }
            if !si.isEmpty { out["image"] = si }
          }
          if let artwork = detailed["artwork"] { out["artwork"] = artwork }
          filtered = out
        }
        if MetadataJobTracker.shared.isCancelled(jobId) {
          resolve(MetadataBridge.cancelled())
          return
        }
        resolve([
          "metadata": filtered,
          "status": "complete",
          "warnings": [] as [String],
          "errorCode": NSNull()
        ] as [String: Any])
      }
    }
  }

  @objc
  func getArtworkUri(_ albumId: String,
                   resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      let uri = MediaStoreRepository().getAlbumArtwork(albumId: albumId)
      return ["uri": uri ?? NSNull()] as [String: Any]
    }
  }

  @objc
  func getArtworkBytes(_ albumId: String,
                     resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      let repository = MediaStoreRepository()
      guard let uriString = repository.getAlbumArtwork(albumId: albumId),
            let url = URL(string: uriString),
            let data = try? Data(contentsOf: url) else {
        return ["uri": NSNull(), "size": 0] as [String: Any]
      }
      return ["uri": uriString, "size": data.count] as [String: Any]
    }
  }

  @objc
  func inspectMetadata(_ uri: String,
                     resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    let jobId = MetadataJobTracker.shared.beginJob(uri: uri)
    runInBackground(resolve) {
      defer { MetadataJobTracker.shared.endJob(jobId) }
      if MetadataJobTracker.shared.isCancelled(jobId) {
        return MetadataBridge.cancelledInspection(uri: uri)
      }
      let repository = MediaStoreRepository()
      guard let detailed = repository.getDetailedMetadataByUri(uri: uri) else {
        return [
          "uri": uri,
          "sources": ["mediaStore": false, "mediaMetadataRetriever": false, "exif": false],
          "fields": [:] as [String: Any],
          "warnings": ["File not found"],
          "status": "failed"
        ] as [String: Any]
      }
      var fields: [String: Any] = [:]
      for (key, value) in detailed {
        if let sub = value as? [String: Any?] {
          for (subKey, subValue) in sub {
            fields["\(key).\(subKey)"] = ["value": subValue as Any, "source": "extractor"]
          }
        } else {
          fields[key] = ["value": value as Any, "source": "mediastore"]
        }
      }
      if MetadataJobTracker.shared.isCancelled(jobId) {
        return MetadataBridge.cancelledInspection(uri: uri)
      }
      let hasExif = (detailed["image"] as? [String: Any?])?["exif"] != nil
      return [
        "uri": uri,
        "mimeType": detailed["mimeType"] as Any,
        "sources": ["mediaStore": true, "mediaMetadataRetriever": true, "exif": hasExif],
        "fields": fields,
        "warnings": [] as [String],
        "status": "complete"
      ] as [String: Any]
    }
  }

  @objc
  func cancelMetadataExtraction(_ jobId: String,
                             resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    resolve(MetadataJobTracker.shared.cancel(jobIdOrUri: jobId))
  }

  @objc
  func cancelAllMetadataExtraction(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    resolve(MetadataJobTracker.shared.cancelAll())
  }

  @objc
  func getReplayGain(_ uri: String,
                    resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getReplayGain(uri: uri)
    }
  }

  // MARK: - vNext: unified audio metadata + artwork engine

  @objc
  func getAudioMetadata(_ uri: String,
                        resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().getUnifiedAudioMetadata(uri: uri)
    }
  }

  @objc
  func getAudioMetadataBatch(_ uris: [String],
                             resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      let repository = MediaStoreRepository()
      // NSNull (not boxed nil) so missing entries bridge to JS null.
      return uris.map { repository.getUnifiedAudioMetadata(uri: $0) ?? NSNull() }
    }
  }

  @objc
  func extractArtwork(_ uri: String,
                      resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().extractArtworkFile(uri: uri)
    }
  }

  @objc
  func saveArtwork(_ sourceUri: String, destUri: String?, options: NSDictionary?,
                   resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    runInBackground(resolve) {
      MediaStoreRepository().saveArtworkFile(sourceUri: sourceUri, destUri: destUri, options: options as? [String: Any])
    }
  }

  @objc
  func getCapabilities(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    resolve([
      "platform": "ios",
      "metadata": true,
      "artwork": true,
      "replayGain": true,
      "r128": true,
      "batchMetadata": true,
      // Deprecated: reads as "is this MediaStore-backed?", which is false here,
      // but existing callers gate on it as "does this platform index the media
      // library". Kept `true` so nothing breaks. Use `platform` (or
      // `photosLibrary`) to detect the backing store.
      "mediaStore": true,
      "photosLibrary": true,
    ] as [String: Any])
  }

  // MARK: - Lifecycle

  override static func requiresMainQueueSetup() -> Bool {
    return false
  }

  deinit {
    if hasListeners {
      MediaStoreObserver.shared.stopListening()
    }
  }
}
