import AppKit
import MeetingsCore
import SwiftUI

struct HomeView: View {
  @Environment(AppModel.self) private var model
  @State private var meetings = Live<Page<MyMeeting>>()
  @State private var viewer = Live<Viewer?>()
  @State private var unread = Live<Double>()
  @State private var settings = Live<UserSettings>()
  @State private var orgs = Live<Page<Org>>()

  var body: some View {
    NavigationSplitView {
      TimelineView(.everyMinute) { context in
        Sidebar(meetings: meetings.value?.page ?? [], now: context.date)
      }
      .navigationSplitViewColumnWidth(min: 220, ideal: 250)
    } detail: {
      switch model.navigator.route {
      case .meeting(let code):
        MeetingView(code: code).id(code)
      case .calendar:
        CalendarPage(
          meetings: meetings.value?.page ?? [],
          org: Org.active(orgs.value?.page ?? [], settings: settings.value),
          viewer: viewer.value ?? nil,
          settings: settings.value)
      case .home, nil:
        HomePage(
          meetings: meetings.state,
          viewer: viewer.value ?? nil,
          org: Org.active(orgs.value?.page ?? [], settings: settings.value),
          settings: settings.value)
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
    .task {
      await meetings.follow(
        model.client, Api.myMeetings, ["paginationOpts": Api.page(200)], onError: model.handle)
    }
    .task { await viewer.follow(model.client, Api.viewer) }
    .task { await settings.follow(model.client, Api.settings, onError: model.handle) }
    .task {
      await orgs.follow(
        model.client, Api.myOrgs, ["paginationOpts": Api.page(50)], onError: model.handle)
    }
    .task { await unread.follow(model.client, Api.unreadCount, onError: model.handle) }
    .onChange(of: unread.value) { _, count in
      NSApp.dockTile.badgeLabel = (count ?? 0) > 0 ? String(Int(count ?? 0)) : nil
    }
  }
}

private struct Sidebar: View {
  let meetings: [MyMeeting]
  let now: Date
  @Environment(AppModel.self) private var model

  var body: some View {
    let agenda = Agenda(meetings, now: now)
    let navigator = model.navigator
    List(selection: Binding(get: { navigator.route }, set: { navigator.select($0) })) {
      Label("Home", systemImage: "house").tag(Route.home)
      Label("Calendar", systemImage: "calendar").tag(Route.calendar)
      if !agenda.live.isEmpty {
        Section("Live now") {
          ForEach(agenda.live) { meeting in
            SidebarRow(meeting: meeting, detail: "\(meeting.peopleInCall) in the call", live: true)
              .tag(Route.meeting(meeting.code))
          }
        }
      }
      if !agenda.upcoming.isEmpty {
        Section("Coming up") {
          ForEach(agenda.upcoming.prefix(6)) { meeting in
            SidebarRow(
              meeting: meeting,
              detail: "\(Clock.dayLabel(meeting.start, now: now)) · \(Clock.time(meeting.start))",
              live: false
            )
            .tag(Route.meeting(meeting.code))
          }
        }
      }
    }
    .listStyle(.sidebar)
  }
}

private struct SidebarRow: View {
  let meeting: MyMeeting
  let detail: String
  let live: Bool

  var body: some View {
    HStack(spacing: 8) {
      if live { LiveDot() } else { KindDot(meeting.kind) }
      VStack(alignment: .leading, spacing: 1) {
        Text(meeting.title).lineLimit(1)
        Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
      }
    }
  }
}
