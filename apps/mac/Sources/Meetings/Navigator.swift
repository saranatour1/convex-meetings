import Foundation
import MeetingsCore
import Observation

enum Route: Hashable {
  case home
  case calendar
  case meeting(String)
}

enum MeetingTab: String, CaseIterable, Identifiable {
  case overview, chat, transcript, recaps

  var id: String { rawValue }

  var title: String {
    switch self {
    case .overview: "Overview"
    case .chat: "Chat"
    case .transcript: "Transcript"
    case .recaps: "Recaps"
    }
  }
}

@MainActor
@Observable
final class Navigator {
  var route: Route? = .home
  var tab: MeetingTab = .overview
  var calendarMode: CalendarMode = .week
  var calendarDate: Date = .now
  var showDeclined = false

  func open(_ code: String, tab: MeetingTab = .overview) {
    self.tab = tab
    route = .meeting(code)
  }

  func select(_ next: Route?) {
    guard let next, next != route else { return }
    tab = .overview
    route = next
  }
}
