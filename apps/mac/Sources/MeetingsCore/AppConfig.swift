import Foundation

public struct AppConfig: Sendable, Equatable {
  public let convexURL: String
  public let siteURL: URL

  public init(convexURL: String, siteURL: URL) {
    self.convexURL = convexURL
    self.siteURL = siteURL
  }

  public static let production = AppConfig(
    convexURL: "https://happy-otter-123.convex.cloud",
    siteURL: URL(string: "https://convex-meetings.stream")!
  )

  public static func resolve(
    info: [String: Any] = Bundle.main.infoDictionary ?? [:],
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> AppConfig {
    let convexURL =
      nonEmpty(info["ConvexURL"] as? String) ?? nonEmpty(environment["CONVEX_URL"])
      ?? production.convexURL
    let siteURL =
      (nonEmpty(info["SiteURL"] as? String) ?? nonEmpty(environment["SITE_URL"]))
      .flatMap(URL.init(string:)) ?? production.siteURL
    return AppConfig(convexURL: convexURL, siteURL: siteURL)
  }

  public func meetingURL(code: String) -> URL {
    var components = URLComponents(url: siteURL, resolvingAgainstBaseURL: false)!
    components.path = "/meetings/\(code)"
    components.queryItems = [URLQueryItem(name: "call", value: "true")]
    return components.url!
  }

  public func pageURL(code: String) -> URL {
    page("/meetings/\(code)")
  }

  public func shareLink(code: String) -> URL {
    page("/m/\(code)")
  }

  public func roomLink(code: String) -> URL {
    page("/rooms/\(code)")
  }

  public func recapURL(code: String, number: Int) -> URL {
    page("/meetings/\(code)/recaps/\(number)")
  }

  public func page(_ path: String) -> URL {
    var components = URLComponents(url: siteURL, resolvingAgainstBaseURL: false)!
    components.path = path
    return components.url!
  }

  public func passkeyURL(ticket: String) -> URL {
    var components = URLComponents(url: siteURL, resolvingAgainstBaseURL: false)!
    components.path = "/native/passkey"
    components.fragment = "ticket=\(ticket)"
    return components.url!
  }

  private static func nonEmpty(_ value: String?) -> String? {
    guard let value, !value.isEmpty else { return nil }
    return value
  }
}
