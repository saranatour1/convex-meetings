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
  ended: Bool = false,
  rrule: String? = nil
) -> String {
  let starts = nowMs + hours * hour
  let session = inCall.map { #"{"_id":"s","number":1,"startedAt":0,"hasSummary":false,"hasRecording":false,"inCall":\#($0)}"# } ?? "null"
  return """
    {"_id":"\(code)-id","code":"\(code)","link":"\(code)","title":"\(code)","description":null,"location":null,
    "kind":"video","startsAt":\(starts),"endsAt":\(starts + hour),"timeZone":"Europe/Berlin",
    "rrule":\(rrule.map { "\"\($0)\"" } ?? "null"),"endedAt":\(ended ? "1" : "null"),
    "response":"\(response)","role":"guest","lastSession":\(session)}
    """
}

private func page(_ items: [String]) throws -> Page<MyMeeting> {
  try JSONDecoder().decode(
    Page<MyMeeting>.self,
    from: Data(#"{"page":[\#(items.joined(separator: ","))],"isDone":true,"continueCursor":"x"}"#.utf8))
}

@Test func decodesMyMeetings() throws {
  let decoded = try page([meeting("abc", startsIn: 1, inCall: 2)])
  let first = try #require(decoded.page.first)
  #expect(first.code == "abc")
  #expect(first.isLive)
  #expect(first.lastSession?.inCall == 2)
  #expect(first.start == now.addingTimeInterval(3600))
}

@Test func agendaSortsMeetingsIntoGroups() throws {
  let decoded = try page([
    meeting("later", startsIn: 5),
    meeting("soon", startsIn: 1),
    meeting("live", startsIn: -0.5, inCall: 1),
    meeting("ask", startsIn: 2, response: "pending"),
    meeting("declined", startsIn: 3, response: "declined"),
    meeting("over", startsIn: -3),
    meeting("ended", startsIn: 4, ended: true),
    meeting("weekly", startsIn: -200, rrule: "FREQ=WEEKLY"),
  ])
  let agenda = Agenda(decoded.page, now: now)
  #expect(agenda.live.map(\.code) == ["live"])
  #expect(agenda.needsReply.map(\.code) == ["ask"])
  #expect(agenda.comingUp.map(\.code) == ["weekly", "soon", "later"])
}

@Test func decodesAMeetingWithPeople() throws {
  let json = """
    {"_id":"m1","code":"abc-defg-hij","link":"abc-defg-hij","orgId":"o","title":"Standup",
    "description":null,"location":null,"kind":"video","recap":true,"endedAt":null,
    "time":{"_id":"t","startsAt":1,"endsAt":2,"timeZone":"UTC","date":1,"start":"09:00","end":"09:30"},
    "me":{"_id":"mm","role":"guest","response":"pending","removed":false,"devicesInCall":0,"isGuest":false,"agent":null,"canControl":false,"canInvite":false},
    "people":[{"_id":"p1","name":"Ada","email":"ada@example.com","imageUrl":null,"role":"host","response":"accepted","removed":false,"isGuest":false,"agent":null,"inCall":true}],
    "sessions":[]}
    """
  let detail = try JSONDecoder().decode(MeetingDetail.self, from: Data(json.utf8))
  #expect(detail.me.response == .pending)
  #expect(detail.people.first?.inCall == true)
  #expect(detail.time?.rrule == nil)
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

@Test func readsCallPageMessages() {
  #expect(CallPage.event(from: ["type": "joined", "peerId": "p"]) == .joined(peerId: "p"))
  #expect(CallPage.event(from: ["type": "left", "peerId": "p"]) == .left(peerId: "p"))
  #expect(CallPage.event(from: ["type": "error", "message": "no"]) == .failed(message: "no"))
  #expect(CallPage.event(from: ["type": "left"]) == nil)
  #expect(CallPage.event(from: "nonsense") == nil)
}

@Test func tokenScriptEscapesTheToken() {
  let script = CallPage.tokenScript(token: #"a"b</script>"#)
  #expect(script.hasPrefix("window.meetingsCall = {"))
  #expect(!script.contains(#"a"b"#))
}
