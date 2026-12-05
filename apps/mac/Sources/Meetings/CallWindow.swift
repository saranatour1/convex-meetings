import AppKit
import MeetingsCore
import SwiftUI
import WebKit

struct CallRequest: Codable, Hashable {
  let meetingId: String
  let code: String
  let title: String
}

struct CallWindow: View {
  let request: CallRequest
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var token: String?
  @State private var error: String?
  @State private var peerId: String?

  var body: some View {
    Group {
      if let token, error == nil {
        CallWebView(token: token) { handle($0) }
      } else if let error {
        VStack(spacing: 14) {
          Problem(title: "Couldn't join the call", message: error)
          HStack {
            Button("Try again") { Task { await join() } }
            Button("Open in browser") {
              NSWorkspace.shared.open(model.config.meetingURL(code: request.code))
            }
          }
        }
        .padding(30)
      } else {
        ProgressView("Joining…").frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .navigationTitle(request.title)
    .task { await join() }
    .onDisappear { reportLeft() }
  }

  private func join() async {
    error = nil
    token = nil
    do {
      let result: JoinResult = try await model.client.action(
        Api.join, with: ["meetingId": request.meetingId])
      if let token = result.token {
        self.token = token
      } else {
        error = "This account can't join calls from the app."
      }
    } catch {
      self.error = Failure.message(error)
      model.handle(error)
    }
  }

  private func handle(_ event: CallPage.Event) {
    switch event {
    case .joined(let peerId):
      self.peerId = peerId
    case .left:
      reportLeft()
      dismiss()
    case .failed(let message):
      error = message
    }
  }

  private func reportLeft() {
    guard let peerId else { return }
    self.peerId = nil
    let client = model.client
    let meetingId = request.meetingId
    Task {
      try? await client.mutation(
        Api.leftOnDevice, with: ["meetingId": meetingId, "peerId": peerId])
    }
  }
}

struct CallWebView: NSViewRepresentable {
  let token: String
  let onEvent: (CallPage.Event) -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(onEvent: onEvent)
  }

  func makeNSView(context: Context) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.mediaTypesRequiringUserActionForPlayback = []
    let controller = configuration.userContentController
    controller.addUserScript(
      WKUserScript(
        source: CallPage.tokenScript(token: token),
        injectionTime: .atDocumentStart,
        forMainFrameOnly: true))
    controller.add(context.coordinator, name: CallPage.messageHandler)
    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.uiDelegate = context.coordinator
    webView.navigationDelegate = context.coordinator
    webView.loadHTMLString(CallPage.html, baseURL: CallPage.baseURL)
    return webView
  }

  func updateNSView(_ webView: WKWebView, context: Context) {
    context.coordinator.onEvent = onEvent
  }

  static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
    webView.configuration.userContentController.removeScriptMessageHandler(
      forName: CallPage.messageHandler)
    webView.loadHTMLString("", baseURL: nil)
  }

  final class Coordinator: NSObject, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
    var onEvent: (CallPage.Event) -> Void

    init(onEvent: @escaping (CallPage.Event) -> Void) {
      self.onEvent = onEvent
    }

    func userContentController(
      _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
      if let event = CallPage.event(from: message.body) { onEvent(event) }
    }

    func webView(
      _ webView: WKWebView,
      requestMediaCapturePermissionFor origin: WKSecurityOrigin,
      initiatedByFrame frame: WKFrameInfo,
      type: WKMediaCaptureType,
      decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
      decisionHandler(origin.host == CallPage.baseURL.host() ? .grant : .deny)
    }

    func webView(
      _ webView: WKWebView,
      decidePolicyFor navigationAction: WKNavigationAction,
      decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
      if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
        NSWorkspace.shared.open(url)
        decisionHandler(.cancel)
        return
      }
      decisionHandler(.allow)
    }
  }
}
