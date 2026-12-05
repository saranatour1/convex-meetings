import AppKit
import MeetingsCore
import SwiftUI

struct MeetingView: View {
  let code: String
  @Environment(AppModel.self) private var model
  @Environment(\.openWindow) private var openWindow
  @State private var meeting = Live<MeetingDetail?>()
  @State private var replying = false
  @State private var actionError: String?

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
      Problem(title: "Meeting not found", message: "You may have been removed, or it was cancelled.")
    case .loaded(let detail?):
      HSplitView {
        overview(detail)
          .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
        ChatView(meetingId: detail.id)
          .frame(minWidth: 300, idealWidth: 360, maxHeight: .infinity)
      }
      .navigationTitle(detail.title)
    }
  }

  private func overview(_ detail: MeetingDetail) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 8) {
            status(detail)
            Text(detail.title).font(.title.bold())
          }
          if let time = detail.time {
            Text(
              Schedule.summary(start: time.start, end: time.end, repeats: time.rrule != nil, now: .now)
            )
            .foregroundStyle(.secondary)
          }
          if let description = detail.description, !description.isEmpty {
            Text(description)
          }
          if let location = detail.location, !location.isEmpty {
            Label(location, systemImage: "mappin.and.ellipse").foregroundStyle(.secondary)
          }
        }

        HStack {
          Button {
            openWindow(
              id: "call",
              value: CallRequest(meetingId: detail.id, code: detail.code, title: detail.title))
          } label: {
            Label("Join", systemImage: "video.fill")
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
          .disabled(detail.endedAt != nil || detail.me.removed)

          Button("Open in browser") {
            NSWorkspace.shared.open(model.config.meetingURL(code: detail.link))
          }
          .controlSize(.large)
        }

        if detail.me.role != "host" && detail.endedAt == nil {
          reply(detail)
        }

        if let actionError {
          Text(actionError).foregroundStyle(.red)
        }

        people(detail)
      }
      .padding(24)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder
  private func status(_ detail: MeetingDetail) -> some View {
    if detail.endedAt != nil {
      Text("Ended").font(.caption.bold()).foregroundStyle(.secondary)
    } else if detail.people.contains(where: \.inCall) {
      Text("LIVE")
        .font(.caption.bold())
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.red, in: .capsule)
        .foregroundStyle(.white)
    }
  }

  private func reply(_ detail: MeetingDetail) -> some View {
    HStack {
      Text("Going?").foregroundStyle(.secondary)
      Button("Going") { Task { await respond(detail, .accepted) } }
        .buttonStyle(.bordered)
        .tint(detail.me.response == .accepted ? .green : nil)
      Button("Not going") { Task { await respond(detail, .declined) } }
        .buttonStyle(.bordered)
        .tint(detail.me.response == .declined ? .red : nil)
    }
    .disabled(replying)
  }

  private func people(_ detail: MeetingDetail) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("People").font(.headline)
      ForEach(detail.people) { person in
        HStack(spacing: 10) {
          Avatar(name: person.name, url: person.imageUrl)
          VStack(alignment: .leading, spacing: 1) {
            Text(person.name)
            Text(roleLine(person)).font(.caption).foregroundStyle(.secondary)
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
  }

  private func roleLine(_ person: Person) -> String {
    if person.agent != nil { return "AI agent" }
    if person.role == "host" { return "Host" }
    if person.isGuest { return "Guest" }
    switch person.response {
    case .accepted: return "Going"
    case .declined: return "Not going"
    case .pending: return "Hasn't replied"
    }
  }

  private func respond(_ detail: MeetingDetail, _ response: Response) async {
    replying = true
    actionError = nil
    do {
      try await model.client.mutation(
        Api.respond, with: ["meetingId": detail.id, "response": response.rawValue])
    } catch {
      actionError = Failure.message(error)
    }
    replying = false
  }
}

struct Avatar: View {
  let name: String
  let url: String?

  var body: some View {
    AsyncImage(url: url.flatMap(URL.init(string:))) { image in
      image.resizable().scaledToFill()
    } placeholder: {
      Text(String(name.prefix(1)).uppercased())
        .font(.caption.bold())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary)
    }
    .frame(width: 28, height: 28)
    .clipShape(.circle)
  }
}

struct ChatView: View {
  let meetingId: String
  @Environment(AppModel.self) private var model
  @State private var messages = Live<Page<ChatMessage>>()
  @State private var draft = ""
  @State private var sending = false
  @State private var error: String?

  var body: some View {
    VStack(spacing: 0) {
      Text("Chat")
        .font(.headline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
      Divider()
      list
      Divider()
      composer
    }
    .task(id: meetingId) {
      await messages.follow(
        model.client, Api.messages,
        ["meetingId": meetingId, "paginationOpts": Api.page(100)],
        onError: model.handle)
    }
  }

  @ViewBuilder
  private var list: some View {
    switch messages.state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(let error):
      Problem(title: "Couldn't load chat", message: Failure.message(error))
    case .loaded(let page) where page.page.isEmpty:
      ContentUnavailableView(
        "No messages yet", systemImage: "bubble.left.and.bubble.right",
        description: Text("Say hello."))
    case .loaded(let page):
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(page.page.reversed()) { message in
            MessageRow(message: message)
          }
        }
        .padding(12)
      }
      .defaultScrollAnchor(.bottom)
    }
  }

  private var composer: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let error { Text(error).font(.caption).foregroundStyle(.red) }
      HStack(alignment: .bottom) {
        TextField("Message", text: $draft, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .lineLimit(1...5)
          .onSubmit { Task { await send() } }
        Button("Send") { Task { await send() } }
          .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    .padding(12)
  }

  private func send() async {
    let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !body.isEmpty, !sending else { return }
    sending = true
    error = nil
    do {
      try await model.client.mutation(Api.send, with: ["meetingId": meetingId, "body": body])
      draft = ""
    } catch {
      self.error = Failure.message(error)
    }
    sending = false
  }
}

struct MessageRow: View {
  let message: ChatMessage

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Avatar(name: message.authorName, url: message.authorImageUrl)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(message.mine ? "You" : message.authorName).font(.subheadline.bold())
          Text(message.sentAt.formatted(date: .omitted, time: .shortened))
            .font(.caption)
            .foregroundStyle(.secondary)
          if message.pending {
            Text("Checking…").font(.caption).foregroundStyle(.secondary)
          }
        }
        Text(message.body).textSelection(.enabled)
      }
    }
  }
}
