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

  public var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}

public enum Response: String, Decodable, Sendable {
  case pending, accepted, declined
}

public enum MeetingKind: String, Codable, Sendable, CaseIterable, Identifiable {
  case groupCall, webinar, classroom, audioRoom

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .groupCall: "Group call"
    case .webinar: "Webinar"
    case .classroom: "Classroom"
    case .audioRoom: "Audio room"
    }
  }

  public var summary: String {
    switch self {
    case .groupCall: "Everyone talks and shares"
    case .webinar: "Hosts on stage, others ask to speak"
    case .classroom: "Instructor, students and breakout rooms"
    case .audioRoom: "Voice only"
    }
  }
}

public struct MyMeeting: Decodable, Sendable, Identifiable, Equatable {
  public struct LastSession: Decodable, Sendable, Equatable {
    public let id: String
    public let number: Double
    public let startedAt: Double
    public let hasSummary: Bool
    public let hasRecording: Bool
    public let inCall: Double

    enum CodingKeys: String, CodingKey {
      case id = "_id"
      case number, startedAt, hasSummary, hasRecording, inCall
    }

    public var started: Date { Date(timeIntervalSince1970: startedAt / 1000) }
  }

  public let id: String
  public let code: String
  public let link: String
  public let title: String
  public let kind: MeetingKind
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
    case code, link, title, kind, startsAt, endsAt, timeZone, rrule, endedAt, response, role,
      lastSession
  }

  public var start: Date { Date(timeIntervalSince1970: startsAt / 1000) }
  public var end: Date { Date(timeIntervalSince1970: endsAt / 1000) }
  public var repeats: Bool { rrule != nil }
  public var peopleInCall: Int { Int(lastSession?.inCall ?? 0) }
  public var isLive: Bool { endedAt == nil && response != .declined && peopleInCall > 0 }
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

  public var standing: String {
    if agent != nil { return "AI agent" }
    if role == "host" { return "Host" }
    if isGuest { return "Guest" }
    switch response {
    case .accepted: return "Going"
    case .declined: return "Not going"
    case .pending: return "Hasn't replied"
    }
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

  public var isHost: Bool { role == "host" }
}

public struct MeetingSession: Decodable, Sendable, Identifiable, Equatable {
  public let id: String
  public let number: Double
  public let startedAt: Double
  public let endedAt: Double?
  public let attendees: Double
  public let summary: String?
  public let hasTranscript: Bool
  public let hasRecording: Bool

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case number, startedAt, endedAt, attendees, summary, hasTranscript, hasRecording
  }

  public var started: Date { Date(timeIntervalSince1970: startedAt / 1000) }
  public var ended: Date? { endedAt.map { Date(timeIntervalSince1970: $0 / 1000) } }
}

public struct MeetingDetail: Decodable, Sendable, Identifiable, Equatable {
  public let id: String
  public let code: String
  public let link: String
  public let title: String
  public let kind: MeetingKind
  public let recap: Bool
  public let `protected`: Bool
  public let access: String
  public let description: String?
  public let location: String?
  public let endedAt: Double?
  public let time: MeetingTime?
  public let me: MeetingMe
  public let people: [Person]
  public let sessions: [MeetingSession]

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case code, link, title, kind, recap, `protected`, access, description, location, endedAt,
      time, me, people, sessions
  }

  public var isLive: Bool { endedAt == nil && sessions.contains { $0.endedAt == nil } }
  public var isPublicRoom: Bool { access == "public" }
  public var lastCall: MeetingSession? { sessions.first { $0.endedAt != nil } }

  public func othersInCall(excluding memberId: String) -> [Person] {
    people.filter { $0.inCall && $0.id != memberId }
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

public struct TranscriptLine: Decodable, Sendable, Identifiable, Equatable {
  public let id: String
  public let memberId: String
  public let at: Double
  public let text: String
  public let name: String

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case memberId, at, text, name
  }

  public var said: Date { Date(timeIntervalSince1970: at / 1000) }
}

public struct UserSettings: Decodable, Sendable, Equatable {
  public let activeOrgId: String?
  public let defaultKind: MeetingKind
  public let defaultMinutes: Double
  public let defaultRecap: Bool
  public let joinMuted: Bool
  public let joinCameraOff: Bool
}

public struct Org: Decodable, Sendable, Identifiable, Equatable {
  public let id: String
  public let name: String

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case name
  }

  public static func active(_ orgs: [Org], settings: UserSettings?) -> Org? {
    orgs.first { $0.id == settings?.activeOrgId } ?? orgs.first
  }
}

public struct OrgMember: Decodable, Sendable, Identifiable, Equatable, Hashable {
  public let id: String
  public let userId: String
  public let name: String
  public let email: String?
  public let imageUrl: String?

  enum CodingKeys: String, CodingKey {
    case id = "_id"
    case userId, name, email, imageUrl
  }
}

public struct CreatedMeeting: Decodable, Sendable, Equatable {
  public let meetingId: String
  public let code: String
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
