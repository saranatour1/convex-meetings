import AppKit
import ConvexMobile
import MeetingsCore
import Observation
import WebKit

struct CallRequest: Codable, Hashable {
  let code: String
}

enum CallPanel: String, Identifiable {
  case chat, people, transcript

  var id: String { rawValue }

  var title: String {
    switch self {
    case .chat: "Chat"
    case .people: "People"
    case .transcript: "Transcript"
    }
  }
}

@MainActor
@Observable
final class CallModel {
  enum Phase: Equatable {
    case preparing
    case missing
    case lobby
    case room
    case failed(String)
    case left(String)
  }

  let code: String
  private(set) var phase: Phase = .preparing
  private(set) var detail: MeetingDetail?
  private(set) var snapshot: CallSnapshot?
  private(set) var notice: String?
  private(set) var switching = false
  private(set) var access: [MediaDevice: MediaAccess] = [:]
  var panel: CallPanel?

  @ObservationIgnored private var app: AppModel?
  @ObservationIgnored private var storedWebView: WKWebView?
  @ObservationIgnored private let bridge = CallBridge()
  @ObservationIgnored private var joinedPeer: String?
  @ObservationIgnored private var joinOnLoad = false
  @ObservationIgnored private var startWith: Set<MediaDevice> = []
  @ObservationIgnored private var noticeTask: Task<Void, Never>?

  init(code: String) {
    self.code = code
  }

  var webView: WKWebView {
    if let storedWebView { return storedWebView }
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.mediaTypesRequiringUserActionForPlayback = []
    configuration.userContentController.add(bridge, name: CallPage.messageHandler)
    let created = WKWebView(frame: .zero, configuration: configuration)
    created.uiDelegate = bridge
    created.navigationDelegate = bridge
    created.underPageBackgroundColor = .black
    bridge.onMessage = { [weak self] message in self?.handle(message) }
    storedWebView = created
    return created
  }

  var title: String { detail?.title ?? "Call" }
  var kind: MeetingKind { detail?.kind ?? .groupCall }

  func follow(_ app: AppModel) async {
    do {
      for try await next in app.client.subscribe(
        to: Api.meeting, with: ["code": code], yielding: MeetingDetail?.self
      ).values {
        detail = next
      }
    } catch {
      app.handle(error)
    }
  }

  func start(_ app: AppModel) async {
    self.app = app
    phase = .preparing
    snapshot = nil
    do {
      guard
        let detail = try await Once.value(
          app.client, Api.meeting, ["code": code], as: MeetingDetail?.self)
      else {
        phase = .missing
        return
      }
      self.detail = detail
      if detail.endedAt != nil {
        phase = .failed("This meeting has ended.")
        return
      }
      let settings = try await Once.value(app.client, Api.settings, as: UserSettings.self)
      let result: JoinResult = try await app.client.action(
        Api.join, with: ["meetingId": detail.id])
      guard let token = result.token else {
        phase = .failed("This account can't join calls from the app.")
        return
      }
      refreshAccess()
      startWith = Set(
        MediaDevice.allCases.filter { device in
          device == .microphone
            ? !settings.joinMuted : detail.kind != .audioRoom && !settings.joinCameraOff
        })
      load(CallSetup(token: token, kind: detail.kind))
      phase = .lobby
    } catch {
      phase = .failed(Failure.message(error))
      app.handle(error)
    }
  }

  func rejoin() async {
    guard let app else { return }
    joinOnLoad = true
    await start(app)
  }

  func run(_ command: CallCommand) {
    storedWebView?.evaluateJavaScript(command.script, completionHandler: nil)
  }

  func switchHere() async {
    guard let app, let detail else { return }
    switching = true
    do {
      try await app.client.action(Api.switchHere, with: ["meetingId": detail.id])
      run(.join)
    } catch {
      show(Failure.message(error))
    }
    switching = false
  }

  func endForEveryone() async {
    guard let app, let detail else { return }
    do {
      try await app.client.mutation(Api.endCall, with: ["meetingId": detail.id])
    } catch {
      show(Failure.message(error))
    }
  }

  func toggle(_ next: CallPanel) {
    panel = panel == next ? nil : next
  }

  func turn(_ device: MediaDevice, on: Bool) async {
    if on {
      if SystemMedia.access(device) == .blocked {
        access[device] = .blocked
        SystemMedia.openSettings(device)
        if phase == .room { show(MediaProblem.blocked.message(for: device)) }
        return
      }
      guard await allow(device) else { return }
    }
    run(.turn(device, on: on))
  }

  func problem(_ device: MediaDevice) -> MediaProblem? {
    MediaProblem(system: access[device] ?? .notAsked, page: snapshot?.pageAccess(device))
  }

  func refreshAccess() {
    for device in MediaDevice.allCases { access[device] = SystemMedia.access(device) }
  }

  private func allow(_ device: MediaDevice) async -> Bool {
    let result = await SystemMedia.request(device)
    access[device] = result
    return result == .allowed
  }

  private func startDevices(_ snapshot: CallSnapshot) {
    let devices = MediaDevice.allCases.filter { startWith.contains($0) && snapshot.can($0) }
    startWith = []
    Task {
      for device in devices {
        if await allow(device) { run(.turn(device, on: true)) }
      }
    }
  }

  func close() {
    if let peer = joinedPeer {
      run(.leave)
      reportLeft(peer)
    }
    noticeTask?.cancel()
    guard let storedWebView else { return }
    storedWebView.configuration.userContentController.removeScriptMessageHandler(
      forName: CallPage.messageHandler)
    storedWebView.loadHTMLString("", baseURL: nil)
    self.storedWebView = nil
  }

  private func load(_ setup: CallSetup) {
    let controller = webView.configuration.userContentController
    controller.removeAllUserScripts()
    controller.addUserScript(
      WKUserScript(
        source: CallPage.setupScript(setup), injectionTime: .atDocumentStart,
        forMainFrameOnly: true))
    webView.loadHTMLString(CallPage.html, baseURL: CallPage.baseURL)
  }

  private func handle(_ message: CallPage.Message) {
    switch message {
    case .state(let next):
      snapshot = next
      if !startWith.isEmpty { startDevices(next) }
      if next.joined {
        joinedPeer = next.peerId
        if phase == .lobby { phase = .room }
      } else if joinOnLoad && next.roomState == "init" && phase == .lobby {
        joinOnLoad = false
        run(.join)
      }
    case .transcript(let text):
      save(text)
    case .left(let peerId, let state):
      reportLeft(peerId)
      panel = nil
      phase = .left(state)
    case .notice(let text):
      show(text)
    case .failed(let text):
      phase = .failed(text)
    }
  }

  private func save(_ text: String) {
    guard let app, let detail else { return }
    let client = app.client
    Task {
      try? await client.mutation(
        Api.addTranscriptLine, with: ["meetingId": detail.id, "text": text])
    }
  }

  private func reportLeft(_ peerId: String) {
    joinedPeer = nil
    guard let app, let detail else { return }
    let client = app.client
    Task {
      try? await client.mutation(
        Api.leftOnDevice, with: ["meetingId": detail.id, "peerId": peerId])
    }
  }

  private func show(_ text: String) {
    notice = text
    noticeTask?.cancel()
    noticeTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(5))
      guard !Task.isCancelled else { return }
      self?.notice = nil
    }
  }
}

final class CallBridge: NSObject, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
  var onMessage: (CallPage.Message) -> Void = { _ in }

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    if let parsed = CallPage.message(from: message.body) { onMessage(parsed) }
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
