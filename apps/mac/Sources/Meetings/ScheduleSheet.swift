import AppKit
import ConvexMobile
import MeetingsCore
import SwiftUI

struct ScheduleSheet: View {
  let org: Org
  let viewerId: String?
  let onCreated: ((String) -> Void)?
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var members = Live<Page<OrgMember>>()
  @State private var title = ""
  @State private var kind: MeetingKind
  @State private var start: Date
  @State private var minutes: Int
  @State private var recap: Bool
  @State private var invitees: Set<String> = []
  @State private var saving = false
  @State private var error: String?

  init(
    org: Org, viewerId: String?, settings: UserSettings?, start: Date? = nil,
    onCreated: ((String) -> Void)? = nil
  ) {
    self.org = org
    self.viewerId = viewerId
    self.onCreated = onCreated
    _kind = State(initialValue: settings?.defaultKind ?? .groupCall)
    _minutes = State(initialValue: Int(settings?.defaultMinutes ?? 30))
    _recap = State(initialValue: settings?.defaultRecap ?? true)
    _start = State(initialValue: start.flatMap { $0 > .now ? $0 : nil } ?? Self.nextSlot(after: .now))
  }

  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section {
          TextField("Title", text: $title, prompt: Text("Weekly sync"))
          Picker("Kind", selection: $kind) {
            ForEach(MeetingKind.allCases) { kind in
              Text(kind.label).tag(kind)
            }
          }
          Text(kind.summary).font(.caption).foregroundStyle(.secondary)
        }
        Section {
          DatePicker(
            "Starts", selection: $start, in: Date.now...,
            displayedComponents: [.date, .hourAndMinute])
          Picker("Length", selection: $minutes) {
            ForEach(lengths, id: \.self) { length in
              Text(Clock.duration(TimeInterval(length * 60))).tag(length)
            }
          }
          LabeledContent("Time zone", value: TimeZone.current.identifier)
          Toggle("Write a recap after each call", isOn: $recap)
        }
        Section("Invite people") {
          people
        }
      }
      .formStyle(.grouped)
      Divider()
      HStack {
        if let error {
          Text(error).foregroundStyle(.red).lineLimit(2)
        }
        Spacer()
        Button("Cancel", role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
        Button(saving ? "Scheduling…" : "Schedule") { Task { await save() } }
          .keyboardShortcut(.defaultAction)
          .disabled(saving || trimmedTitle.isEmpty)
      }
      .padding(16)
    }
    .frame(width: 480, height: 600)
    .task {
      await members.follow(
        model.client, Api.members, ["orgId": org.id, "paginationOpts": Api.page(100)],
        onError: model.handle)
    }
  }

  @ViewBuilder
  private var people: some View {
    switch members.state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity)
    case .failed(let error):
      Text(Failure.message(error)).foregroundStyle(.secondary)
    case .loaded(let page):
      let others = page.page.filter { $0.userId != viewerId }
      if others.isEmpty {
        Text("Nobody else is in \(org.name) yet.").foregroundStyle(.secondary)
      } else {
        ForEach(others) { member in
          Toggle(isOn: invited(member.userId)) {
            HStack(spacing: 10) {
              Avatar(name: member.name, url: member.imageUrl, size: 24)
              VStack(alignment: .leading, spacing: 1) {
                Text(member.name)
                if let email = member.email {
                  Text(email).font(.caption).foregroundStyle(.secondary)
                }
              }
            }
          }
        }
      }
    }
  }

  private var trimmedTitle: String {
    title.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var lengths: [Int] {
    Set([15, 30, 45, 60, 90, 120, minutes]).sorted()
  }

  private func invited(_ userId: String) -> Binding<Bool> {
    Binding(
      get: { invitees.contains(userId) },
      set: { chosen in
        if chosen { invitees.insert(userId) } else { invitees.remove(userId) }
      })
  }

  private func save() async {
    saving = true
    error = nil
    do {
      let created: CreatedMeeting = try await model.client.mutation(
        Api.create,
        with: [
          "orgId": org.id,
          "title": trimmedTitle,
          "kind": kind.rawValue,
          "recap": recap,
          "startsAt": (start.timeIntervalSince1970 * 1000).rounded(),
          "minutes": Double(minutes),
          "timeZone": TimeZone.current.identifier,
          "inviteeIds": invitees.sorted().map { $0 as ConvexEncodable? },
        ])
      if let onCreated { onCreated(created.code) } else { model.navigator.open(created.code) }
      dismiss()
    } catch {
      self.error = Failure.message(error)
      model.handle(error)
    }
    saving = false
  }

  private static func nextSlot(after date: Date) -> Date {
    let calendar = Calendar.current
    var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    let minute = parts.minute ?? 0
    parts.minute = minute - minute % 30 + 30
    return calendar.date(from: parts) ?? date
  }
}
