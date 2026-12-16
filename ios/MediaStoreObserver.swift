import Photos
import UIKit

class MediaStoreObserver: NSObject, PHPhotoLibraryChangeObserver {
  static let shared = MediaStoreObserver()

  private var onChange: (([String: String]) -> Void)?
  private var fetchResults: [PHFetchResult<PHAsset>] = []
  private var isListening = false

  // Documents folder watcher: a short poll that diffs file states. iOS has no
  // system API to watch the app's Documents folder recursively.
  private var documentStates: [String: String] = [:]
  private var documentTimer: DispatchSourceTimer?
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
    startDocumentWatcher()
    isListening = true
  }

  func stopListening() {
    guard isListening else { return }
    PHPhotoLibrary.shared().unregisterChangeObserver(self)
    stopDocumentWatcher()
    onChange = nil
    fetchResults = []
    isListening = false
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
    documentStates = snapshotDocumentStates()
    let timer = DispatchSource.makeTimerSource(queue: documentQueue)
    timer.schedule(deadline: .now() + 2.0, repeating: 2.0)
    timer.setEventHandler { [weak self] in
      self?.checkDocuments()
    }
    timer.resume()
    documentTimer = timer

    foregroundObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.willEnterForegroundNotification,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      self?.checkDocuments()
    }
  }

  private func stopDocumentWatcher() {
    documentTimer?.cancel()
    documentTimer = nil
    if let token = foregroundObserver {
      NotificationCenter.default.removeObserver(token)
      foregroundObserver = nil
    }
    documentStates = [:]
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
