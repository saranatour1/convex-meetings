import AppKit
import MeetingsCore
import SwiftUI
import WebKit

struct CallWindow: View {
  @Environment(AppModel.self) private var model
  @State private var call: CallModel

  init(request: CallRequest) {
    _call = State(initialValue: CallModel(code: request.code))
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color(red: 0.043, green: 0.043, blue: 0.047))
      .overlay(alignment: .top) {
        if let notice = call.notice {
          Banner(text: notice, icon: "exclamationmark.circle")
            .padding(.top, 12)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
      }
      .animation(.default, value: call.notice)
      .environment(call)
      .preferredColorScheme(.dark)
      .navigationTitle(call.title)
      .task(id: signedIn) {
        if signedIn { await call.start(model) }
      }
      .task(id: signedIn) {
        if signedIn { await call.follow(model) }
      }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        call.refreshAccess()
      }
      .onDisappear { call.close() }
  }

  private var signedIn: Bool { model.phase == .signedIn }

  @ViewBuilder
  private var content: some View {
    if model.phase == .signedOut {
      Problem(
        title: "You're signed out",
        message: "Sign in from the Meetings window, then join the call again.")
    } else {
      phaseContent
    }
  }

  @ViewBuilder
  private var phaseContent: some View {
    switch call.phase {
    case .preparing:
      ProgressView("Getting your call ready…")
    case .missing:
      VStack(spacing: 12) {
        Problem(
          title: "You're not in this meeting",
          message: "Ask the host for an invite, or open it in your browser to ask to join.")
        Button("Open in browser") {
          NSWorkspace.shared.open(model.config.meetingURL(code: call.code))
        }
      }
      .padding(30)
    case .failed(let message):
      VStack(spacing: 12) {
        Problem(title: "Couldn't join the call", message: message)
        HStack {
          Button("Try again") { Task { await call.start(model) } }
          Button("Open in browser") {
            NSWorkspace.shared.open(model.config.meetingURL(code: call.code))
          }
        }
      }
      .padding(30)
    case .lobby:
      CallLobby()
    case .room:
      CallRoom()
    case .left(let state):
      CallEnded(state: state)
    }
  }
}

struct CallWebView: NSViewRepresentable {
  let webView: WKWebView

  func makeNSView(context: Context) -> NSView {
    let container = NSView()
    webView.removeFromSuperview()
    webView.frame = container.bounds
    webView.autoresizingMask = [.width, .height]
    container.addSubview(webView)
    return container
  }

  func updateNSView(_ container: NSView, context: Context) {}

  static func dismantleNSView(_ container: NSView, coordinator: ()) {
    container.subviews.forEach { $0.removeFromSuperview() }
  }
}

private struct Banner: View {
  let text: String
  let icon: String

  var body: some View {
    Label(text, systemImage: icon)
      .font(.callout)
      .padding(.horizontal, 14)
      .padding(.vertical, 8)
      .background(.regularMaterial, in: .capsule)
      .shadow(radius: 6)
  }
}

private struct CallLobby: View {
  @Environment(CallModel.self) private var call

  var body: some View {
    HStack(alignment: .center, spacing: 36) {
      VStack(spacing: 14) {
        CallWebView(webView: call.webView)
          .overlay {
            if call.snapshot == nil { ProgressView().controlSize(.large) }
          }
          .aspectRatio(16 / 9, contentMode: .fit)
          .background(.black)
          .clipShape(.rect(cornerRadius: 14))
        LobbyToggles()
      }
      .frame(maxWidth: .infinity)
      LobbyDetails()
        .frame(width: 320)
    }
    .padding(36)
    .frame(maxWidth: 1180, maxHeight: .infinity)
  }
}

private struct LobbyToggles: View {
  @Environment(CallModel.self) private var call

  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 10) {
        if let snapshot = call.snapshot {
          ForEach(devices(snapshot), id: \.self) { device in
            LobbyToggle(
              device: device, on: snapshot.isOn(device), blocked: call.problem(device) == .blocked
            ) {
              Task { await call.turn(device, on: !snapshot.isOn(device)) }
            }
          }
          if !snapshot.canAudio {
            Text(
              snapshot.listenOnly
                ? "You'll join watching and listening. The live transcript is under More."
                : "You'll join listening. Ask to speak once you're in."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
          }
        }
      }
      .frame(minHeight: 32)
      if let snapshot = call.snapshot {
        ForEach(devices(snapshot), id: \.self) { device in
          if let problem = call.problem(device) {
            MediaNote(device: device, problem: problem)
          }
        }
      }
    }
  }

  private func devices(_ snapshot: CallSnapshot) -> [MediaDevice] {
    MediaDevice.allCases.filter { device in
      snapshot.can(device) && (device == .microphone || call.kind != .audioRoom)
    }
  }
}

private struct LobbyToggle: View {
  let device: MediaDevice
  let on: Bool
  let blocked: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: on ? device.icon : device.offIcon)
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(Capsule().fill(on ? Color.white.opacity(0.12) : Color.red))
        .foregroundStyle(.white)
        .contentShape(.capsule)
    }
    .buttonStyle(.plain)
    .help(blocked ? "Allow it in System Settings" : title)
  }

  private var title: String {
    if blocked { return "\(device.shortName) blocked" }
    return on ? "\(device.shortName) on" : "\(device.shortName) off"
  }
}

private struct MediaNote: View {
  let device: MediaDevice
  let problem: MediaProblem

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
      Text(problem.message(for: device))
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if problem == .blocked {
        Button("Open System Settings") { SystemMedia.openSettings(device) }
      }
    }
    .padding(10)
    .background(.white.opacity(0.06), in: .rect(cornerRadius: 10))
  }
}

extension MediaDevice {
  var shortName: String { self == .microphone ? "Mic" : "Camera" }
  var icon: String { self == .microphone ? "mic.fill" : "video.fill" }
  var offIcon: String { self == .microphone ? "mic.slash.fill" : "video.slash.fill" }
}

private struct LobbyDetails: View {
  @Environment(CallModel.self) private var call

  var body: some View {
    let snapshot = call.snapshot
    let waiting = snapshot?.waitlisted == true
    let otherDevices = Int(call.detail?.me.devicesInCall ?? 0)
    VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Ready to join?").foregroundStyle(.secondary)
        Text(call.title).font(.title.weight(.semibold))
        if let name = snapshot?.name, !name.isEmpty {
          Text("\(call.kind.label) · you'll join as \(name)").foregroundStyle(.secondary)
        }
      }
      WhoIsIn(names: others)
      if let snapshot {
        DisclosureGroup {
          DevicePickers(snapshot: snapshot, kind: call.kind)
            .padding(.top, 8)
        } label: {
          VStack(alignment: .leading, spacing: 1) {
            Text("Devices").fontWeight(.medium)
            Text(
              call.kind == .audioRoom
                ? "Microphone and speaker" : "Microphone, camera and speaker"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
          }
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
      }
      if otherDevices > 0 && !waiting {
        VStack(alignment: .leading, spacing: 8) {
          Label("You're already in this call on another device", systemImage: "laptopcomputer.and.iphone")
            .fontWeight(.medium)
          Text("Switch here to leave it there, or join on both.")
            .font(.caption)
            .foregroundStyle(.secondary)
          Button {
            Task { await call.switchHere() }
          } label: {
            Label(call.switching ? "Switching…" : "Switch here", systemImage: "arrow.left.arrow.right")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
          .disabled(call.switching || snapshot == nil)
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.orange.opacity(0.4)))
      }
      VStack(spacing: 8) {
        Group {
          if otherDevices > 0 && !waiting {
            joinButton(waiting: waiting, otherDevices: otherDevices).buttonStyle(.bordered)
          } else {
            joinButton(waiting: waiting, otherDevices: otherDevices).buttonStyle(.borderedProminent)
          }
        }
        .controlSize(.large)
        .disabled(waiting || snapshot == nil)
        if let snapshot, !waiting, snapshot.canAudio {
          Text(goingIn(snapshot))
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
      }
    }
  }

  private var others: [String] {
    guard let detail = call.detail else { return [] }
    return detail.othersInCall(excluding: detail.me.id).map(\.name)
  }

  private func joinButton(waiting: Bool, otherDevices: Int) -> some View {
    Button {
      call.run(.join)
    } label: {
      Text(
        waiting
          ? "Waiting for the host to let you in…"
          : otherDevices > 0 ? "Join on this device too" : "Join now"
      )
      .frame(maxWidth: .infinity)
    }
  }

  private func goingIn(_ snapshot: CallSnapshot) -> String {
    let mic = "mic \(snapshot.audioOn ? "on" : "off")"
    let camera = call.kind == .audioRoom ? "" : " and camera \(snapshot.videoOn ? "on" : "off")"
    return "You'll go in with your \(mic)\(camera)."
  }
}

private struct WhoIsIn: View {
  let names: [String]

  var body: some View {
    if names.isEmpty {
      Text("Nobody is in yet. You'll be the first.").foregroundStyle(.secondary)
    } else {
      HStack(spacing: 8) {
        LiveDot()
        Text("\(Names.list(names)) \(names.count == 1 ? "is" : "are") in the call")
      }
    }
  }
}

private struct DevicePickers: View {
  let snapshot: CallSnapshot
  let kind: MeetingKind
  @Environment(CallModel.self) private var call

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      picker("Microphone", kind: "audio", devices: snapshot.devices.audio, current: snapshot.current.audio)
      if kind != .audioRoom {
        picker("Camera", kind: "video", devices: snapshot.devices.video, current: snapshot.current.video)
      }
      picker("Speaker", kind: "speaker", devices: snapshot.devices.speaker, current: snapshot.current.speaker)
    }
  }

  @ViewBuilder
  private func picker(_ title: String, kind: String, devices: [CallDevice], current: String?)
    -> some View
  {
    if !devices.isEmpty {
      Picker(
        title,
        selection: Binding(
          get: { current ?? "" },
          set: { call.run(.device(kind: kind, id: $0)) })
      ) {
        if current == nil || !devices.contains(where: { $0.id == current }) {
          Text("Default").tag(current ?? "")
        }
        ForEach(devices) { device in
          Text(device.label).tag(device.id)
        }
      }
    }
  }
}

private struct CallRoom: View {
  @Environment(CallModel.self) private var call

  var body: some View {
    HStack(spacing: 0) {
      VStack(spacing: 0) {
        RoomHeader()
        CallWebView(webView: call.webView)
          .overlay(alignment: .top) {
            if call.snapshot?.roomState == "disconnected" {
              Banner(text: "Reconnecting…", icon: "wifi.exclamationmark").padding(.top, 12)
            }
          }
        Dock()
      }
      if let panel = call.panel {
        Divider()
        CallSidePanel(panel: panel)
          .frame(width: 340)
          .background(.background)
      }
    }
  }
}

private struct RoomHeader: View {
  @Environment(CallModel.self) private var call

  var body: some View {
    HStack(spacing: 10) {
      KindDot(call.kind)
      Text(call.title).font(.headline).lineLimit(1)
      Text(call.kind.label).foregroundStyle(.secondary)
      if let started = call.snapshot?.started {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          Text(Clock.elapsed(context.date.timeIntervalSince(started)))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
      }
      if call.snapshot?.isRecording == true {
        Pill(text: "Recording", tone: .danger)
      }
      Spacer()
      if let people = call.snapshot?.people {
        Label("\(Int(people)) in the call", systemImage: "person.2")
          .foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
  }
}

private struct Dock: View {
  @Environment(CallModel.self) private var call

  var body: some View {
    HStack(spacing: 10) {
      if let snapshot = call.snapshot {
        if snapshot.needsStage, let next = StageAction.next(for: snapshot.stage) {
          Button(next.label) { call.run(.stage(next.action)) }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        DockButton(
          icon: snapshot.audioOn ? "mic.fill" : "mic.slash.fill",
          label: micLabel(snapshot),
          tint: snapshot.audioOn ? nil : .red
        ) { Task { await call.turn(.microphone, on: !snapshot.audioOn) } }
        .disabled(!snapshot.canAudio)
        if call.kind != .audioRoom {
          DockButton(
            icon: snapshot.videoOn ? "video.fill" : "video.slash.fill",
            label: cameraLabel(snapshot),
            tint: snapshot.videoOn ? nil : .red
          ) { Task { await call.turn(.camera, on: !snapshot.videoOn) } }
          .disabled(!snapshot.canVideo)
        }
        if snapshot.canShare {
          DockButton(
            icon: "rectangle.on.rectangle",
            label: snapshot.sharing ? "Stop sharing" : "Share screen",
            tint: snapshot.sharing ? .accentColor : nil
          ) { call.run(.share(!snapshot.sharing)) }
        }
        Divider().frame(height: 28)
        DockButton(
          icon: "message", label: "Chat", tint: call.panel == .chat ? .accentColor : nil
        ) { call.toggle(.chat) }
        DockButton(
          icon: "person.2", label: "People", tint: call.panel == .people ? .accentColor : nil
        ) { call.toggle(.people) }
        MoreMenu(snapshot: snapshot)
        LeaveButton()
      }
    }
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity)
  }

  private func micLabel(_ snapshot: CallSnapshot) -> String {
    if !snapshot.canAudio { return "Ask to speak to unmute" }
    if let problem = call.problem(.microphone) { return problem.message(for: .microphone) }
    return snapshot.audioOn ? "Mute" : "Unmute"
  }

  private func cameraLabel(_ snapshot: CallSnapshot) -> String {
    if let problem = call.problem(.camera) { return problem.message(for: .camera) }
    return snapshot.videoOn ? "Turn camera off" : "Turn camera on"
  }
}

private struct DockButton: View {
  let icon: String
  let label: String
  var tint: Color?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.system(size: 16, weight: .medium))
        .frame(width: 44, height: 44)
        .background(Circle().fill(tint ?? Color.white.opacity(0.12)))
        .foregroundStyle(.white)
        .contentShape(.circle)
    }
    .buttonStyle(.plain)
    .help(label)
    .accessibilityLabel(label)
  }
}

private struct MoreMenu: View {
  let snapshot: CallSnapshot
  @Environment(CallModel.self) private var call

  var body: some View {
    Menu {
      Button(call.panel == .transcript ? "Hide transcript" : "Transcript", systemImage: "text.quote") {
        call.toggle(.transcript)
      }
      if snapshot.canRecord && call.detail?.protected != true {
        Button(
          snapshot.isRecording ? "Stop recording" : "Record",
          systemImage: snapshot.isRecording ? "stop.fill" : "record.circle"
        ) { call.run(.record(!snapshot.isRecording)) }
      }
      Menu("Devices") {
        DevicePickers(snapshot: snapshot, kind: call.kind)
      }
      Divider()
      Button("Full screen", systemImage: "arrow.up.left.and.arrow.down.right") {
        NSApp.keyWindow?.toggleFullScreen(nil)
      }
    } label: {
      Image(systemName: "ellipsis")
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .frame(width: 44, height: 44)
    .background(Circle().fill(Color.white.opacity(0.12)))
    .help("More")
  }
}

private struct LeaveButton: View {
  @Environment(CallModel.self) private var call

  var body: some View {
    if call.detail?.me.canControl == true {
      Menu {
        Button("Leave the call") { call.run(.leave) }
        Button("End for everyone", role: .destructive) { Task { await call.endForEveryone() } }
      } label: {
        Label("Leave", systemImage: "phone.down.fill")
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .padding(.horizontal, 16)
      .frame(height: 44)
      .background(Capsule().fill(.red))
    } else {
      Button {
        call.run(.leave)
      } label: {
        Label("Leave", systemImage: "phone.down.fill")
          .padding(.horizontal, 16)
          .frame(height: 44)
          .background(Capsule().fill(.red))
          .foregroundStyle(.white)
      }
      .buttonStyle(.plain)
    }
  }
}

private struct CallSidePanel: View {
  let panel: CallPanel
  @Environment(CallModel.self) private var call

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(panel.title).font(.headline)
        Spacer()
        Button {
          call.panel = nil
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.borderless)
        .help("Close \(panel.title)")
      }
      .padding(12)
      Divider()
      if let detail = call.detail {
        switch panel {
        case .chat: ChatView(meetingId: detail.id)
        case .people: CallPeople(detail: detail)
        case .transcript: TranscriptFeed(meetingId: detail.id)
        }
      } else {
        Spacer()
      }
    }
  }
}

private struct CallPeople: View {
  let detail: MeetingDetail

  var body: some View {
    let present = detail.people.filter { !$0.removed }
    let inCall = present.filter(\.inCall)
    let away = present.filter { !$0.inCall }
    List {
      if !inCall.isEmpty {
        Section("In the call (\(inCall.count))") {
          ForEach(inCall) { PersonRow(person: $0, isMe: $0.id == detail.me.id) }
        }
      }
      if !away.isEmpty {
        Section("Not here (\(away.count))") {
          ForEach(away) { PersonRow(person: $0, isMe: $0.id == detail.me.id) }
        }
      }
    }
    .listStyle(.plain)
  }
}

private struct CallEnded: View {
  let state: String
  @Environment(AppModel.self) private var model
  @Environment(CallModel.self) private var call
  @Environment(\.openWindow) private var openWindow
  @Environment(\.dismiss) private var dismiss
  @State private var rejoining = false

  var body: some View {
    let ending = CallPage.ending(state)
    VStack(spacing: 28) {
      VStack(spacing: 14) {
        Image(systemName: "phone.down.fill")
          .font(.title2)
          .frame(width: 52, height: 52)
          .background(.quaternary, in: .circle)
        VStack(spacing: 4) {
          Text(ending.title).font(.title2.weight(.semibold))
          Text("\(call.title) · \(ending.description)")
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        HStack {
          Button {
            model.navigator.open(call.code)
            openWindow(id: "main")
            dismiss()
          } label: {
            Label("Back to meeting", systemImage: "arrow.left")
          }
          if state != "rejected" {
            Button {
              rejoining = true
              Task {
                await call.rejoin()
                rejoining = false
              }
            } label: {
              Label(rejoining ? "Rejoining…" : "Rejoin", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
            .disabled(rejoining)
          }
        }
        .controlSize(.large)
      }
      if call.detail?.recap == true && (state == "left" || state == "ended") {
        VStack(alignment: .leading, spacing: 8) {
          Label("Your recap is on its way", systemImage: "doc.text").font(.headline)
          Text(
            "The summary and transcript show up on the meeting's Recaps tab and in your Inbox a few minutes after the call ends."
          )
          .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator))
      }
    }
    .frame(maxWidth: 440)
    .padding(30)
  }
}
