import Foundation

public struct Occurrence: Equatable, Sendable {
  public let start: Date
  public let end: Date

  public init(start: Date, end: Date) {
    self.start = start
    self.end = end
  }
}

public enum Recurrence {
  public static let forever = Date.distantFuture

  private static let countWalkDays = 3660
  private static let windowWalkDays = 400
  private static let weekdays = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
  private static let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
  }()

  public struct First: Sendable {
    public let start: Date
    public let end: Date
    public let timeZone: TimeZone

    public init(start: Date, end: Date, timeZone: TimeZone) {
      self.start = start
      self.end = end
      self.timeZone = timeZone
    }
  }

  enum Frequency: String {
    case daily = "DAILY"
    case weekly = "WEEKLY"
    case monthly = "MONTHLY"
    case yearly = "YEARLY"
  }

  struct WeekdayRule {
    let weekday: Int
    let ordinal: Int?
  }

  struct Rule {
    let frequency: Frequency
    let interval: Int
    let byDay: [WeekdayRule]
    let byMonthDay: [Int]
    let byMonth: [Int]
    let count: Int?
    let until: Date?
  }

  struct Day: Comparable {
    let date: Date

    init(_ date: Date) {
      self.date = date
    }

    init(_ instant: Date, in zone: TimeZone) {
      var local = Calendar(identifier: .gregorian)
      local.timeZone = zone
      let parts = local.dateComponents([.year, .month, .day], from: instant)
      date = Recurrence.utc.date(from: parts)!
    }

    var parts: DateComponents { Recurrence.utc.dateComponents([.year, .month, .day, .weekday], from: date) }
    var year: Int { parts.year! }
    var month: Int { parts.month! }
    var day: Int { parts.day! }
    var weekday: Int { (parts.weekday! + 5) % 7 + 1 }
    var index: Int { Int((date.timeIntervalSince1970 / 86_400).rounded()) }
    var week: Int { Int((Double(index + 3) / 7).rounded(.down)) }
    var monthIndex: Int { year * 12 + month }
    var daysInMonth: Int { Recurrence.utc.range(of: .day, in: .month, for: date)?.count ?? 31 }

    func adding(_ days: Int) -> Day {
      Day(Recurrence.utc.date(byAdding: .day, value: days, to: date)!)
    }

    static func < (lhs: Day, rhs: Day) -> Bool { lhs.date < rhs.date }
  }

  public static func occurrences(
    _ rule: String?, first: First, from: Date, to: Date, until: Date? = nil
  ) -> [Occurrence] {
    guard let parsed = parse(rule, timeZone: first.timeZone) else {
      return first.start < to && first.end > from ? [Occurrence(start: first.start, end: first.end)] : []
    }
    let limit = until ?? end(of: parsed, first: first)
    let firstDay = Day(first.start, in: first.timeZone)
    let windowDay = Day(from.addingTimeInterval(-first.end.timeIntervalSince(first.start)), in: first.timeZone)
    let startDay = max(windowDay, firstDay)
    let lastDay = Day(to, in: first.timeZone)
    var found: [Occurrence] = []
    for step in 0..<windowWalkDays {
      let day = startDay.adding(step)
      if day > lastDay { break }
      guard matches(parsed, day: day, first: firstDay) else { continue }
      let occurrence = occurrence(on: day, first: first)
      if occurrence.end > limit { break }
      if occurrence.start < to && occurrence.end > from { found.append(occurrence) }
    }
    return found
  }

  public static func lastEnd(_ rule: String?, first: First) -> Date {
    end(of: parse(rule, timeZone: first.timeZone), first: first)
  }

  static func parse(_ raw: String?, timeZone: TimeZone) -> Rule? {
    guard let raw, !raw.isEmpty else { return nil }
    var pairs: [String: String] = [:]
    for pair in raw.split(separator: ";") {
      let parts = pair.split(separator: "=", maxSplits: 1).map {
        $0.trimmingCharacters(in: .whitespaces).uppercased()
      }
      pairs[parts.first ?? ""] = parts.count > 1 ? parts[1] : ""
    }
    guard let frequency = pairs["FREQ"].flatMap(Frequency.init(rawValue:)) else { return nil }
    let interval = Int(pairs["INTERVAL"] ?? "1") ?? 1
    let count = pairs["COUNT"].flatMap { Int($0) }
    return Rule(
      frequency: frequency,
      interval: interval > 0 ? interval : 1,
      byDay: (pairs["BYDAY"] ?? "").split(separator: ",").compactMap { weekdayRule(String($0)) },
      byMonthDay: numbers(pairs["BYMONTHDAY"] ?? ""),
      byMonth: numbers(pairs["BYMONTH"] ?? ""),
      count: count.flatMap { $0 > 0 ? $0 : nil },
      until: pairs["UNTIL"].flatMap { parseUntil($0, timeZone: timeZone) })
  }

  private static func weekdayRule(_ token: String) -> WeekdayRule? {
    guard let match = token.wholeMatch(of: #/([+-]?\d{1,2})?(MO|TU|WE|TH|FR|SA|SU)/#),
      let index = weekdays.firstIndex(of: String(match.output.2))
    else { return nil }
    return WeekdayRule(weekday: index + 1, ordinal: match.output.1.flatMap { Int($0) })
  }

  private static func numbers(_ raw: String) -> [Int] {
    raw.split(separator: ",").compactMap { Int($0) }.filter { $0 != 0 }
  }

  private static func parseUntil(_ raw: String, timeZone: TimeZone) -> Date? {
    guard
      let match = raw.wholeMatch(of: #/(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?/#),
      let year = Int(match.output.1), let month = Int(match.output.2), let day = Int(match.output.3)
    else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = match.output.7 == nil ? timeZone : TimeZone(identifier: "UTC")!
    var parts = DateComponents(year: year, month: month, day: day)
    guard let hour = match.output.4.flatMap({ Int($0) }) else {
      let start = calendar.date(from: parts)!
      return calendar.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(-0.001)
    }
    parts.hour = hour
    parts.minute = match.output.5.flatMap { Int($0) }
    parts.second = match.output.6.flatMap { Int($0) }
    return calendar.date(from: parts)
  }

  private static func matchesMonthDay(_ rule: Rule, day: Day, first: Day) -> Bool {
    let length = day.daysInMonth
    if !rule.byMonthDay.isEmpty {
      return rule.byMonthDay.contains { ($0 > 0 ? $0 : length + 1 + $0) == day.day }
    }
    if !rule.byDay.isEmpty {
      return rule.byDay.contains { entry in
        guard entry.weekday == day.weekday else { return false }
        guard let ordinal = entry.ordinal else { return true }
        return ordinal > 0
          ? (day.day + 6) / 7 == ordinal
          : (length - day.day) / 7 + 1 == -ordinal
      }
    }
    return day.day == first.day
  }

  static func matches(_ rule: Rule, day: Day, first: Day) -> Bool {
    if day < first { return false }
    if day.index == first.index { return true }
    switch rule.frequency {
    case .daily:
      return (day.index - first.index) % rule.interval == 0
    case .weekly:
      let days = rule.byDay.isEmpty ? [first.weekday] : rule.byDay.map(\.weekday)
      return (day.week - first.week) % rule.interval == 0 && days.contains(day.weekday)
    case .monthly:
      return (day.monthIndex - first.monthIndex) % rule.interval == 0
        && matchesMonthDay(rule, day: day, first: first)
    case .yearly:
      let months = rule.byMonth.isEmpty ? [first.month] : rule.byMonth
      return (day.year - first.year) % rule.interval == 0 && months.contains(day.month)
        && matchesMonthDay(rule, day: day, first: first)
    }
  }

  private static func occurrence(on day: Day, first: First) -> Occurrence {
    var local = Calendar(identifier: .gregorian)
    local.timeZone = first.timeZone
    let time = local.dateComponents([.hour, .minute], from: first.start)
    let start = local.date(
      from: DateComponents(
        year: day.year, month: day.month, day: day.day, hour: time.hour, minute: time.minute))!
    return Occurrence(start: start, end: start.addingTimeInterval(first.end.timeIntervalSince(first.start)))
  }

  private static func lastBefore(_ until: Date, rule: Rule, first: First) -> Date {
    if until < first.start { return first.end }
    let firstDay = Day(first.start, in: first.timeZone)
    let untilDay = Day(until, in: first.timeZone)
    for back in 0..<countWalkDays {
      let day = untilDay.adding(-back)
      if day < firstDay { break }
      guard matches(rule, day: day, first: firstDay) else { continue }
      let occurrence = occurrence(on: day, first: first)
      if occurrence.start <= until { return occurrence.end }
    }
    return first.end
  }

  private static func end(after count: Int, rule: Rule, first: First) -> Date {
    let firstDay = Day(first.start, in: first.timeZone)
    var seen = 0
    var last = first.end
    for step in 0..<countWalkDays {
      if seen >= count { break }
      let day = firstDay.adding(step)
      guard matches(rule, day: day, first: firstDay) else { continue }
      seen += 1
      last = occurrence(on: day, first: first).end
    }
    return last
  }

  private static func end(of rule: Rule?, first: First) -> Date {
    guard let rule else { return first.end }
    if rule.until == nil && rule.count == nil { return forever }
    return min(
      rule.until.map { lastBefore($0, rule: rule, first: first) } ?? forever,
      rule.count.map { end(after: $0, rule: rule, first: first) } ?? forever)
  }
}
