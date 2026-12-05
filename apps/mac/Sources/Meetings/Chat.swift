import MeetingsCore
import SwiftUI

struct ChatView: View {
  let meetingId: String
  @Environment(AppModel.self) private var model
  @State private var messages = Live<Page<ChatMessage>>()
  @State private var draft = ""
  @State private var sending = false
  @State private var error: String?

  var body: some View {
    VStack(spacing: 0) {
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
          Text(Clock.time(message.sentAt))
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

struct TranscriptFeed: View {
  let meetingId: String
  @Environment(AppModel.self) private var model
  @State private var lines = Live<Page<TranscriptLine>>()

  var body: some View {
    content
      .task(id: meetingId) {
        await lines.follow(
          model.client, Api.transcript,
          ["meetingId": meetingId, "paginationOpts": Api.page(200)],
          onError: model.handle)
      }
  }

  @ViewBuilder
  private var content: some View {
    switch lines.state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(let error):
      Problem(title: "Couldn't load the transcript", message: Failure.message(error))
    case .loaded(let page) where page.page.isEmpty:
      ContentUnavailableView(
        "Nothing said yet", systemImage: "text.bubble",
        description: Text(
          "While a call is going, what people say in it shows up here as text, even if you're not in the call."
        ))
    case .loaded(let page):
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(page.page.reversed()) { line in
            VStack(alignment: .leading, spacing: 2) {
              HStack(spacing: 6) {
                Text(line.name).font(.subheadline.bold())
                Text(Clock.time(line.said)).font(.caption).foregroundStyle(.secondary)
              }
              Text(line.text).textSelection(.enabled)
            }
          }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .defaultScrollAnchor(.bottom)
    }
  }
}
