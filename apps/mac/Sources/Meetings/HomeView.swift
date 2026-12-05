import AppKit
import MeetingsCore
import SwiftUI

struct HomeView: View {
  @Environment(AppModel.self) private var model
  @State private var meetings = Live<Page<MyMeeting>>()
  @State private var viewer = Live<Viewer?>()
  @State private var unread = Live<Double>()
  @State private var selection: String?

  var body: some View {
    NavigationSplitView {
      TimelineView(.periodic(from: .now, by: 30)) { context in
        sidebar(now: context.date)
      }
      .navigationSplitViewColumnWidth(min: 260, ideal: 300)
    } detail: {
      if let selection {
        MeetingView(code: selection).id(selection)
      } else {
        ContentUnavailableView(
          "Pick a meeting", systemImage: "video",
          description: Text("Your live, upcoming and unanswered meetings are on the left."))
      }
    }
    .toolbar {
      ToolbarItem {
        Menu {
          if let viewer = viewer.value ?? nil {
            Text(viewer.email ?? viewer.name)
          }
          Button("Open Meetings in browser") { NSWorkspace.shared.open(model.config.siteURL) }
          Divider()
          Button("Sign out") { Task { await model.signOut() } }
        } label: {
          Label(viewer.value??.name ?? "Account", systemImage: "person.crop.circle")
        }
      }
    }
    .task { await meetings.follow(model.client, Api.myMeetings, ["paginationOpts": Api.page(100)], onError: model.handle) }
    .task { await viewer.follow(model.client, Api.viewer) }
    .task { await unread.follow(model.client, Api.unreadCount, onError: model.handle) }
    .onChange(of: unread.value) { _, count in
      NSApp.dockTile.badgeLabel = (count ?? 0) > 0 ? String(Int(count ?? 0)) : nil
    }
  }

  @ViewBuilder
  private func sidebar(now: Date) -> some View {
    switch meetings.state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(let error):
      Problem(title: "Couldn't load meetings", message: Failure.message(error))
    case .loaded(let page):
      let agenda = Agenda(page.page, now: now)
      if agenda.isEmpty {
        ContentUnavailableView(
          "Nothing coming up", systemImage: "calendar",
          description: Text("Schedule meetings on the web. They show up here."))
      } else {
        List(selection: $selection) {
          section("Live now", agenda.live, now: now)
          section("Needs your reply", agenda.needsReply, now: now)
          section("Coming up", agenda.comingUp, now: now)
        }
        .listStyle(.sidebar)
      }
    }
  }

  @ViewBuilder
  private func section(_ title: String, _ items: [MyMeeting], now: Date) -> some View {
    if !items.isEmpty {
      Section(title) {
        ForEach(items) { meeting in
          MeetingRow(meeting: meeting, now: now).tag(meeting.code)
        }
      }
    }
  }
}

struct MeetingRow: View {
  let meeting: MyMeeting
  let now: Date

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        if meeting.isLive {
          Text("LIVE")
            .font(.caption2.bold())
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(.red, in: .capsule)
            .foregroundStyle(.white)
        }
        Text(meeting.title).lineLimit(1)
      }
      Text(Schedule.summary(start: meeting.start, end: meeting.end, repeats: meeting.repeats, now: now))
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .padding(.vertical, 2)
  }
}

enum Schedule {
  static func summary(start: Date, end: Date, repeats: Bool, now: Date) -> String {
    let times = "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    if repeats { return "Repeats · \(times)" }
    let calendar = Calendar.current
    if calendar.isDate(start, inSameDayAs: now) { return "Today · \(times)" }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
      calendar.isDate(start, inSameDayAs: tomorrow)
    {
      return "Tomorrow · \(times)"
    }
    return "\(start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) · \(times)"
  }
}
