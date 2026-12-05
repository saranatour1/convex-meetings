import Foundation
import Testing

@testable import MeetingsCore

private let day = 86_400.0

private func at(_ text: String, _ zone: String = "UTC") -> Date {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = TimeZone(identifier: zone)
  formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
  return formatter.date(from: text)!
}

private func local(_ date: Date, _ zone: String = "UTC") -> String {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = TimeZone(identifier: zone)
  formatter.dateFormat = "yyyy-MM-dd HH:mm"
  return formatter.string(from: date)
}

private func first(_ text: String, _ zone: String = "UTC", minutes: Double = 30) -> Recurrence.First {
  let start = at(text, zone)
  return Recurrence.First(
    start: start, end: start.addingTimeInterval(minutes * 60), timeZone: TimeZone(identifier: zone)!)
}

private func starts(_ rule: String?, _ first: Recurrence.First, to: Date, zone: String = "UTC") -> [String] {
  Recurrence.occurrences(rule, first: first, from: first.start, to: to).map { local($0.start, zone) }
}

private var calendar: Calendar {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(identifier: "UTC")!
  calendar.locale = Locale(identifier: "en_US")
  calendar.firstWeekday = 2
  return calendar
}

private func meeting(
  _ id: String, at start: Date, minutes: Double = 60, rrule: String? = nil,
  response: String = "accepted", role: String = "host", ended: Bool = false
) throws -> MyMeeting {
  let starts = start.timeIntervalSince1970 * 1000
  let json = """
    {"_id":"\(id)","code":"\(id)","link":"\(id)","title":"\(id)","kind":"groupCall",
    "startsAt":\(starts),"endsAt":\(starts + minutes * 60_000),"timeZone":"UTC",
    "rrule":\(rrule.map { "\"\($0)\"" } ?? "null"),"endedAt":\(ended ? "1" : "null"),
    "response":"\(response)","role":"\(role)","lastSession":null}
    """
  return try JSONDecoder().decode(MyMeeting.self, from: Data(json.utf8))
}

@Test func weeklyKeepsTheLocalTimeAcrossTheEndOfSummerTime() {
  let berlin = first("2026-10-20T09:00", "Europe/Berlin")
  let found = Recurrence.occurrences(
    "FREQ=WEEKLY;BYDAY=TU", first: berlin, from: berlin.start, to: berlin.start.addingTimeInterval(15 * day))
  #expect(found.map { local($0.start, "Europe/Berlin") } == ["2026-10-20 09:00", "2026-10-27 09:00", "2026-11-03 09:00"])
  #expect(found.map { local($0.start) } == ["2026-10-20 07:00", "2026-10-27 08:00", "2026-11-03 08:00"])
  #expect(found.allSatisfy { $0.end.timeIntervalSince($0.start) == 30 * 60 })
}

@Test func repeatRulesMatchTheBackend() {
  let monday = first("2026-11-16T09:00")
  #expect(
    starts("FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", monday, to: monday.start.addingTimeInterval(7 * day)) == [
      "2026-11-16 09:00", "2026-11-17 09:00", "2026-11-18 09:00", "2026-11-19 09:00", "2026-11-20 09:00",
    ])
  let friday = first("2026-11-27T15:00")
  #expect(
    starts("FREQ=MONTHLY;BYDAY=-1FR", friday, to: at("2027-03-01T00:00")) == [
      "2026-11-27 15:00", "2026-12-25 15:00", "2027-01-29 15:00", "2027-02-26 15:00",
    ])
  let wednesday = first("2026-11-18T09:00")
  #expect(
    starts("FREQ=WEEKLY;INTERVAL=2;BYDAY=WE", wednesday, to: wednesday.start.addingTimeInterval(35 * day)) == [
      "2026-11-18 09:00", "2026-12-02 09:00", "2026-12-16 09:00",
    ])
  let november = { (year: Int) in
    Recurrence.occurrences(
      "FREQ=YEARLY;BYMONTH=11;BYDAY=3WE", first: wednesday, from: at("\(year)-11-01T00:00"),
      to: at("\(year)-12-01T00:00")
    ).map { local($0.start) }
  }
  #expect(november(2027) == ["2027-11-17 09:00"])
  #expect(november(2028) == ["2028-11-15 09:00"])
}

@Test func repeatsStopAtCountOrUntil() {
  let monday = first("2026-11-16T09:00")
  let to = monday.start.addingTimeInterval(10 * day)
  #expect(starts("FREQ=DAILY;COUNT=3", monday, to: to) == ["2026-11-16 09:00", "2026-11-17 09:00", "2026-11-18 09:00"])
  #expect(Recurrence.lastEnd("FREQ=DAILY;COUNT=3", first: monday) == monday.end.addingTimeInterval(2 * day))
  #expect(starts("FREQ=DAILY;UNTIL=20261118", monday, to: to).count == 3)
  #expect(Recurrence.lastEnd("FREQ=DAILY;UNTIL=20261118T000000Z", first: monday) == monday.end.addingTimeInterval(day))
  #expect(Recurrence.lastEnd("FREQ=WEEKLY;BYDAY=WE", first: monday) == Recurrence.forever)
}

@Test func withoutAKnownRuleOnlyTheFirstMeetingCounts() {
  let monday = first("2026-11-16T09:00")
  #expect(Recurrence.lastEnd(nil, first: monday) == monday.end)
  #expect(starts("FREQ=HOURLY", monday, to: monday.start.addingTimeInterval(3 * day)) == ["2026-11-16 09:00"])
  #expect(Recurrence.occurrences(nil, first: monday, from: monday.end, to: monday.end.addingTimeInterval(day)).isEmpty)
}

@Test func weeksAndMonthsStartOnTheCalendarsFirstWeekday() {
  let week = CalendarGrid.week(containing: at("2026-12-09T15:00"), calendar: calendar)
  #expect(week.map { local($0) }.first == "2026-12-07 00:00")
  #expect(week.map { local($0) }.last == "2026-12-13 00:00")
  let month = CalendarGrid.month(containing: at("2026-12-09T15:00"), calendar: calendar)
  #expect(month.count == 5)
  #expect(local(month[0][0]) == "2026-11-30 00:00")
  #expect(local(month[4][6]) == "2027-01-03 00:00")
  #expect(CalendarGrid.range(.week, date: at("2026-12-09T15:00"), calendar: calendar).end == at("2026-12-14T00:00"))
}

@Test func titlesNameTheVisibleMonths() {
  #expect(CalendarGrid.title(.month, date: at("2026-12-09T15:00"), calendar: calendar) == "December 2026")
  #expect(CalendarGrid.title(.week, date: at("2026-12-09T15:00"), calendar: calendar) == "December 2026")
  #expect(CalendarGrid.title(.week, date: at("2026-12-01T15:00"), calendar: calendar) == "Nov – Dec 2026")
  #expect(CalendarGrid.title(.week, date: at("2026-12-30T15:00"), calendar: calendar) == "Dec 2026 – Jan 2027")
  #expect(local(CalendarGrid.step(.month, from: at("2026-12-09T15:00"), by: -1, calendar: calendar)) == "2026-11-09 15:00")
}

@Test func eventsExpandRepeatsHideDeclinedAndFollowMoves() throws {
  let meetings = [
    try meeting("daily", at: at("2026-12-07T09:00"), rrule: "FREQ=DAILY"),
    try meeting("no", at: at("2026-12-08T11:00"), response: "declined"),
    try meeting("moved", at: at("2026-12-08T13:00")),
  ]
  let week = CalendarGrid.range(.week, date: at("2026-12-09T15:00"), calendar: calendar)
  let moves = ["moved": Move(start: at("2026-12-10T16:00"), minutes: 45)]
  let shown = CalendarGrid.events(meetings, from: week.start, to: week.end, showDeclined: false, moves: moves)
  #expect(shown.filter { $0.meeting.code == "daily" }.count == 7)
  #expect(!shown.contains { $0.declined })
  let moved = try #require(shown.first { $0.meeting.code == "moved" })
  #expect(moved.start == at("2026-12-10T16:00"))
  #expect(moved.minutes == 45)
  #expect(CalendarGrid.events(meetings, from: week.start, to: week.end, showDeclined: true).contains { $0.declined })
}

@Test func overlappingMeetingsShareTheDayInColumns() throws {
  let events = try [
    ("a", "2026-12-07T09:00", 60.0), ("b", "2026-12-07T09:30", 60.0), ("c", "2026-12-07T10:30", 30.0),
    ("late", "2026-12-07T23:00", 120.0),
  ].map { id, start, minutes in
    let meeting = try meeting(id, at: at(start), minutes: minutes)
    return CalendarEvent(meeting: meeting, start: meeting.start, end: meeting.end)
  }
  let days = CalendarGrid.week(containing: at("2026-12-07T12:00"), calendar: calendar)
  let segments = CalendarGrid.segments(events, days: days, calendar: calendar)
  let byId = Dictionary(grouping: segments, by: { $0.event.meeting.code })
  #expect(byId["a"]?.first.map { [$0.column, $0.columns] } == [0, 2])
  #expect(byId["b"]?.first.map { [$0.column, $0.columns] } == [1, 2])
  #expect(byId["c"]?.first.map { [$0.column, $0.columns] } == [0, 1])
  #expect(byId["b"]?.first?.startMinute == 570)
  #expect(byId["late"]?.map { [$0.day, Int($0.startMinute), Int($0.endMinute)] } == [[0, 1380, 1440], [1, 0, 60]])
}

@Test func dragsSnapToAQuarterHour() throws {
  let standup = try meeting("standup", at: at("2026-12-07T09:00"), minutes: 30)
  let event = CalendarEvent(meeting: standup, start: standup.start, end: standup.end)
  #expect(event.canMove)
  #expect(CalendarGrid.moved(event, minutes: 50, days: 1, calendar: calendar) == Move(start: at("2026-12-08T09:45"), minutes: 30))
  #expect(CalendarGrid.resized(event, minutes: 20, calendar: calendar) == Move(start: event.start, minutes: 45))
  #expect(CalendarGrid.resized(event, minutes: -40, calendar: calendar).minutes == 15)
  #expect(CalendarGrid.slot(on: at("2026-12-07T00:00"), minute: 615, calendar: calendar) == at("2026-12-07T10:00"))
  let weekly = try meeting("weekly", at: at("2026-12-07T09:00"), rrule: "FREQ=WEEKLY")
  #expect(!CalendarEvent(meeting: weekly, start: weekly.start, end: weekly.end).canMove)
  let guest = try meeting("guest", at: at("2026-12-07T09:00"), role: "participant")
  #expect(!CalendarEvent(meeting: guest, start: guest.start, end: guest.end).canMove)
}
