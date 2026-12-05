import AVFoundation
import AppKit
import MeetingsCore

enum SystemMedia {
  static func access(_ device: MediaDevice) -> MediaAccess {
    switch AVCaptureDevice.authorizationStatus(for: device.mediaType) {
    case .authorized: .allowed
    case .notDetermined: .notAsked
    default: .blocked
    }
  }

  static func request(_ device: MediaDevice) async -> MediaAccess {
    let current = access(device)
    guard current == .notAsked else { return current }
    return await AVCaptureDevice.requestAccess(for: device.mediaType) ? .allowed : .blocked
  }

  static func openSettings(_ device: MediaDevice) {
    NSWorkspace.shared.open(device.settingsURL)
  }
}

extension MediaDevice {
  var mediaType: AVMediaType { self == .camera ? .video : .audio }
}
