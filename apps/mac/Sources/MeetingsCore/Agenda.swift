import Foundation

public struct Agenda: Equatable, Sendable {
  public struct Day: Equatable, Sendable, Identifiable {
    public let start: Date
    public let meetings: [MyMeeting]

    public var id: Date { start }
  }

  public let live: [MyMeeting]
  public let needsReply: [MyMeeting]
  public let upcoming: [MyMeeting]
  public let recaps: [MyMeeting]

  public init(_ meetings: [MyMeeting], now: Date) {
    live = meetings.filter(\.isLive)
    let future =
      meetings
      .filter { $0.endedAt == nil && $0.response != .declined }
      .filter { $0.end > now && $0.peopleInCall == 0 }
      .sorted { $0.start < $1.start }
    needsReply = future.filter { $0.response == .pending }
    upcoming = Array(future.filter { $0.response != .pending }.prefix(8))
    recaps = Array(
      meetings
        .filter { $0.lastSession?.hasSummary == true }
        .sorted { ($0.lastSession?.startedAt ?? 0) > ($1.lastSession?.startedAt ?? 0) }
        .prefix(5))
  }

  public var isEmpty: Bool {
    live.isEmpty && needsReply.isEmpty && upcoming.isEmpty && recaps.isEmpty
  }

  public func upcomingByDay(calendar: Calendar = .current) -> [Day] {
    var days: [Day] = []
    for meeting in upcoming {
      let start = calendar.startOfDay(for: meeting.start)
      if let last = days.last, last.start == start {
        days[days.count - 1] = Day(start: start, meetings: last.meetings + [meeting])
      } else {
        days.append(Day(start: start, meetings: [meeting]))
      }
    }
    return days
  }
}

public enum MeetingStatus: Equatable, Sendable {
  case ended
  case live
  case soon(String)

  public static func of(
    endedAt: Double?, live: Bool, start: Date?, end: Date?, now: Date
  ) -> MeetingStatus? {
    if endedAt != nil { return .ended }
    if live { return .live }
    guard let start, let end, end > now, Clock.startsSoon(start, now: now) else { return nil }
    return .soon(Clock.countdown(to: start, now: now))
  }
}

public enum Clock {
  public static let joinEarly: TimeInterval = 10 * 60

  public static func startsSoon(_ start: Date, now: Date) -> Bool {
    start.timeIntervalSince(now) <= joinEarly
  }

  public static func countdown(to start: Date, now: Date) -> String {
    let seconds = start.timeIntervalSince(now)
    return seconds <= 0 ? "Now" : "In \(Int((seconds / 60).rounded(.up))) min"
  }

  public static func greeting(now: Date, calendar: Calendar = .current) -> String {
    let hour = calendar.component(.hour, from: now)
    if hour < 12 { return "Good morning" }
    return hour < 18 ? "Good afternoon" : "Good evening"
  }

  public static func dayLabel(_ day: Date, now: Date, calendar: Calendar = .current) -> String {
    if calendar.isDate(day, inSameDayAs: now) { return "Today" }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
      calendar.isDate(day, inSameDayAs: tomorrow)
    {
      return "Tomorrow"
    }
    return dayHeading(day)
  }

  public static func dayHeading(_ day: Date) -> String {
    day.formatted(.dateTime.weekday(.wide).day().month(.wide))
  }

  public static func time(_ date: Date, in zone: TimeZone = .current) -> String {
    date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
  }

  public static func timeLine(
    start: Date, end: Date, timeZone: String, repeats: Bool, now: Date,
    calendar: Calendar = .current
  ) -> String {
    let here = calendar.timeZone
    let day =
      calendar.isDate(start, inSameDayAs: now)
      ? "Today"
      : start.formatted(
        Date.FormatStyle(timeZone: here).weekday(.abbreviated).day().month(.abbreviated))
    var parts = [day, "\(time(start, in: here))–\(time(end, in: here))"]
    if let zone = TimeZone(identifier: timeZone),
      zone.secondsFromGMT(for: start) != here.secondsFromGMT(for: start)
    {
      parts.append("\(time(start, in: zone)) in \(city(timeZone))")
    }
    if repeats { parts.append("repeats") }
    return parts.joined(separator: " · ")
  }

  public static func city(_ timeZone: String) -> String {
    (timeZone.split(separator: "/").last.map(String.init) ?? timeZone)
      .replacingOccurrences(of: "_", with: " ")
  }

  public static func span(_ start: Date, _ end: Date) -> String {
    "\(time(start))–\(time(end))"
  }

  public static func shortDate(_ date: Date) -> String {
    date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
  }

  public static func duration(_ seconds: TimeInterval) -> String {
    let total = Int((seconds / 60).rounded())
    let hours = total / 60
    let minutes = total % 60
    return [hours > 0 ? "\(hours) h" : nil, minutes > 0 ? "\(minutes) min" : nil]
      .compactMap { $0 }
      .joined(separator: " ")
  }

  public static func elapsed(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds))
    let clock = String(format: "%02d:%02d", (total / 60) % 60, total % 60)
    return total >= 3600 ? "\(total / 3600):\(clock)" : clock
  }

  public static func ago(_ date: Date, now: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.dateTimeStyle = .named
    return formatter.localizedString(for: date, relativeTo: now)
  }

  public static func sessionSummary(_ session: MeetingSession) -> String {
    var parts = ["\(shortDate(session.started)) · \(time(session.started))"]
    if let ended = session.ended {
      parts[0] += "–\(time(ended))"
      let length = duration(ended.timeIntervalSince(session.started))
      parts.append(length.isEmpty ? "under a minute" : length)
    }
    parts.append("\(Int(session.attendees)) joined")
    return parts.joined(separator: " · ")
  }
}

public enum MeetingCode {
  public static func parse(_ text: String) -> String? {
    let lowered = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard let range = lowered.range(of: "[a-z]{3}-[a-z]{4}-[a-z]{3}", options: .regularExpression)
    else { return nil }
    return String(lowered[range])
  }
}

public enum Names {
  public static func first(_ name: String) -> String {
    name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? name
  }

  public static func list(_ names: [String], shown: Int = 2) -> String {
    let firsts = names.prefix(shown).map(first)
    let others = names.count - firsts.count
    if others > 0 { return "\(firsts.joined(separator: ", ")) and \(others) \(others == 1 ? "other" : "others")" }
    if firsts.count < 2 { return firsts.joined() }
    return "\(firsts.dropLast().joined(separator: ", ")) and \(firsts.last!)"
  }
}
