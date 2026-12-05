import AppKit
import MeetingsCore
import SwiftUI

struct HomePage: View {
  let meetings: LiveState<Page<MyMeeting>>
  let viewer: Viewer?
  let org: Org?
  let settings: UserSettings?
  @Environment(AppModel.self) private var model
  @State private var scheduling = false

  var body: some View {
    TimelineView(.everyMinute) { context in
      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          VStack(alignment: .leading, spacing: 4) {
            Text(greeting(now: context.date)).font(.largeTitle.weight(.semibold))
            Text(Clock.dayHeading(context.date)).foregroundStyle(.secondary)
          }
          Launchpad(org: org, scheduling: $scheduling)
          agenda(now: context.date)
        }
        .padding(28)
        .frame(maxWidth: 1040, alignment: .leading)
        .frame(maxWidth: .infinity)
      }
    }
    .navigationTitle("Home")
    .sheet(isPresented: $scheduling) {
      if let org {
        ScheduleSheet(org: org, viewerId: viewer?.id, settings: settings)
      }
    }
  }

  private func greeting(now: Date) -> String {
    let hello = Clock.greeting(now: now)
    guard let viewer else { return hello }
    return "\(hello), \(viewer.firstName)"
  }

  @ViewBuilder
  private func agenda(now: Date) -> some View {
    switch meetings {
    case .loading:
      ProgressView().frame(maxWidth: .infinity).padding(40)
    case .failed(let error):
      Problem(title: "Couldn't load meetings", message: Failure.message(error))
    case .loaded(let page):
      AgendaSections(agenda: Agenda(page.page, now: now), now: now)
    }
  }
}

private struct Launchpad: View {
  let org: Org?
  @Binding var scheduling: Bool
  @Environment(AppModel.self) private var model
  @Environment(\.openWindow) private var openWindow
  @State private var code = ""
  @State private var codeError: String?
  @State private var starting = false
  @State private var startError: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 0) {
        LaunchAction(
          icon: "video", title: "Start a call",
          description: "Opens your lobby with a new link to share."
        ) {
          Button {
            Task { await start() }
          } label: {
            Label(starting ? "Starting…" : "Start now", systemImage: "video.fill")
          }
          .buttonStyle(.borderedProminent)
          .disabled(org == nil || starting)
          if let startError { Text(startError).font(.caption).foregroundStyle(.red) }
        }
        Divider()
        LaunchAction(
          icon: "link", title: "Join with a code", description: "Paste a code or a full link."
        ) {
          HStack {
            TextField("abc-defg-hij", text: $code)
              .textFieldStyle(.roundedBorder)
              .font(.body.monospaced())
              .onSubmit(join)
            Button("Join", action: join)
          }
          if let codeError { Text(codeError).font(.caption).foregroundStyle(.red) }
        }
        Divider()
        LaunchAction(
          icon: "calendar.badge.clock", title: "Schedule",
          description: "Pick a day and a time, then invite people."
        ) {
          Button {
            scheduling = true
          } label: {
            Label("Schedule", systemImage: "plus")
          }
          .disabled(org == nil)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .card()
      if org == nil {
        HStack(spacing: 6) {
          Text("Join or create a workspace on the web to start and schedule calls.")
            .foregroundStyle(.secondary)
          Button("Open in browser") { NSWorkspace.shared.open(model.config.siteURL) }
            .buttonStyle(.link)
        }
        .font(.callout)
      }
    }
  }

  private func join() {
    guard let parsed = MeetingCode.parse(code) else {
      codeError = "Paste a code like abc-defg-hij, or a link."
      return
    }
    codeError = nil
    code = ""
    model.navigator.open(parsed)
    openWindow(id: "call", value: CallRequest(code: parsed))
  }

  private func start() async {
    guard let org else { return }
    starting = true
    startError = nil
    do {
      let created: CreatedMeeting = try await model.client.mutation(
        Api.startNow, with: ["orgId": org.id, "timeZone": TimeZone.current.identifier])
      model.navigator.open(created.code)
      openWindow(id: "call", value: CallRequest(code: created.code))
    } catch {
      startError = Failure.message(error)
      model.handle(error)
    }
    starting = false
  }
}

private struct LaunchAction<Content: View>: View {
  let icon: String
  let title: String
  let description: String
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 15, weight: .medium))
        .frame(width: 34, height: 34)
        .background(.quaternary, in: .rect(cornerRadius: 8))
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        Text(description).font(.callout).foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: 6) { content }
    }
    .padding(18)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

private struct AgendaSections: View {
  let agenda: Agenda
  let now: Date
  @Environment(AppModel.self) private var model

  var body: some View {
    if agenda.isEmpty {
      ContentUnavailableView(
        "Nothing coming up", systemImage: "calendar.badge.plus",
        description: Text("Calls you start, join or get invited to show up here.")
      )
      .padding(.vertical, 24)
      .overlay(
        RoundedRectangle(cornerRadius: 16).strokeBorder(.separator, style: .init(dash: [5, 4])))
    } else {
      VStack(alignment: .leading, spacing: 28) {
        if !agenda.live.isEmpty {
          VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Live now", live: true)
            RowList(items: agenda.live) { LiveRow(meeting: $0, now: now) }
          }
        }
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: 28) {
            main.frame(minWidth: 400, maxWidth: .infinity)
            if !agenda.recaps.isEmpty {
              recaps.frame(width: 320)
            }
          }
          VStack(alignment: .leading, spacing: 28) {
            main
            recaps
          }
        }
      }
    }
  }

  private var main: some View {
    VStack(alignment: .leading, spacing: 28) {
      if !agenda.needsReply.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          SectionTitle("Needs your reply")
          RowList(items: agenda.needsReply) { ReplyRow(meeting: $0) }
        }
      }
      if !agenda.upcoming.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          SectionTitle(title: "Coming up") {
            Button("All meetings") { NSWorkspace.shared.open(model.config.page("/meetings")) }
              .buttonStyle(.borderless)
          }
          ForEach(agenda.upcomingByDay()) { day in
            VStack(alignment: .leading, spacing: 6) {
              Text(Clock.dayLabel(day.start, now: now))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
              RowList(items: day.meetings) { UpcomingRow(meeting: $0, now: now) }
            }
            .padding(.top, 2)
          }
        }
      }
    }
  }

  @ViewBuilder
  private var recaps: some View {
    if !agenda.recaps.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        SectionTitle(title: "Recent recaps") {
          Button("Past meetings") {
            NSWorkspace.shared.open(model.config.page("/meetings"))
          }
          .buttonStyle(.borderless)
        }
        RowList(items: agenda.recaps) { RecapRow(meeting: $0) }
      }
    }
  }
}

private struct MeetingName: View {
  let meeting: MyMeeting
  var live = false

  var body: some View {
    HStack(spacing: 8) {
      KindDot(meeting.kind)
      Text(meeting.title).fontWeight(.medium).lineLimit(1)
      if live { Pill(text: "LIVE", tone: .live) }
    }
  }
}

private struct OpenMeeting<Label: View>: View {
  let code: String
  var tab: MeetingTab = .overview
  @ViewBuilder let label: Label
  @Environment(AppModel.self) private var model

  var body: some View {
    Button {
      model.navigator.open(code, tab: tab)
    } label: {
      label
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }
}

private struct Details: View {
  let text: String

  var body: some View {
    Text(text)
      .font(.caption)
      .foregroundStyle(.secondary)
      .monospacedDigit()
      .padding(.leading, 15)
  }
}

private struct LiveRow: View {
  let meeting: MyMeeting
  let now: Date

  var body: some View {
    HStack(spacing: 12) {
      OpenMeeting(code: meeting.code) {
        VStack(alignment: .leading, spacing: 2) {
          MeetingName(meeting: meeting, live: true)
          Details(
            text:
              "\(meeting.kind.label) · started \(Clock.ago(meeting.lastSession?.started ?? now, now: now)) · \(meeting.peopleInCall) in the call"
          )
        }
      }
      JoinButton(code: meeting.code)
    }
  }
}

private struct ReplyRow: View {
  let meeting: MyMeeting
  @Environment(AppModel.self) private var model
  @State private var replying = false

  var body: some View {
    HStack(spacing: 12) {
      OpenMeeting(code: meeting.code) {
        VStack(alignment: .leading, spacing: 2) {
          MeetingName(meeting: meeting)
          Details(
            text:
              "\(Clock.shortDate(meeting.start)) · \(Clock.span(meeting.start, meeting.end)) · \(meeting.kind.label)"
          )
        }
      }
      HStack(spacing: 6) {
        Button {
          Task { await reply(.accepted) }
        } label: {
          Label("Going", systemImage: "checkmark")
        }
        Button("Not going") { Task { await reply(.declined) } }
          .buttonStyle(.borderless)
      }
      .disabled(replying)
    }
  }

  private func reply(_ response: Response) async {
    replying = true
    do {
      try await model.client.mutation(
        Api.respond, with: ["meetingId": meeting.id, "response": response.rawValue])
    } catch {
      model.handle(error)
    }
    replying = false
  }
}

private struct UpcomingRow: View {
  let meeting: MyMeeting
  let now: Date

  var body: some View {
    HStack(spacing: 12) {
      OpenMeeting(code: meeting.code) {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 1) {
            Text(Clock.time(meeting.start)).font(.callout.weight(.medium))
            Text(Clock.time(meeting.end)).font(.caption).foregroundStyle(.secondary)
          }
          .monospacedDigit()
          .frame(width: 64, alignment: .leading)
          VStack(alignment: .leading, spacing: 2) {
            MeetingName(meeting: meeting)
            Details(text: meeting.repeats ? "\(meeting.kind.label) · repeats" : meeting.kind.label)
          }
        }
      }
      if Clock.startsSoon(meeting.start, now: now) {
        Pill(text: Clock.countdown(to: meeting.start, now: now), tone: .warning)
        JoinButton(code: meeting.code)
      } else {
        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
      }
    }
  }
}

private struct RecapRow: View {
  let meeting: MyMeeting

  var body: some View {
    HStack(spacing: 12) {
      OpenMeeting(code: meeting.code, tab: .recaps) {
        HStack(spacing: 12) {
          Image(systemName: "video")
            .foregroundStyle(.secondary)
            .frame(width: 34, height: 34)
            .background(.quaternary, in: .rect(cornerRadius: 8))
          VStack(alignment: .leading, spacing: 2) {
            Text(meeting.title).fontWeight(.medium).lineLimit(1)
            Text(
              "\(Clock.shortDate(meeting.start)) · \(Clock.span(meeting.start, meeting.end)) · \(meeting.kind.label)"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
          }
        }
      }
      OpenMeeting(code: meeting.code, tab: .recaps) {
        HStack(spacing: 4) {
          Image(systemName: "doc.text")
          Text("Recap")
          if meeting.lastSession?.hasRecording == true {
            Image(systemName: "video").foregroundStyle(.secondary)
          }
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
      }
      .fixedSize()
    }
  }
}
