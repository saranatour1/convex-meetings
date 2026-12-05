import Foundation

public enum MediaDevice: String, CaseIterable, Sendable {
  case microphone, camera

  public var settingsURL: URL {
    switch self {
    case .microphone:
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
    case .camera:
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!
    }
  }
}

public enum MediaAccess: Sendable, Equatable {
  case notAsked, allowed, blocked
}

public enum MediaProblem: Sendable, Equatable {
  case blocked, inUse, missing

  public init?(system: MediaAccess, page: String?) {
    switch (system, page) {
    case (.blocked, _): self = .blocked
    case (_, "COULD_NOT_START"): self = .inUse
    case (_, "NO_DEVICES_AVAILABLE"): self = .missing
    case (.notAsked, "DENIED"), (.notAsked, "SYSTEM_DENIED"): self = .blocked
    default: return nil
    }
  }

  public func message(for device: MediaDevice) -> String {
    let name = device.rawValue
    return switch self {
    case .blocked:
      "Meetings can't use your \(name). Allow it in System Settings → Privacy & Security → \(name.capitalized)."
    case .inUse: "Your \(name) didn't start. Another app may be using it."
    case .missing: "No \(name) found. Connect one, then try again."
    }
  }
}
