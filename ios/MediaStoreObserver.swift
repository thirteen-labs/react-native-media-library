import Photos
import UIKit
import Darwin

class MediaStoreObserver: NSObject, PHPhotoLibraryChangeObserver {
  static let shared = MediaStoreObserver()

  private var onChange: (([String: String]) -> Void)?
  private var fetchResults: [PHFetchResult<PHAsset>] = []
  private var isListening = false

  // Documents folder watcher: DispatchSource vnode listeners on the Documents
  // folder, its subfolders, and supported document files. A change triggers a
  // rescan and a diff, so document events arrive without polling.
  private var documentStates: [String: String] = [:]
  private var watchSources: [String: DispatchSourceFileSystemObject] = [:]
  private var pendingDocumentScan: DispatchWorkItem?
  private let documentQueue = DispatchQueue(label: "com.obsidian_north.mediastore.documents", qos: .utility)
  private var foregroundObserver: NSObjectProtocol?

  func startListening(onChange: @escaping ([String: String]) -> Void) {
    guard !isListening else { return }
    self.onChange = onChange
    // PHChange.changeDetails(for:) needs the fetch result we want diffed.
    // Keep one per media type so all Photos-backed types are observed.
    fetchResults = [
      PHAsset.fetchAssets(with: .audio, options: nil),
      PHAsset.fetchAssets(with: .video, options: nil),
      PHAsset.fetchAssets(with: .image, options: nil),
    ]
    PHPhotoLibrary.shared().register(self)
    isListening = true
    startDocumentWatcher()
  }

  func stopListening() {
    guard isListening else { return }
    isListening = false
    PHPhotoLibrary.shared().unregisterChangeObserver(self)
    stopDocumentWatcher()
    onChange = nil
    fetchResults = []
  }

  func photoLibraryDidChange(_ changeInstance: PHChange) {
    guard let onChange = onChange else { return }

    var updated: [PHFetchResult<PHAsset>] = []
    for result in fetchResults {
      guard let details = changeInstance.changeDetails(for: result) else {
        updated.append(result)
        continue
      }
      updated.append(details.fetchResultAfterChanges)

      for asset in details.insertedAssets {
        onChange(event("added", for: asset))
      }
      for asset in details.removedAssets {
        onChange(event("removed", for: asset))
      }
      for asset in details.changedAssets {
        onChange(event("modified", for: asset))
      }
    }
    fetchResults = updated
  }

  private func event(_ type: String, for asset: PHAsset) -> [String: String] {
    return [
      "type": type,
      "mediaType": mapMediaType(asset.mediaType),
      "itemId": asset.localIdentifier,
      "uri": asset.localIdentifier,
    ]
  }

  private func mapMediaType(_ type: PHAssetMediaType) -> String {
    switch type {
    case .audio: return "audio"
    case .video: return "video"
    case .image: return "image"
    default: return "document"
    }
  }

  // MARK: - Documents folder watcher

  private func startDocumentWatcher() {
    documentQueue.async { [weak self] in
      guard let self = self, self.isListening else { return }
      self.documentStates = self.snapshotDocumentStates()
      self.refreshWatchSources()
    }

    foregroundObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.willEnterForegroundNotification,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      guard let self = self else { return }
      self.documentQueue.async { [weak self] in
        guard let self = self, self.isListening else { return }
        self.checkDocuments()
        self.refreshWatchSources()
      }
    }
  }

  private func stopDocumentWatcher() {
    if let token = foregroundObserver {
      NotificationCenter.default.removeObserver(token)
      foregroundObserver = nil
    }
    documentQueue.async { [weak self] in
      guard let self = self else { return }
      self.pendingDocumentScan?.cancel()
      self.pendingDocumentScan = nil
      for (_, source) in self.watchSources {
        source.cancel()
      }
      self.watchSources.removeAll()
      self.documentStates = [:]
    }
  }

  /// Scan the Documents folder fresh and map each path to "modified|size".
  private func snapshotDocumentStates() -> [String: String] {
    var states: [String: String] = [:]
    for item in MediaStoreRepository.scanDocumentsFresh() {
      guard let path = item["id"] as? String else { continue }
      let modified = (item["dateModified"] as? NSNumber)?.doubleValue ?? 0
      let size = (item["size"] as? NSNumber)?.doubleValue ?? 0
      states[path] = "\(modified)|\(size)"
    }
    return states
  }

  /// Watch the Documents root, its subfolders, and supported document files.
  private func refreshWatchSources() {
    guard isListening else { return }
    let fm = FileManager.default
    guard let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
    var currentPaths: Set<String> = []

    func addWatch(_ url: URL) {
      let path = url.standardizedFileURL.path
      currentPaths.insert(path)
      if self.watchSources[path] != nil { return }
      let fd = open(path, O_EVTONLY)
      guard fd >= 0 else { return }
      let source = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: fd,
        eventMask: [.write, .delete, .rename, .extend, .attrib],
        queue: self.documentQueue
      )
      source.setEventHandler { [weak self] in
        self?.scheduleDocumentScan()
      }
      source.setCancelHandler {
        _ = close(fd)
      }
      self.watchSources[path] = source
      source.resume()
    }

    addWatch(docsURL)
    let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
    if let enumerator = fm.enumerator(at: docsURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) {
      for case let url as URL in enumerator {
        let values = try? url.resourceValues(forKeys: Set(keys))
        if values?.isDirectory == true {
          addWatch(url)
        } else if values?.isRegularFile == true {
          let ext = url.pathExtension.lowercased()
          if MediaStoreRepository.documentExtensionToMime[ext] != nil {
            addWatch(url)
          }
        }
      }
    }

    let stale = Array(watchSources.keys).filter { !currentPaths.contains($0) }
    for path in stale {
      watchSources[path]?.cancel()
      watchSources.removeValue(forKey: path)
    }
  }

  private func scheduleDocumentScan() {
    pendingDocumentScan?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.pendingDocumentScan = nil
      guard self.isListening else { return }
      self.checkDocuments()
      self.refreshWatchSources()
    }
    pendingDocumentScan = work
    documentQueue.asyncAfter(deadline: .now() + 0.1, execute: work)
  }

  private func checkDocuments() {
    let newStates = snapshotDocumentStates()
    let oldStates = documentStates
    guard newStates != oldStates else { return }
    documentStates = newStates

    for (path, state) in newStates {
      if let old = oldStates[path] {
        if old != state {
          emitDocumentEvent("modified", path: path)
        }
      } else {
        emitDocumentEvent("added", path: path)
      }
    }
    for path in oldStates.keys where newStates[path] == nil {
      emitDocumentEvent("removed", path: path)
    }
  }

  private func emitDocumentEvent(_ type: String, path: String) {
    let event: [String: String] = [
      "type": type,
      "mediaType": "document",
      "itemId": path,
      "uri": URL(fileURLWithPath: path).absoluteString,
    ]
    if Thread.isMainThread {
      onChange?(event)
    } else {
      DispatchQueue.main.async { [weak self] in
        self?.onChange?(event)
      }
    }
  }
}
