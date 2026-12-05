import ConvexMobile
import Foundation

public enum Api {
  public static let viewer = "api/users:viewer"
  public static let settings = "api/settings:getMine"
  public static let myOrgs = "api/orgs:listMine"
  public static let members = "api/members:list"
  public static let myMeetings = "api/meetings:mine"
  public static let meeting = "api/meetings:get"
  public static let respond = "api/meetings:respond"
  public static let startNow = "api/meetings:startNow"
  public static let create = "api/meetings:create"
  public static let cancel = "api/meetings:cancel"
  public static let newLink = "api/meetings:newLink"
  public static let reschedule = "api/meetings:reschedule"
  public static let join = "api/meetings:join"
  public static let messages = "api/messages:list"
  public static let send = "api/messages:send"
  public static let transcript = "api/transcripts:live"
  public static let addTranscriptLine = "api/transcripts:add"
  public static let unreadCount = "api/inbox:unreadCount"
  public static let leftOnDevice = "api/calls:leftOnDevice"
  public static let endCall = "api/calls:end"
  public static let switchHere = "api/calls:switchHere"
  public static let passkeyStep = "api/passkeys:step"
  public static let passkeyTicket = "api/passkeys:ticket"
  public static let devEmailSignIn = "api/auth:devEmailSignIn"
  public static let refreshSession = "api/auth:refreshSession"
  public static let signOut = "api/auth:signOut"
  public static let signInWithPassword = "api/auth:signInWithUsernamePassword"
  public static let signUpWithPassword = "api/auth:signUpWithUsernamePassword"

  public static func page(_ numItems: Double) -> [String: ConvexEncodable?] {
    ["numItems": numItems, "cursor": nil]
  }
}

public enum OAuthProvider: String, CaseIterable, Sendable, Identifiable {
  case google = "Google"
  case github = "Github"

  public var id: String { rawValue }
  public var title: String { self == .google ? "Google" : "GitHub" }
  public var start: String { "api/auth:startSignInWith\(rawValue)" }
  public var complete: String { "api/auth:completeSignInWith\(rawValue)" }
}

public enum Failure {
  public static func message(_ error: Error) -> String {
    guard let clientError = error as? ClientError else { return error.localizedDescription }
    switch clientError {
    case .ConvexError(let data):
      return (try? JSONDecoder().decode(String.self, from: Data(data.utf8))) ?? data
    case .ServerError(let message), .InternalError(let message):
      return serverMessage(message)
    }
  }

  public static func isSignedOut(_ error: Error) -> Bool {
    let text = message(error)
    return text == "Unauthenticated" || text == "Sign in with Google or GitHub"
  }

  static func serverMessage(_ message: String) -> String {
    if message.contains("Connection lost while action was in flight") {
      return "The connection dropped. Try again."
    }
    if message.contains("Authentication changed before the request completed") {
      return "You signed in or out while that was running. Try again."
    }
    return "Something went wrong. Try again."
  }
}
