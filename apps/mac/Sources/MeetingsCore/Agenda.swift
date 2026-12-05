import Foundation

public struct Agenda: Equatable, Sendable {
  public let live: [MyMeeting]
  public let needsReply: [MyMeeting]
  public let comingUp: [MyMeeting]

  public init(_ meetings: [MyMeeting], now: Date) {
    let open = meetings.filter { $0.endedAt == nil && ($0.repeats || $0.end > now || $0.isLive) }
    live = open.filter(\.isLive).sorted { $0.start < $1.start }
    let notLive = open.filter { !$0.isLive }
    needsReply =
      notLive
      .filter { $0.response == .pending }
      .sorted { $0.start < $1.start }
    comingUp =
      notLive
      .filter { $0.response == .accepted }
      .sorted { $0.start < $1.start }
  }

  public var isEmpty: Bool { live.isEmpty && needsReply.isEmpty && comingUp.isEmpty }

  public static func joinable(_ meeting: MyMeeting, now: Date) -> Bool {
    meeting.isLive || meeting.repeats || meeting.start.timeIntervalSince(now) <= 10 * 60
  }
}
