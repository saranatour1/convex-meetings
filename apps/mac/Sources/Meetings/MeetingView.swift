import AppKit
import MeetingsCore
import SwiftUI

struct MeetingView: View {
  let code: String
  @Environment(AppModel.self) private var model
  @State private var meeting = Live<MeetingDetail?>()

  var body: some View {
    content
      .task(id: code) {
        await meeting.follow(model.client, Api.meeting, ["code": code], onError: model.handle)
      }
  }

  @ViewBuilder
  private var content: some View {
    switch meeting.state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(let error):
      Problem(title: "Couldn't load this meeting", message: Failure.message(error))
    case .loaded(nil):
      VStack(spacing: 12) {
        Problem(
          title: "You're not in this meeting",
          message: "It may have been cancelled, or you need an invite. Open it in your browser to ask to join.")
        Button("Open in browser") { NSWorkspace.shared.open(model.config.pageURL(code: code)) }
      }
      .padding(30)
    case .loaded(let detail?):
      TimelineView(.everyMinute) { context in
        MeetingPage(detail: detail, now: context.date)
      }
      .navigationTitle(detail.title)
    }
  }
}

private struct MeetingPage: View {
  let detail: MeetingDetail
  let now: Date
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var navigator = model.navigator
    let tabs = MeetingTab.allCases.filter(shows)
    let current = tabs.contains(navigator.tab) ? navigator.tab : .overview
    VStack(alignment: .leading, spacing: 0) {
      MeetingHeader(detail: detail, now: now)
        .padding([.horizontal, .top], 28)
        .padding(.bottom, 18)
      Picker("Section", selection: $navigator.tab) {
        ForEach(tabs) { tab in
          Text(tab == .recaps ? "Recaps (\(detail.sessions.count))" : tab.title).tag(tab)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      .padding(.horizontal, 28)
      .padding(.bottom, 14)
      Divider()
      Group {
        switch current {
        case .overview: Overview(detail: detail)
        case .chat: ChatTab(detail: detail)
        case .transcript: TranscriptTab(detail: detail)
        case .recaps: Recaps(detail: detail)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  private func shows(_ tab: MeetingTab) -> Bool {
    switch tab {
    case .overview, .chat: true
    case .transcript: !detail.isPublicRoom
    case .recaps: !detail.sessions.isEmpty
    }
  }
}

private struct MeetingHeader: View {
  let detail: MeetingDetail
  let now: Date
  @Environment(AppModel.self) private var model
  @State private var copied = false
  @State private var replying = false
  @State private var confirmingCancel = false
  @State private var error: String?

  var body: some View {
    HStack(alignment: .bottom, spacing: 24) {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 6) {
          KindBadge(kind: detail.kind, room: room)
          StatusPill(status: status)
          if detail.me.isHost { Pill(text: "You're hosting") }
        }
        Text(detail.title).font(.title.weight(.semibold)).textSelection(.enabled)
        if let time = room ? nil : detail.time {
          Label(
            Clock.timeLine(
              start: time.start, end: time.end, timeZone: time.timeZone,
              repeats: time.rrule != nil, now: now),
            systemImage: "calendar"
          )
          .foregroundStyle(.secondary)
          .monospacedDigit()
        }
        if let location = detail.location, !location.isEmpty {
          Label(location, systemImage: "mappin.and.ellipse").foregroundStyle(.secondary)
        }
        if let description = detail.description, !description.isEmpty {
          Text(description).foregroundStyle(.secondary).textSelection(.enabled)
        }
        HStack(spacing: 6) {
          Text(detail.link)
            .font(.caption.monospaced())
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.quaternary, in: .rect(cornerRadius: 6))
            .textSelection(.enabled)
          Button {
            Clipboard.copy(link)
            copied = true
          } label: {
            Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "doc.on.doc")
          }
          .buttonStyle(.borderless)
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 8) {
        if !detail.me.isHost && !room && detail.endedAt == nil { reply }
        if detail.me.isHost { hostMenu }
        if detail.endedAt == nil && !detail.me.removed {
          JoinButton(code: detail.code)
            .buttonStyle(.borderedProminent)
        }
      }
      .controlSize(.large)
    }
    .confirmationDialog(
      room ? "Delete this room?" : "Cancel this meeting?", isPresented: $confirmingCancel
    ) {
      Button(room ? "Delete room" : "Cancel meeting", role: .destructive) {
        Task { await cancel() }
      }
      Button(room ? "Keep the room" : "Keep the meeting", role: .cancel) {}
    } message: {
      Text("Everyone invited is told, and the link stops working.")
    }
  }

  private var room: Bool { detail.isPublicRoom }

  private var link: URL {
    room ? model.config.roomLink(code: detail.code) : model.config.shareLink(code: detail.link)
  }

  private var status: MeetingStatus? {
    let time = room ? nil : detail.time
    return MeetingStatus.of(
      endedAt: detail.endedAt, live: detail.isLive, start: time?.start, end: time?.end, now: now)
  }

  private var reply: some View {
    HStack(spacing: 6) {
      ForEach([Response.accepted, .declined], id: \.self) { response in
        let chosen = detail.me.response == response
        let title = response == .accepted ? "Going" : "Not going"
        Button {
          Task { await respond(response) }
        } label: {
          if chosen { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
        .tint(chosen ? .accentColor : nil)
        .buttonStyle(.bordered)
      }
    }
    .disabled(replying)
  }

  private var hostMenu: some View {
    Menu {
      if !room {
        Button("Edit in browser", systemImage: "pencil") {
          NSWorkspace.shared.open(model.config.pageURL(code: detail.code))
        }
        Button("New link", systemImage: "arrow.clockwise") { Task { await newLink() } }
      }
      Divider()
      Button(room ? "Delete room" : "Cancel meeting", systemImage: "xmark", role: .destructive) {
        confirmingCancel = true
      }
    } label: {
      Label("More", systemImage: "ellipsis")
    }
    .fixedSize()
  }

  private func respond(_ response: Response) async {
    replying = true
    await run { try await model.client.mutation(Api.respond, with: ["meetingId": detail.id, "response": response.rawValue]) }
    replying = false
  }

  private func newLink() async {
    await run { try await model.client.mutation(Api.newLink, with: ["meetingId": detail.id]) }
  }

  private func cancel() async {
    await run {
      try await model.client.mutation(Api.cancel, with: ["meetingId": detail.id])
      model.navigator.route = .home
    }
  }

  private func run(_ work: () async throws -> Void) async {
    error = nil
    do {
      try await work()
    } catch {
      self.error = Failure.message(error)
      model.handle(error)
    }
  }
}

private struct Overview: View {
  let detail: MeetingDetail
  @Environment(AppModel.self) private var model

  var body: some View {
    ScrollView {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: 24) {
          people.frame(minWidth: 340, maxWidth: .infinity)
          if let lastCall = detail.lastCall {
            LastCall(detail: detail, session: lastCall).frame(width: 300)
          }
        }
        VStack(alignment: .leading, spacing: 24) {
          people
          if let lastCall = detail.lastCall { LastCall(detail: detail, session: lastCall) }
        }
      }
      .padding(28)
    }
  }

  private var people: some View {
    let sorted = detail.people.filter { !$0.removed }.sorted { $0.inCall && !$1.inCall }
    return VStack(alignment: .leading, spacing: 8) {
      SectionTitle(detail.isPublicRoom ? "People here" : "People (\(sorted.count))")
      RowList(items: sorted) { person in
        PersonRow(person: person, isMe: person.id == detail.me.id)
      }
    }
  }
}

struct PersonRow: View {
  let person: Person
  let isMe: Bool

  var body: some View {
    HStack(spacing: 10) {
      Avatar(name: person.name, url: person.imageUrl)
      VStack(alignment: .leading, spacing: 1) {
        Text(isMe ? "\(person.name) (you)" : person.name).lineLimit(1)
        Text(person.standing).font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      if person.inCall {
        Label("In the call", systemImage: "waveform")
          .font(.caption)
          .foregroundStyle(.green)
      }
    }
  }
}

private struct LastCall: View {
  let detail: MeetingDetail
  let session: MeetingSession
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Last call").font(.headline)
        Text(Clock.sessionSummary(session)).font(.caption).foregroundStyle(.secondary)
          .monospacedDigit()
      }
      Text(session.summary ?? fallback)
        .foregroundStyle(.secondary)
        .lineLimit(5)
      Button("See recaps") { model.navigator.tab = .recaps }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .card()
  }

  private var fallback: String {
    detail.recap
      ? "The summary shows up a few minutes after the call ends."
      : "Transcripts and summaries are off for this meeting."
  }
}

private struct ChatTab: View {
  let detail: MeetingDetail

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(
        detail.isPublicRoom
          ? "Everyone in this public room sees it."
          : "Only people invited to this meeting see it."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .padding(.horizontal, 28)
      .padding(.vertical, 10)
      Divider()
      ChatView(meetingId: detail.id)
    }
  }
}

private struct TranscriptTab: View {
  let detail: MeetingDetail

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(
        "What people say in the call shows up here while it's going, and is cleared when it ends."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .padding(.horizontal, 28)
      .padding(.vertical, 10)
      Divider()
      TranscriptFeed(meetingId: detail.id)
    }
  }
}

private struct Recaps: View {
  let detail: MeetingDetail
  @Environment(AppModel.self) private var model

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        ForEach(detail.sessions) { session in
          VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
              VStack(alignment: .leading, spacing: 2) {
                Text("Call \(Int(session.number))").font(.headline)
                Text(Clock.sessionSummary(session))
                  .font(.caption)
                  .foregroundStyle(.secondary)
                  .monospacedDigit()
              }
              Spacer()
              if session.hasTranscript {
                Image(systemName: "text.quote").foregroundStyle(.secondary).help("Has a transcript")
              }
              if session.hasRecording {
                Image(systemName: "video").foregroundStyle(.secondary).help("Has a recording")
              }
              if session.endedAt != nil {
                Button("Open recap") {
                  NSWorkspace.shared.open(
                    model.config.recapURL(code: detail.code, number: Int(session.number)))
                }
              }
            }
            Text(summary(session))
              .foregroundStyle(session.summary == nil ? .secondary : .primary)
              .textSelection(.enabled)
          }
          .padding(16)
          .frame(maxWidth: .infinity, alignment: .leading)
          .card()
        }
      }
      .padding(28)
    }
  }

  private func summary(_ session: MeetingSession) -> String {
    if let summary = session.summary { return summary }
    if session.endedAt == nil { return "This call is going now." }
    return detail.recap
      ? "The summary shows up a few minutes after the call ends."
      : "Transcripts and summaries are off for this meeting."
  }
}
