import Foundation
import Testing

@testable import MeetingsCore

private func token(expiringAt date: Date) -> String {
  let header = Data(#"{"alg":"RS256"}"#.utf8).base64EncodedString()
  let payload = Data(#"{"sub":"user|session","exp":\#(Int(date.timeIntervalSince1970))}"#.utf8)
    .base64EncodedString()
    .replacingOccurrences(of: "+", with: "-")
    .replacingOccurrences(of: "/", with: "_")
    .replacingOccurrences(of: "=", with: "")
  return "\(header).\(payload).signature"
}

@Test func readsTheAccessTokenExpiry() {
  let expiry = Date(timeIntervalSince1970: 1_800_000_000)
  #expect(AccessToken.expiry(of: token(expiringAt: expiry)) == expiry)
  #expect(AccessToken.expiry(of: "not-a-jwt") == nil)
}

@Test func refreshesAMinuteBeforeExpiry() {
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let fresh = token(expiringAt: now.addingTimeInterval(3600))
  let stale = token(expiringAt: now.addingTimeInterval(30))
  #expect(AccessToken.refreshDelay(for: fresh, now: now) == 3540)
  #expect(AccessToken.refreshDelay(for: stale, now: now) == 5)
}

@Test func readsTheCodeFromTheLoopbackRequest() {
  let request = Data(
    "GET /auth?convexAuthCode=abc123 HTTP/1.1\r\nHost: 127.0.0.1:43117\r\n\r\n".utf8)
  #expect(LoopbackListener.query(fromRequest: request, path: "/auth") == ["convexAuthCode": "abc123"])
  let favicon = Data("GET /favicon.ico HTTP/1.1\r\n\r\n".utf8)
  #expect(LoopbackListener.query(fromRequest: favicon, path: "/auth") == nil)
  let post = Data("POST /auth?convexAuthCode=abc HTTP/1.1\r\n\r\n".utf8)
  #expect(LoopbackListener.query(fromRequest: post, path: "/auth") == nil)
}

@Suite(.serialized) struct LoopbackTests {
  @Test func loopbackListenerHandsBackTheCallback() async throws {
    let listener = LoopbackListener()
    let callback = Task { try await listener.waitForCallback() }
    try await Task.sleep(for: .milliseconds(200))
    var request = URLRequest(url: URL(string: "http://127.0.0.1:43117/auth?convexAuthCode=xyz")!)
    request.timeoutInterval = 5
    let (data, response) = try await URLSession.shared.data(for: request)
    #expect((response as? HTTPURLResponse)?.statusCode == 200)
    #expect(String(decoding: data, as: UTF8.self).contains("Go back to Meetings"))
    #expect(try await callback.value == ["convexAuthCode": "xyz"])
  }

  @Test func cancellingTheListenerEndsTheWait() async {
    let listener = LoopbackListener()
    let callback = Task { try await listener.waitForCallback() }
    try? await Task.sleep(for: .milliseconds(100))
    callback.cancel()
    await #expect(throws: LoopbackError.cancelled) { try await callback.value }
  }
}

@Test func callbackErrorsBecomeMessages() throws {
  #expect(throws: SessionError.refused("Sign-in was cancelled in the browser.")) {
    try SignInFlow.code(from: ["convexAuthError": "ACCESS_DENIED"])
  }
  #expect(throws: SessionError.refused("Sign-in didn't finish. Try again.")) {
    try SignInFlow.code(from: [:])
  }
  #expect(try SignInFlow.code(from: ["convexAuthCode": "c"]) == "c")
}

@Test func signInEnvelopesBecomeTokensOrErrors() throws {
  let complete = try JSONDecoder().decode(
    SignInEnvelope.self,
    from: Data(
      #"{"status":"complete","tokens":{"accessToken":"a","refreshToken":"r","refreshTokenExpiresAt":1,"userId":"u"}}"#
        .utf8))
  #expect(try SignInFlow.tokens(from: complete) == TokenBundle(accessToken: "a", refreshToken: "r", userId: "u"))
  let refused = try JSONDecoder().decode(
    SignInEnvelope.self,
    from: Data(#"{"status":"error","userError":{"error":"USER_NOT_FOUND"}}"#.utf8))
  #expect(throws: SessionError.refused("No account uses that email. Create one instead.")) {
    try SignInFlow.tokens(from: refused)
  }
}

@Test func configPrefersTheBundleThenTheEnvironment() {
  let fromInfo = AppConfig.resolve(
    info: ["ConvexURL": "https://a.convex.cloud", "SiteURL": "https://a.example"],
    environment: ["CONVEX_URL": "http://127.0.0.1:3210"])
  #expect(fromInfo == AppConfig(convexURL: "https://a.convex.cloud", siteURL: URL(string: "https://a.example")!))
  let fromEnvironment = AppConfig.resolve(
    info: ["ConvexURL": ""],
    environment: ["CONVEX_URL": "http://127.0.0.1:3210", "SITE_URL": "http://localhost:3000"])
  #expect(fromEnvironment.convexURL == "http://127.0.0.1:3210")
  #expect(fromEnvironment.siteURL == URL(string: "http://localhost:3000")!)
  #expect(AppConfig.resolve(info: [:], environment: [:]) == .production)
}

@Test func passkeyLinkKeepsTheTicketOutOfTheQuery() {
  let url = AppConfig.production.passkeyURL(ticket: "abc")
  #expect(url.absoluteString == "https://convex-meetings.stream/native/passkey#ticket=abc")
  #expect(AppConfig.production.meetingURL(code: "abc-defg-hij").absoluteString
    == "https://convex-meetings.stream/meetings/abc-defg-hij?call=true")
}
