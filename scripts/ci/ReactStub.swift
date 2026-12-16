import Foundation

// Minimal stand-ins for React Native's bridge types so CI can typecheck the
// iOS Swift sources with the iOS SDK, without building a full host app.

typealias RCTPromiseResolveBlock = (Any?) -> Void
typealias RCTPromiseRejectBlock = (String?, String?, Error?) -> Void

class RCTEventEmitter: NSObject {
  override init() {
    super.init()
  }

  func supportedEvents() -> [String] {
    return []
  }

  func startObserving() {}

  func stopObserving() {}

  func sendEvent(withName name: String!, body: Any!) {}

  class func requiresMainQueueSetup() -> Bool {
    return false
  }
}
