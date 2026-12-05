import Foundation

public struct Page<Item: Decodable & Sendable>: Decodable, Sendable {
  public let page: [Item]
  public let isDone: Bool
  public let continueCursor: String
}

public struct Viewer: Decodable, Sendable, Equatable {
  public let id: String
  public let name: String
  public let email: String?
  public let imageUrl: String?

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case name, email, imageUrl
  }
}

public enum Response: String, Decodable, Sendable {
  case pending, accepted, declined
}

public struct MyMeeting: Decodable, Sendable, Identifiable, Equatable {
  public struct LastSession: Decodable, Sendable, Equatable {
    public let number: Double
    public let inCall: Double
  }

  public let id: String
  public let code: String
  public let title: String
  public let startsAt: Double
  public let endsAt: Double
  public let timeZone: String
  public let rrule: String?
  public let endedAt: Double?
  public let response: Response
  public let role: String
  public let lastSession: LastSession?

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case code, title, startsAt, endsAt, timeZone, rrule, endedAt, response, role, lastSession
  }

  public var start: Date { Date(timeIntervalSince1970: startsAt / 1000) }
  public var end: Date { Date(timeIntervalSince1970: endsAt / 1000) }
  public var repeats: Bool { rrule != nil }
  public var isLive: Bool { endedAt == nil && (lastSession?.inCall ?? 0) > 0 }
}

public struct MeetingTime: Decodable, Sendable, Equatable {
  public let startsAt: Double
  public let endsAt: Double
  public let timeZone: String
  public let rrule: String?

  public var start: Date { Date(timeIntervalSince1970: startsAt / 1000) }
  public var end: Date { Date(timeIntervalSince1970: endsAt / 1000) }
}

public struct Person: Decodable, Sendable, Identifiable, Equatable {
  public let id: String
  public let name: String
  public let email: String?
  public let imageUrl: String?
  public let role: String
  public let response: Response
  public let removed: Bool
  public let isGuest: Bool
  public let agent: String?
  public let inCall: Bool

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case name, email, imageUrl, role, response, removed, isGuest, agent, inCall
  }
}

public struct MeetingMe: Decodable, Sendable, Equatable {
  public let id: String
  public let role: String
  public let response: Response
  public let removed: Bool
  public let devicesInCall: Double
  public let canControl: Bool

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case role, response, removed, devicesInCall, canControl
  }
}

public struct MeetingDetail: Decodable, Sendable, Identifiable, Equatable {
  public let id: String
  public let code: String
  public let link: String
  public let title: String
  public let description: String?
  public let location: String?
  public let endedAt: Double?
  public let time: MeetingTime?
  public let me: MeetingMe
  public let people: [Person]

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case code, link, title, description, location, endedAt, time, me, people
  }
}

public struct ChatMessage: Decodable, Sendable, Identifiable, Equatable {
  public let id: String
  public let creationTime: Double
  public let body: String
  public let pending: Bool
  public let authorName: String
  public let authorImageUrl: String?
  public let mine: Bool

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case creationTime = "_creationTime"
    case body, pending, authorName, authorImageUrl, mine
  }

  public var sentAt: Date { Date(timeIntervalSince1970: creationTime / 1000) }
}

public struct JoinResult: Decodable, Sendable, Equatable {
  public let agent: Bool
  public let token: String?
}

public struct PasskeyTicket: Decodable, Sendable {
  public let ticket: String
}

public enum PasskeyStep: String, Decodable, Sendable {
  case oauth, enroll, verify, done
}

public struct TokenBundle: Codable, Sendable, Equatable {
  public let accessToken: String
  public let refreshToken: String
  public let userId: String

  public init(accessToken: String, refreshToken: String, userId: String) {
    self.accessToken = accessToken
    self.refreshToken = refreshToken
    self.userId = userId
  }
}

public struct UserError: Decodable, Sendable, Equatable {
  public let error: String
}

public struct SignInEnvelope: Decodable, Sendable {
  public let status: String
  public let tokens: TokenBundle?
  public let userError: UserError?
}

public struct RefreshResult: Decodable, Sendable {
  public let kind: String
  public let tokens: TokenBundle?
}

public struct OAuthStart: Decodable, Sendable {
  public let redirect: String
  public let state: String
}
