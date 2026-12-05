import Foundation

public enum CallPage {
  public static let baseURL = URL(string: "http://127.0.0.1:\(LoopbackListener.port)/call")!
  public static let messageHandler = "meetings"
  public static let uiKitVersion = "2.0.3"
  public static let coreVersion = "2.0.4"

  public enum Event: Equatable, Sendable {
    case joined(peerId: String)
    case left(peerId: String)
    case failed(message: String)
  }

  public static func event(from body: Any) -> Event? {
    guard let message = body as? [String: Any], let type = message["type"] as? String else {
      return nil
    }
    switch type {
    case "joined": return (message["peerId"] as? String).map { .joined(peerId: $0) }
    case "left": return (message["peerId"] as? String).map { .left(peerId: $0) }
    case "error": return .failed(message: message["message"] as? String ?? "The call failed.")
    default: return nil
    }
  }

  public static func tokenScript(token: String) -> String {
    let encoded = (try? JSONEncoder().encode(["token": token])).flatMap {
      String(data: $0, encoding: .utf8)
    } ?? "{}"
    return "window.meetingsCall = \(encoded);"
  }

  public static let html = """
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Call</title>
    <style>
    html, body { margin: 0; height: 100%; background: #0b0b0c; }
    rtk-meeting { display: block; height: 100vh; }
    </style>
    <script type="module">
    import { defineCustomElements } from "https://cdn.jsdelivr.net/npm/@cloudflare/realtimekit-ui@\(uiKitVersion)/loader/index.es2017.js";
    defineCustomElements();
    </script>
    <script src="https://cdn.jsdelivr.net/npm/@cloudflare/realtimekit@\(coreVersion)/dist/browser.js"></script>
    </head>
    <body>
    <rtk-meeting id="meeting" show-setup-screen="true"></rtk-meeting>
    <script>
    const post = (message) => window.webkit?.messageHandlers?.\(messageHandler)?.postMessage(message);
    const authToken = window.meetingsCall?.token;
    if (!window.isSecureContext) post({ type: "error", message: "This window can't use your camera or microphone." });
    RealtimeKitClient.init({ authToken })
      .then((meeting) => {
        document.getElementById("meeting").meeting = meeting;
        const peerId = meeting.self.id;
        meeting.self.on("roomJoined", () => post({ type: "joined", peerId }));
        meeting.self.on("roomLeft", ({ state }) => {
          if (state !== "disconnected") post({ type: "left", peerId });
        });
      })
      .catch((error) => post({ type: "error", message: String(error?.message ?? error) }));
    </script>
    </body>
    </html>
    """
}
