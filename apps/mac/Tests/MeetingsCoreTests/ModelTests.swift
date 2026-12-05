import Foundation
import Testing

@testable import MeetingsCore

private let hour = 3_600_000.0
private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let nowMs = now.timeIntervalSince1970 * 1000

private func meeting(
  _ code: String,
  startsIn hours: Double,
  response: String = "accepted",
  inCall: Int? = nil,
  summaryHoursAgo: Double? = nil,
  ended: Bool = false
) -> String {
  let starts = nowMs + hours * hour
  let session: String
  if let inCall {
    session = #"{"_id":"s","number":1,"startedAt":\#(starts),"hasSummary":false,"hasRecording":false,"inCall":\#(inCall)}"#
  } else if let summaryHoursAgo {
    session = #"{"_id":"s","number":2,"startedAt":\#(nowMs - summaryHoursAgo * hour),"hasSummary":true,"hasRecording":true,"inCall":0}"#
  } else {
    session = "null"
  }
  return """
    {"_id":"\(code)-id","code":"\(code)","link":"\(code)","title":"\(code)","description":null,"location":null,
    "kind":"groupCall","startsAt":\(starts),"endsAt":\(starts + hour),"timeZone":"Europe/Berlin",
    "rrule":null,"endedAt":\(ended ? "1" : "null"),
    "response":"\(response)","role":"guest","lastSession":\(session)}
    """
}

private func page(_ items: [String]) throws -> Page<MyMeeting> {
  try JSONDecoder().decode(
    Page<MyMeeting>.self,
    from: Data(#"{"page":[\#(items.joined(separator: ","))],"isDone":true,"continueCursor":"x"}"#.utf8))
}

private var utc: Calendar {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(identifier: "UTC")!
  return calendar
}

@Test func decodesMyMeetings() throws {
  let decoded = try page([meeting("abc", startsIn: 1, inCall: 2)])
  let first = try #require(decoded.page.first)
  #expect(first.code == "abc")
  #expect(first.kind == .groupCall)
  #expect(first.isLive)
  #expect(first.peopleInCall == 2)
  #expect(first.start == now.addingTimeInterval(3600))
}

@Test func agendaSortsMeetingsLikeTheWebsite() throws {
  let decoded = try page([
    meeting("later", startsIn: 5),
    meeting("soon", startsIn: 1),
    meeting("live", startsIn: -0.5, inCall: 1),
    meeting("ask", startsIn: 2, response: "pending"),
    meeting("declined", startsIn: 3, response: "declined"),
    meeting("over", startsIn: -3),
    meeting("ended", startsIn: 4, ended: true),
    meeting("old-recap", startsIn: -50, summaryHoursAgo: 48),
    meeting("new-recap", startsIn: -5, summaryHoursAgo: 4),
  ])
  let agenda = Agenda(decoded.page, now: now)
  #expect(agenda.live.map(\.code) == ["live"])
  #expect(agenda.needsReply.map(\.code) == ["ask"])
  #expect(agenda.upcoming.map(\.code) == ["soon", "later"])
  #expect(agenda.recaps.map(\.code) == ["new-recap", "old-recap"])
  #expect(!agenda.isEmpty)
}

@Test func declinedLiveMeetingsStayOutOfLiveNow() throws {
  let decoded = try page([meeting("live", startsIn: 0, response: "declined", inCall: 3)])
  #expect(Agenda(decoded.page, now: now).live.isEmpty)
}

@Test func upcomingIsGroupedByDay() throws {
  let decoded = try page([
    meeting("a", startsIn: 1),
    meeting("b", startsIn: 2),
    meeting("c", startsIn: 30),
  ])
  let days = Agenda(decoded.page, now: now).upcomingByDay(calendar: utc)
  #expect(days.map { $0.meetings.map(\.code) } == [["a", "b"], ["c"]])
}

@Test func statusFollowsTheMeetingPage() {
  let start = now.addingTimeInterval(5 * 60)
  let end = start.addingTimeInterval(1800)
  #expect(MeetingStatus.of(endedAt: 1, live: true, start: start, end: end, now: now) == .ended)
  #expect(MeetingStatus.of(endedAt: nil, live: true, start: start, end: end, now: now) == .live)
  #expect(MeetingStatus.of(endedAt: nil, live: false, start: start, end: end, now: now) == .soon("In 5 min"))
  #expect(
    MeetingStatus.of(
      endedAt: nil, live: false, start: now.addingTimeInterval(3600), end: end, now: now) == nil)
  #expect(
    MeetingStatus.of(
      endedAt: nil, live: false, start: now.addingTimeInterval(-60), end: now.addingTimeInterval(60),
      now: now) == .soon("Now"))
}

@Test func clockFormatsMatchTheWebsite() {
  #expect(Clock.elapsed(65) == "01:05")
  #expect(Clock.elapsed(3_725) == "1:02:05")
  #expect(Clock.duration(90 * 60) == "1 h 30 min")
  #expect(Clock.duration(20) == "")
  #expect(Clock.greeting(now: utc.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 9))!, calendar: utc) == "Good morning")
  #expect(Clock.greeting(now: utc.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 15))!, calendar: utc) == "Good afternoon")
  #expect(Clock.greeting(now: utc.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 20))!, calendar: utc) == "Good evening")
}

@Test func parsesCodesAndLinks() {
  #expect(MeetingCode.parse(" ABC-defg-hij ") == "abc-defg-hij")
  #expect(MeetingCode.parse("https://convex-meetings.stream/m/xyz-abcd-efg") == "xyz-abcd-efg")
  #expect(MeetingCode.parse("not a code") == nil)
}

@Test func listsNamesLikeTheWebsite() {
  #expect(Names.list([]) == "")
  #expect(Names.list(["Ada Lovelace"]) == "Ada")
  #expect(Names.list(["Ada Lovelace", "Alan Turing"]) == "Ada and Alan")
  #expect(Names.list(["Ada", "Alan", "Grace"]) == "Ada, Alan and 1 other")
  #expect(Names.list(["Ada", "Alan", "Grace", "Linus"]) == "Ada, Alan and 2 others")
}

@Test func decodesAMeetingWithPeopleAndSessions() throws {
  let json = """
    {"_id":"m1","code":"abc-defg-hij","link":"abc-defg-hij","orgId":"o","title":"Standup",
    "description":null,"location":null,"kind":"webinar","recap":true,"liveText":true,"protected":false,
    "access":"invited","inviters":"hosts","slowModeSeconds":0,"waitingRoom":false,"endedAt":null,
    "time":{"_id":"t","startsAt":1,"endsAt":2,"timeZone":"UTC","date":1,"start":"09:00","end":"09:30"},
    "me":{"_id":"mm","role":"guest","response":"pending","removed":false,"devicesInCall":0,"isGuest":false,"agent":null,"canControl":false,"canInvite":false},
    "people":[{"_id":"p1","name":"Ada","email":"ada@example.com","imageUrl":null,"role":"host","response":"accepted","removed":false,"isGuest":false,"agent":null,"inCall":true}],
    "sessions":[{"_id":"s2","number":2,"startedAt":5000,"endedAt":null,"attendees":1,"summary":null,"hasTranscript":false,"hasRecording":false},
    {"_id":"s1","number":1,"startedAt":1000,"endedAt":4000,"attendees":3,"summary":"We met.","hasTranscript":true,"hasRecording":false}]}
    """
  let detail = try JSONDecoder().decode(MeetingDetail.self, from: Data(json.utf8))
  #expect(detail.kind == .webinar)
  #expect(detail.me.response == .pending)
  #expect(detail.isLive)
  #expect(detail.lastCall?.number == 1)
  #expect(detail.people.first?.standing == "Host")
  #expect(detail.othersInCall(excluding: "mm").map(\.name) == ["Ada"])
}

@Test func picksTheActiveOrg() throws {
  let orgs = [Org(id: "a", name: "A"), Org(id: "b", name: "B")]
  let settings = try JSONDecoder().decode(
    UserSettings.self,
    from: Data(
      #"{"theme":"system","joinMuted":false,"joinCameraOff":true,"defaultKind":"groupCall","defaultMinutes":30,"defaultRecap":true,"autoRecord":false,"invitesFrom":"everyone","activeOrgId":"b"}"#
        .utf8))
  #expect(Org.active(orgs, settings: settings)?.id == "b")
  #expect(Org.active(orgs, settings: nil)?.id == "a")
  #expect(Org.active([], settings: settings) == nil)
}

@Test func decodesChatMessages() throws {
  let json = #"""
    {"page":[{"reactions":[],"_id":"msg","_creationTime":1800000000000.5,"body":"hi","pending":false,
    "authorId":"a","authorName":"Ada","authorImageUrl":null,"mine":true}],"isDone":false,"continueCursor":"c"}
    """#
  let decoded = try JSONDecoder().decode(Page<ChatMessage>.self, from: Data(json.utf8))
  #expect(decoded.page.first?.mine == true)
  #expect(decoded.page.first?.sentAt == Date(timeIntervalSince1970: 1_800_000_000.0005))
}

private let snapshotBody: [String: Any] = [
  "type": "state", "peerId": "peer", "name": "Ada", "roomState": "joined",
  "audioOn": true, "videoOn": false, "sharing": false,
  "audioPermission": "CAN_REQUEST", "videoPermission": "ALLOWED", "sharePermission": "ALLOWED",
  "canRecord": true, "recording": "RECORDING", "stage": "OFF_STAGE", "people": 3,
  "startedAt": 1_800_000_000_000.0, "displayCapture": false,
  "devices": [
    "audio": [["id": "mic", "label": "Built-in"]], "video": [], "speaker": [],
  ],
  "current": ["audio": "mic", "video": NSNull(), "speaker": NSNull()],
  "audioAccess": "ACCEPTED", "videoAccess": "COULD_NOT_START",
]

@Test func readsCallPageMessages() throws {
  let message = try #require(CallPage.message(from: snapshotBody))
  guard case .state(let snapshot) = message else {
    Issue.record("Expected a state message")
    return
  }
  #expect(snapshot.joined)
  #expect(snapshot.needsStage)
  #expect(!snapshot.canAudio)
  #expect(snapshot.canVideo)
  #expect(!snapshot.canShare)
  #expect(snapshot.isRecording)
  #expect(snapshot.devices.audio.first?.label == "Built-in")
  #expect(snapshot.current.video == nil)
  #expect(snapshot.started == now)
  #expect(snapshot.pageAccess(.camera) == "COULD_NOT_START")
  #expect(snapshot.isOn(.microphone))
  #expect(snapshot.can(.camera))
  #expect(CallPage.message(from: ["type": "transcript", "text": "hi"]) == .transcript("hi"))
  #expect(CallPage.message(from: ["type": "left", "peerId": "p", "state": "kicked"]) == .left(peerId: "p", state: "kicked"))
  #expect(CallPage.message(from: ["type": "error", "message": "no"]) == .failed("no"))
  #expect(CallPage.message(from: ["type": "left"]) == nil)
  #expect(CallPage.message(from: "nonsense") == nil)
}

@Test func stageButtonFollowsTheStatus() {
  #expect(StageAction.next(for: "OFF_STAGE")?.action == .requestAccess)
  #expect(StageAction.next(for: "ACCEPTED_TO_JOIN_STAGE")?.label == "Join the stage")
  #expect(StageAction.next(for: "nonsense") == nil)
}

@Test func commandsAreEncodedAsJSON() {
  #expect(CallCommand.audio(false).script == #"window.meetingsCall.run({"name":"audio","value":"off"});"#)
  #expect(CallCommand.device(kind: "video", id: #"a"b"#).script.contains(#""value":"a\"b""#))
}

@Test func setupScriptEscapesTheToken() {
  let script = CallPage.setupScript(CallSetup(token: #"a"b</script>"#, kind: .audioRoom))
  #expect(script.hasPrefix("window.meetingsCall = {"))
  #expect(!script.contains(#"a"b"#))
  #expect(script.contains(#""kind":"audioRoom""#))
}

@Test func explainsWhyACameraOrMicIsUnavailable() {
  #expect(MediaProblem(system: .blocked, page: "ACCEPTED") == .blocked)
  #expect(MediaProblem(system: .notAsked, page: "SYSTEM_DENIED") == .blocked)
  #expect(MediaProblem(system: .allowed, page: "DENIED") == nil)
  #expect(MediaProblem(system: .allowed, page: "COULD_NOT_START") == .inUse)
  #expect(MediaProblem(system: .allowed, page: "NO_DEVICES_AVAILABLE") == .missing)
  #expect(MediaProblem(system: .allowed, page: nil) == nil)
  #expect(MediaProblem.blocked.message(for: .camera).hasSuffix("Privacy & Security → Camera."))
  #expect(MediaDevice.microphone.settingsURL.absoluteString.hasSuffix("Privacy_Microphone"))
  #expect(CallCommand.turn(.camera, on: true) == .video(true))
}

@Test func explainsWhyTheCallEnded() {
  #expect(CallPage.ending("ended").title == "The call ended")
  #expect(CallPage.ending("kicked").description.contains("another device"))
  #expect(CallPage.ending("anything").title == "You left the call")
}

@Test func timeLineShowsTheMeetingsOwnZone() {
  let start = utc.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 14))!
  let end = start.addingTimeInterval(1800)
  let same = Clock.timeLine(
    start: start, end: end, timeZone: "UTC", repeats: true, now: start, calendar: utc)
  #expect(same.hasPrefix("Today · "))
  #expect(same.hasSuffix(" · repeats"))
  #expect(!same.contains(" in "))
  let elsewhere = Clock.timeLine(
    start: start, end: end, timeZone: "America/New_York", repeats: false,
    now: start.addingTimeInterval(-3 * 86_400), calendar: utc)
  #expect(!elsewhere.hasPrefix("Today"))
  #expect(elsewhere.hasSuffix(" in New York"))
}
