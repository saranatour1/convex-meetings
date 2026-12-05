import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate()
  }
}

@main
struct MeetingsApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @State private var model = AppModel()

  var body: some Scene {
    Window("Meetings", id: "main") {
      RootView()
        .environment(model)
        .frame(minWidth: 820, minHeight: 540)
        .task { await model.restore() }
    }
    .defaultSize(width: 1100, height: 720)

    WindowGroup("Call", id: "call", for: CallRequest.self) { $request in
      if let request {
        CallWindow(request: request)
          .environment(model)
          .frame(minWidth: 640, minHeight: 420)
      }
    }
    .defaultSize(width: 1100, height: 720)
  }
}
