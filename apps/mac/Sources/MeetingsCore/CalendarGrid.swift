import Foundation

public enum CalendarMode: String, CaseIterable, Sendable, Identifiable {
  case week, month

  public var id: String { rawValue }
  public var title: String { self == .week ? "Week" : "Month" }
}

public struct CalendarEvent: Identifiable, Equatable, Sendable {
  public let meeting: MyMeeting
  public let start: Date
  public let end: Date

  public var id: String { "\(meeting.id)@\(Int(start.timeIntervalSince1970))" }
  public var canMove: Bool { meeting.role == "host" && meeting.rrule == nil && meeting.endedAt == nil }
  public var tentative: Bool { meeting.response == .pending }
  public var declined: Bool { meeting.response == .declined }
  public var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
}

public struct EventSegment: Identifiable, Equatable, Sendable {
  public let event: CalendarEvent
  public let day: Int
  public let startMinute: Double
  public let endMinute: Double
  public let column: Int
  public let columns: Int

  public var id: String { "\(event.id)#\(day)" }
}

public struct Move: Equatable, Sendable {
  public let start: Date
  public let minutes: Int

  public init(start: Date, minutes: Int) {
    self.start = start
    self.minutes = minutes
  }
}

public enum CalendarGrid {
  public static let snapMinutes = 15
  public static let slotMinutes = 30
  public static let dayMinutes = 24.0 * 60

  public static func events(
    _ meetings: [MyMeeting], from: Date, to: Date, showDeclined: Bool, moves: [String: Move] = [:]
  ) -> [CalendarEvent] {
    meetings
      .filter { showDeclined || $0.response != .declined }
      .flatMap { meeting -> [CalendarEvent] in
        if let move = moves[meeting.id] {
          let end = move.start.addingTimeInterval(Double(move.minutes) * 60)
          return move.start < to && end > from
            ? [CalendarEvent(meeting: meeting, start: move.start, end: end)] : []
        }
        let first = Recurrence.First(
          start: meeting.start, end: meeting.end,
          timeZone: TimeZone(identifier: meeting.timeZone) ?? .current)
        return Recurrence.occurrences(meeting.rrule, first: first, from: from, to: to).map {
          CalendarEvent(meeting: meeting, start: $0.start, end: $0.end)
        }
      }
      .sorted { $0.start == $1.start ? $0.end > $1.end : $0.start < $1.start }
  }

  public static func week(containing date: Date, calendar: Calendar) -> [Date] {
    let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
  }

  public static func month(containing date: Date, calendar: Calendar) -> [[Date]] {
    guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
    var start = week(containing: month.start, calendar: calendar)[0]
    var weeks: [[Date]] = []
    while start < month.end {
      weeks.append((0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! })
      start = calendar.date(byAdding: .day, value: 7, to: start)!
    }
    return weeks
  }

  public static func range(_ mode: CalendarMode, date: Date, calendar: Calendar) -> DateInterval {
    let days = mode == .week ? week(containing: date, calendar: calendar) : month(containing: date, calendar: calendar).flatMap { $0 }
    let first = days.first ?? calendar.startOfDay(for: date)
    let last = days.last ?? first
    return DateInterval(start: first, end: calendar.date(byAdding: .day, value: 1, to: last)!)
  }

  public static func step(_ mode: CalendarMode, from date: Date, by count: Int, calendar: Calendar) -> Date {
    mode == .week
      ? calendar.date(byAdding: .day, value: 7 * count, to: date)!
      : calendar.date(byAdding: .month, value: count, to: date)!
  }

  public static func title(_ mode: CalendarMode, date: Date, calendar: Calendar) -> String {
    let style = Date.FormatStyle(
      locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
    guard mode == .week else { return date.formatted(style.month(.wide).year()) }
    let days = week(containing: date, calendar: calendar)
    let first = days[0]
    let last = days[6]
    if calendar.isDate(first, equalTo: last, toGranularity: .month) {
      return first.formatted(style.month(.wide).year())
    }
    if calendar.isDate(first, equalTo: last, toGranularity: .year) {
      return "\(first.formatted(style.month(.abbreviated))) – \(last.formatted(style.month(.abbreviated).year()))"
    }
    return "\(first.formatted(style.month(.abbreviated).year())) – \(last.formatted(style.month(.abbreviated).year()))"
  }

  public static func on(_ day: Date, _ events: [CalendarEvent], calendar: Calendar) -> [CalendarEvent] {
    let next = calendar.date(byAdding: .day, value: 1, to: day)!
    return events.filter { $0.start < next && ($0.end > day || $0.start >= day) }
  }

  public static func segments(_ events: [CalendarEvent], days: [Date], calendar: Calendar) -> [EventSegment] {
    days.enumerated().flatMap { index, day in
      let next = calendar.date(byAdding: .day, value: 1, to: day)!
      return placed(on(day, events, calendar: calendar)).map { event, column, columns in
        let top = event.start <= day ? 0 : minute(of: event.start, calendar: calendar)
        let bottom = event.end >= next ? dayMinutes : minute(of: event.end, calendar: calendar)
        return EventSegment(
          event: event, day: index, startMinute: top, endMinute: max(top, bottom), column: column,
          columns: columns)
      }
    }
  }

  static func placed(_ events: [CalendarEvent]) -> [(CalendarEvent, Int, Int)] {
    var result: [(CalendarEvent, Int, Int)] = []
    var group: [(CalendarEvent, Int)] = []
    var columnEnds: [Date] = []
    var groupEnd = Date.distantPast
    let close = {
      result += group.map { ($0.0, $0.1, columnEnds.count) }
      group = []
      columnEnds = []
    }
    for event in events.sorted(by: { $0.start == $1.start ? $0.end > $1.end : $0.start < $1.start }) {
      if event.start >= groupEnd { close() }
      let end = max(event.end, event.start.addingTimeInterval(Double(snapMinutes) * 60))
      if let free = columnEnds.firstIndex(where: { $0 <= event.start }) {
        columnEnds[free] = end
        group.append((event, free))
      } else {
        columnEnds.append(end)
        group.append((event, columnEnds.count - 1))
      }
      groupEnd = max(groupEnd, end)
    }
    close()
    return result
  }

  public static func minute(of date: Date, calendar: Calendar) -> Double {
    let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
    return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) + Double(parts.second ?? 0) / 60
  }

  public static func time(on day: Date, minute: Double, calendar: Calendar) -> Date {
    let whole = Int(minute.rounded())
    if whole >= Int(dayMinutes) { return calendar.date(byAdding: .day, value: 1, to: day)! }
    return calendar.date(bySettingHour: max(0, whole) / 60, minute: max(0, whole) % 60, second: 0, of: day)!
  }

  public static func snap(_ date: Date, calendar: Calendar, step: Int = snapMinutes) -> Date {
    let day = calendar.startOfDay(for: date)
    let snapped = (minute(of: date, calendar: calendar) / Double(step)).rounded() * Double(step)
    return time(on: day, minute: snapped, calendar: calendar)
  }

  public static func slot(on day: Date, minute: Double, calendar: Calendar) -> Date {
    let step = Double(slotMinutes)
    return time(on: day, minute: (minute / step).rounded(.down) * step, calendar: calendar)
  }

  public static func moved(_ event: CalendarEvent, minutes: Double, days: Int, calendar: Calendar) -> Move {
    let shifted = calendar.date(byAdding: .day, value: days, to: event.start)!
    return Move(start: snap(shifted.addingTimeInterval(minutes * 60), calendar: calendar), minutes: event.minutes)
  }

  public static func resized(_ event: CalendarEvent, minutes: Double, calendar: Calendar) -> Move {
    let end = snap(event.end.addingTimeInterval(minutes * 60), calendar: calendar)
    let length = Int((end.timeIntervalSince(event.start) / 60).rounded())
    return Move(start: event.start, minutes: max(snapMinutes, length))
  }
}
