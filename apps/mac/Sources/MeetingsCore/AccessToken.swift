import Foundation

public enum AccessToken {
  private struct Claims: Decodable {
    let exp: Double
  }

  public static func expiry(of token: String) -> Date? {
    let parts = token.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3 else { return nil }
    var payload = parts[1]
      .replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    while payload.count % 4 != 0 { payload += "=" }
    guard let data = Data(base64Encoded: payload),
      let claims = try? JSONDecoder().decode(Claims.self, from: data)
    else { return nil }
    return Date(timeIntervalSince1970: claims.exp)
  }

  public static func refreshDelay(for token: String, now: Date = Date()) -> TimeInterval {
    guard let expiry = expiry(of: token) else { return 60 }
    return max(5, expiry.timeIntervalSince(now) - 60)
  }
}
