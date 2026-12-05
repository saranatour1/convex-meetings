import AppKit
import ConvexMobile
import MeetingsCore
import SwiftUI

struct CalendarPage: View {
  let meetings: [MyMeeting]
  let org: Org?
  let viewer: Viewer?
  let settings: UserSettings?
  @Environment(AppModel.self) private var model
  @Environment(\.calendar) private var calendar
  @State private var moves: [String: Move] = [:]
  @State private var scheduling: SlotRequest?
  @State private var error: String?

  var body: some View {
    let navigator = model.navigator
    let range = CalendarGrid.range(navigator.calendarMode, date: navigator.calendarDate, calendar: calendar)
    let events = CalendarGrid.events(
      meetings, from: range.start, to: range.end, showDeclined: navigator.showDeclined, moves: moves)
    VStack(spacing: 0) {
      CalendarToolbar(canSchedule: org != nil, error: error) { scheduling = SlotRequest(start: nil) }
      Divider()
      TimelineView(.everyMinute) { context in
        switch navigator.calendarMode {
        case .week:
          WeekGrid(
            days: CalendarGrid.week(containing: navigator.calendarDate, calendar: calendar),
            events: events, now: context.date, onMove: reschedule, onSchedule: schedule)
        case .month:
          MonthGrid(
            weeks: CalendarGrid.month(containing: navigator.calendarDate, calendar: calendar),
            events: events, now: context.date, onSchedule: schedule)
        }
      }
    }
    .navigationTitle("Calendar")
    .onChange(of: meetings) { _, next in
      moves = moves.filter { id, move in
        guard let meeting = next.first(where: { $0.id == id }) else { return false }
        let minutes = Int((meeting.end.timeIntervalSince(meeting.start) / 60).rounded())
        return meeting.start != move.start || minutes != move.minutes
      }
    }
    .sheet(item: $scheduling) { request in
      if let org {
        ScheduleSheet(org: org, viewerId: viewer?.id, settings: settings, start: request.start) { _ in }
      }
    }
  }

  private func schedule(_ start: Date) {
    guard org != nil else { return }
    scheduling = SlotRequest(start: start)
  }

  private func reschedule(_ event: CalendarEvent, to move: Move) {
    guard move.start != event.start || move.minutes != event.minutes else { return }
    error = nil
    moves[event.meeting.id] = move
    Task {
      do {
        try await model.client.mutation(
          Api.reschedule,
          with: [
            "meetingId": event.meeting.id,
            "startsAt": (move.start.timeIntervalSince1970 * 1000).rounded(),
            "minutes": Double(move.minutes),
          ])
      } catch {
        moves[event.meeting.id] = nil
        self.error = Failure.message(error)
        model.handle(error)
      }
    }
  }
}

private struct SlotRequest: Identifiable {
  let start: Date?

  var id: Double { start?.timeIntervalSince1970 ?? 0 }
}

private struct CalendarToolbar: View {
  let canSchedule: Bool
  let error: String?
  let onSchedule: () -> Void
  @Environment(AppModel.self) private var model
  @Environment(\.calendar) private var calendar

  var body: some View {
    @Bindable var navigator = model.navigator
    HStack(spacing: 10) {
      Button("Today") { navigator.calendarDate = .now }
        .keyboardShortcut("t", modifiers: .command)
      HStack(spacing: 2) {
        Button { move(-1) } label: { Image(systemName: "chevron.left") }
          .keyboardShortcut(.leftArrow, modifiers: .command)
          .help(navigator.calendarMode == .week ? "Previous week" : "Previous month")
        Button { move(1) } label: { Image(systemName: "chevron.right") }
          .keyboardShortcut(.rightArrow, modifiers: .command)
          .help(navigator.calendarMode == .week ? "Next week" : "Next month")
      }
      .buttonStyle(.borderless)
      Text(CalendarGrid.title(navigator.calendarMode, date: navigator.calendarDate, calendar: calendar))
        .font(.title2.weight(.semibold))
        .monospacedDigit()
      Spacer()
      if let error {
        Text(error).font(.callout).foregroundStyle(.red).lineLimit(1)
      }
      Toggle(isOn: $navigator.showDeclined) {
        Label(
          navigator.showDeclined ? "Showing declined" : "Declined hidden",
          systemImage: navigator.showDeclined ? "eye" : "eye.slash")
      }
      .toggleStyle(.button)
      Picker("View", selection: $navigator.calendarMode) {
        ForEach(CalendarMode.allCases) { mode in
          Text(mode.title).tag(mode)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      Button(action: onSchedule) {
        Label("Schedule", systemImage: "plus")
      }
      .buttonStyle(.borderedProminent)
      .disabled(!canSchedule)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
  }

  private func move(_ count: Int) {
    model.navigator.calendarDate = CalendarGrid.step(
      model.navigator.calendarMode, from: model.navigator.calendarDate, by: count, calendar: calendar)
  }
}

private enum WeekMetrics {
  static let hourHeight: CGFloat = 48
  static let gutter: CGFloat = 56
  static let quarter = hourHeight / 4
  static let morning = 7
}

extension Edge {
  fileprivate static func facingCenter(_ column: Int, of columns: Int) -> Edge {
    column * 2 < columns ? .trailing : .leading
  }
}

private struct WeekGrid: View {
  let days: [Date]
  let events: [CalendarEvent]
  let now: Date
  let onMove: (CalendarEvent, Move) -> Void
  let onSchedule: (Date) -> Void
  @Environment(\.calendar) private var calendar

  var body: some View {
    VStack(spacing: 0) {
      WeekHeader(days: days, now: now)
      Divider()
      GeometryReader { viewport in
        ScrollViewReader { proxy in
          ScrollView(.vertical) {
            VStack(spacing: 0) {
              ForEach(0..<24, id: \.self) { hour in
                Color.clear.frame(height: WeekMetrics.hourHeight).id(hour)
              }
            }
            .frame(maxWidth: .infinity)
            .overlay {
              WeekColumns(days: days, events: events, now: now, onMove: onMove, onSchedule: onSchedule)
            }
          }
          .onChange(of: viewport.size.height, initial: true) {
            proxy.scrollTo(WeekMetrics.morning, anchor: .top)
          }
        }
      }
    }
  }
}

private struct WeekColumns: View {
  let days: [Date]
  let events: [CalendarEvent]
  let now: Date
  let onMove: (CalendarEvent, Move) -> Void
  let onSchedule: (Date) -> Void
  @Environment(\.calendar) private var calendar

  var body: some View {
    GeometryReader { geometry in
      let dayWidth = (geometry.size.width - WeekMetrics.gutter) / CGFloat(days.count)
      ZStack(alignment: .topLeading) {
        HourLines(days: days.count, dayWidth: dayWidth)
        Color.clear
          .contentShape(.rect)
          .onTapGesture(count: 2, coordinateSpace: .local) { point in
            slotTapped(at: point, dayWidth: dayWidth)
          }
        ForEach(CalendarGrid.segments(events, days: days, calendar: calendar)) { segment in
          EventBlock(
            segment: segment, frame: frame(of: segment, dayWidth: dayWidth), dayWidth: dayWidth,
            edge: .facingCenter(segment.day, of: days.count), now: now, onMove: onMove)
        }
        if let today = days.firstIndex(where: { calendar.isDate($0, inSameDayAs: now) }) {
          NowLine(
            x: WeekMetrics.gutter + CGFloat(today) * dayWidth,
            y: CGFloat(CalendarGrid.minute(of: now, calendar: calendar)) / 60 * WeekMetrics.hourHeight,
            width: dayWidth)
        }
      }
    }
  }

  private func frame(of segment: EventSegment, dayWidth: CGFloat) -> CGRect {
    let inner = dayWidth - 6
    let width = inner / CGFloat(segment.columns)
    let top = CGFloat(segment.startMinute) / 60 * WeekMetrics.hourHeight
    let height = CGFloat(segment.endMinute - segment.startMinute) / 60 * WeekMetrics.hourHeight
    return CGRect(
      x: WeekMetrics.gutter + CGFloat(segment.day) * dayWidth + 2 + CGFloat(segment.column) * width,
      y: top + 1, width: max(width - 2, 12), height: max(height - 2, 18))
  }

  private func slotTapped(at point: CGPoint, dayWidth: CGFloat) {
    guard point.x > WeekMetrics.gutter, dayWidth > 0 else { return }
    let index = min(days.count - 1, Int((point.x - WeekMetrics.gutter) / dayWidth))
    let start = CalendarGrid.slot(
      on: days[index], minute: Double(point.y / WeekMetrics.hourHeight * 60), calendar: calendar)
    if start > now { onSchedule(start) } else { NSSound.beep() }
  }
}

private struct WeekHeader: View {
  let days: [Date]
  let now: Date
  @Environment(AppModel.self) private var model
  @Environment(\.calendar) private var calendar

  var body: some View {
    HStack(spacing: 0) {
      Color.clear.frame(width: WeekMetrics.gutter, height: 1)
      ForEach(days, id: \.self) { day in
        let today = calendar.isDate(day, inSameDayAs: now)
        HStack(spacing: 6) {
          Text(day.formatted(.dateTime.weekday(.abbreviated)))
            .foregroundStyle(.secondary)
          Text(day.formatted(.dateTime.day()))
            .fontWeight(.semibold)
            .foregroundStyle(today ? Color.white : Color.primary)
            .frame(minWidth: 24, minHeight: 24)
            .background { if today { Circle().fill(Color.accentColor) } }
        }
        .font(.callout)
        .monospacedDigit()
        .frame(maxWidth: .infinity)
      }
    }
    .padding(.vertical, 8)
  }
}

private struct HourLines: View {
  let days: Int
  let dayWidth: CGFloat
  @Environment(\.calendar) private var calendar

  var body: some View {
    Canvas { context, size in
      let line = Color(nsColor: .separatorColor)
      for hour in 0...24 {
        let y = CGFloat(hour) * WeekMetrics.hourHeight
        var path = Path()
        path.move(to: CGPoint(x: WeekMetrics.gutter, y: y))
        path.addLine(to: CGPoint(x: size.width, y: y))
        context.stroke(path, with: .color(line), lineWidth: 0.5)
        guard hour > 0 && hour < 24 else { continue }
        let label = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        context.draw(
          Text(label.formatted(.dateTime.hour())).font(.caption2).foregroundStyle(.secondary),
          at: CGPoint(x: WeekMetrics.gutter - 8, y: y), anchor: .trailing)
      }
      for index in 0...days {
        let x = WeekMetrics.gutter + CGFloat(index) * dayWidth
        var path = Path()
        path.move(to: CGPoint(x: x, y: 0))
        path.addLine(to: CGPoint(x: x, y: size.height))
        context.stroke(path, with: .color(line), lineWidth: 0.5)
      }
    }
  }
}

private struct NowLine: View {
  let x: CGFloat
  let y: CGFloat
  let width: CGFloat

  var body: some View {
    HStack(spacing: 0) {
      Circle().fill(.red).frame(width: 8, height: 8)
      Rectangle().fill(.red).frame(height: 1.5)
    }
    .frame(width: width + 4)
    .position(x: x + width / 2, y: y)
    .allowsHitTesting(false)
  }
}

private struct EventBlock: View {
  let segment: EventSegment
  let frame: CGRect
  let dayWidth: CGFloat
  let edge: Edge
  let now: Date
  let onMove: (CalendarEvent, Move) -> Void
  @Environment(\.calendar) private var calendar
  @GestureState private var drag: CGSize = .zero
  @GestureState private var stretch: CGFloat = 0
  @State private var showing = false

  var body: some View {
    let event = segment.event
    let color = event.meeting.kind.color
    let offset = snapped(drag)
    let extra = (stretch / WeekMetrics.quarter).rounded() * WeekMetrics.quarter
    let height = max(18, frame.height + extra)
    VStack(alignment: .leading, spacing: 1) {
      Text(event.meeting.title)
        .font(.caption.weight(.semibold))
        .lineLimit(frame.height > 40 ? 2 : 1)
        .strikethrough(event.declined)
      if frame.height + extra > 30 {
        Text(timeText)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .monospacedDigit()
          .lineLimit(1)
      }
    }
    .padding(.leading, 8)
    .padding(.trailing, 4)
    .padding(.vertical, 3)
    .frame(width: frame.width, height: height, alignment: .topLeading)
    .background(
      color.opacity(event.tentative ? 0.1 : 0.22), in: .rect(cornerRadius: 6)
    )
    .overlay(alignment: .leading) {
      UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6).fill(color).frame(width: 3)
    }
    .overlay {
      if event.tentative {
        RoundedRectangle(cornerRadius: 6)
          .strokeBorder(color.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
      }
    }
    .overlay(alignment: .bottom) {
      if event.canMove && segment.endMinute < CalendarGrid.dayMinutes {
        ResizeHandle()
          .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
              .updating($stretch) { value, state, _ in state = value.translation.height }
              .onEnded { value in
                onMove(
                  event,
                  CalendarGrid.resized(
                    event, minutes: Double(value.translation.height / WeekMetrics.hourHeight * 60),
                    calendar: calendar))
              })
      }
    }
    .opacity(event.declined ? 0.5 : 1)
    .contentShape(.rect(cornerRadius: 6))
    .help(event.canMove ? "Drag to move, or drag the bottom edge to change the length" : event.meeting.title)
    .onTapGesture { showing = true }
    .gesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .global)
        .updating($drag) { value, state, _ in state = value.translation }
        .onEnded { value in
          let step = snapped(value.translation)
          onMove(
            event,
            CalendarGrid.moved(
              event, minutes: Double(step.height / WeekMetrics.hourHeight * 60),
              days: Int((step.width / max(dayWidth, 1)).rounded()), calendar: calendar))
        },
      including: event.canMove ? .all : .subviews
    )
    .popover(isPresented: $showing, arrowEdge: edge) {
      EventDetail(event: event, now: now)
    }
    .offset(offset)
    .position(x: frame.midX, y: frame.minY + height / 2)
    .zIndex(drag == .zero && stretch == 0 ? 0 : 1)
  }

  private var timeText: String {
    let preview: Move? =
      drag != .zero
      ? CalendarGrid.moved(
        segment.event, minutes: Double(snapped(drag).height / WeekMetrics.hourHeight * 60),
        days: Int((snapped(drag).width / max(dayWidth, 1)).rounded()), calendar: calendar)
      : stretch != 0
        ? CalendarGrid.resized(
          segment.event, minutes: Double(stretch / WeekMetrics.hourHeight * 60), calendar: calendar)
        : nil
    let start = preview?.start ?? segment.event.start
    let end = preview.map { $0.start.addingTimeInterval(Double($0.minutes) * 60) } ?? segment.event.end
    return Clock.span(start, end)
  }

  private func snapped(_ translation: CGSize) -> CGSize {
    CGSize(
      width: (translation.width / max(dayWidth, 1)).rounded() * dayWidth,
      height: (translation.height / WeekMetrics.quarter).rounded() * WeekMetrics.quarter)
  }
}

private struct ResizeHandle: View {
  var body: some View {
    Color.clear
      .frame(height: 6)
      .contentShape(.rect)
      .onHover { inside in
        if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
      }
  }
}

private struct MonthGrid: View {
  let weeks: [[Date]]
  let events: [CalendarEvent]
  let now: Date
  let onSchedule: (Date) -> Void
  @Environment(AppModel.self) private var model
  @Environment(\.calendar) private var calendar

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        ForEach(weeks.first ?? [], id: \.self) { day in
          Text(day.formatted(.dateTime.weekday(.abbreviated)))
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
      }
      .padding(.vertical, 8)
      Divider()
      GeometryReader { geometry in
        let height = geometry.size.height / CGFloat(max(weeks.count, 1))
        VStack(spacing: 0) {
          ForEach(weeks, id: \.self) { week in
            HStack(spacing: 0) {
              ForEach(Array(week.enumerated()), id: \.element) { column, day in
                DayCell(
                  day: day, events: CalendarGrid.on(day, events, calendar: calendar), now: now,
                  inMonth: calendar.isDate(day, equalTo: model.navigator.calendarDate, toGranularity: .month),
                  rows: max(1, Int((height - 30) / 20)), edge: .facingCenter(column, of: week.count),
                  onSchedule: onSchedule)
              }
            }
            .frame(height: height)
          }
        }
      }
    }
  }
}

private struct DayCell: View {
  let day: Date
  let events: [CalendarEvent]
  let now: Date
  let inMonth: Bool
  let rows: Int
  let edge: Edge
  let onSchedule: (Date) -> Void
  @Environment(AppModel.self) private var model
  @Environment(\.calendar) private var calendar

  var body: some View {
    let today = calendar.isDate(day, inSameDayAs: now)
    let shown = events.count > rows ? rows - 1 : rows
    VStack(alignment: .leading, spacing: 2) {
      Button {
        model.navigator.calendarDate = day
        model.navigator.calendarMode = .week
      } label: {
        Text(day.formatted(.dateTime.day()))
          .font(.callout.weight(today ? .semibold : .regular))
          .monospacedDigit()
          .foregroundStyle(today ? Color.white : inMonth ? Color.primary : Color.secondary.opacity(0.6))
          .frame(minWidth: 22, minHeight: 22)
          .background { if today { Circle().fill(Color.accentColor) } }
      }
      .buttonStyle(.plain)
      .help("Show this week")
      ForEach(events.prefix(max(0, shown))) { event in
        EventChip(event: event, edge: edge, now: now)
      }
      if events.count > shown {
        Text("\(events.count - shown) more")
          .font(.caption)
          .foregroundStyle(.secondary)
          .padding(.leading, 4)
      }
      Spacer(minLength: 0)
    }
    .padding(4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(inMonth ? Color.clear : Color.primary.opacity(0.03))
    .contentShape(.rect)
    .onTapGesture(count: 2) {
      let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
      if start > now { onSchedule(start) } else { NSSound.beep() }
    }
    .overlay(alignment: .trailing) { Rectangle().fill(.separator).frame(width: 0.5) }
    .overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 0.5) }
  }
}

private struct EventChip: View {
  let event: CalendarEvent
  let edge: Edge
  let now: Date
  @State private var showing = false

  var body: some View {
    Button { showing = true } label: {
      HStack(spacing: 5) {
        KindDot(event.meeting.kind)
        Text(Clock.time(event.start)).foregroundStyle(.secondary).monospacedDigit()
        Text(event.meeting.title).lineLimit(1).strikethrough(event.declined)
      }
      .font(.caption)
      .padding(.horizontal, 4)
      .padding(.vertical, 1)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        event.meeting.kind.color.opacity(event.tentative ? 0.06 : 0.14), in: .rect(cornerRadius: 4)
      )
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .opacity(event.declined ? 0.5 : 1)
    .popover(isPresented: $showing, arrowEdge: edge) {
      EventDetail(event: event, now: now)
    }
  }
}

private struct EventDetail: View {
  let event: CalendarEvent
  let now: Date
  @Environment(AppModel.self) private var model

  var body: some View {
    let meeting = event.meeting
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 6) {
        KindBadge(kind: meeting.kind)
        if meeting.role == "host" {
          Pill(text: "You're hosting")
        } else if meeting.response == .pending {
          Pill(text: "Needs your reply", tone: .warning)
        } else if meeting.response == .declined {
          Pill(text: "Not going")
        }
      }
      Text(meeting.title).font(.title3.weight(.semibold))
      Label(
        Clock.timeLine(
          start: event.start, end: event.end, timeZone: meeting.timeZone, repeats: meeting.repeats,
          now: now),
        systemImage: "calendar"
      )
      .foregroundStyle(.secondary)
      .monospacedDigit()
      if event.canMove {
        Text("Drag it to another time, or drag its bottom edge to change the length.")
          .font(.caption)
          .foregroundStyle(.secondary)
      } else if meeting.repeats && meeting.role == "host" {
        Text("Change repeating meetings on the website.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      HStack(spacing: 8) {
        Button("Open meeting") { model.navigator.open(meeting.code) }
        if joinable {
          JoinButton(code: meeting.code).buttonStyle(.borderedProminent)
        }
      }
      .controlSize(.large)
    }
    .padding(16)
    .frame(width: 320, alignment: .leading)
  }

  private var joinable: Bool {
    let meeting = event.meeting
    guard meeting.endedAt == nil else { return false }
    return meeting.isLive || (Clock.startsSoon(event.start, now: now) && event.end > now)
  }
}
