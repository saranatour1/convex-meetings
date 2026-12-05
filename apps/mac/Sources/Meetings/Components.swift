import AppKit
import MeetingsCore
import SwiftUI

extension MeetingKind {
  var color: Color {
    switch self {
    case .groupCall: .blue
    case .webinar: .purple
    case .classroom: .green
    case .audioRoom: .orange
    }
  }
}

struct KindDot: View {
  let color: Color

  init(_ kind: MeetingKind) {
    color = kind.color
  }

  init(color: Color) {
    self.color = color
  }

  var body: some View {
    Circle().fill(color).frame(width: 7, height: 7)
  }
}

struct LiveDot: View {
  var body: some View {
    Circle()
      .fill(.green)
      .frame(width: 7, height: 7)
      .overlay(Circle().stroke(.green.opacity(0.35), lineWidth: 3))
  }
}

struct Pill: View {
  enum Tone {
    case live, warning, danger, neutral
  }

  let text: String
  var tone: Tone = .neutral

  var body: some View {
    Text(text)
      .font(.caption2.weight(.semibold))
      .monospacedDigit()
      .lineLimit(1)
      .padding(.horizontal, 7)
      .padding(.vertical, 2)
      .foregroundStyle(foreground)
      .background(background, in: .capsule)
      .overlay {
        if tone == .neutral { Capsule().strokeBorder(.separator) }
      }
  }

  private var foreground: Color {
    switch tone {
    case .live: .green
    case .warning: .orange
    case .danger: .white
    case .neutral: .secondary
    }
  }

  private var background: Color {
    switch tone {
    case .live: .green.opacity(0.15)
    case .warning: .orange.opacity(0.15)
    case .danger: .red
    case .neutral: .clear
    }
  }
}

struct StatusPill: View {
  let status: MeetingStatus?

  var body: some View {
    switch status {
    case .ended: Pill(text: "Ended")
    case .live: Pill(text: "LIVE", tone: .live)
    case .soon(let countdown): Pill(text: countdown, tone: .warning)
    case nil: EmptyView()
    }
  }
}

struct KindBadge: View {
  let kind: MeetingKind
  var room = false

  var body: some View {
    HStack(spacing: 5) {
      KindDot(color: room ? .secondary : kind.color)
      Text(room ? "Public room" : kind.label)
    }
    .font(.caption.weight(.medium))
    .padding(.horizontal, 8)
    .padding(.vertical, 3)
    .overlay(Capsule().strokeBorder(.separator))
  }
}

struct SectionTitle<Accessory: View>: View {
  let title: String
  var live = false
  @ViewBuilder var accessory: Accessory

  var body: some View {
    HStack(spacing: 8) {
      if live { LiveDot() }
      Text(title).font(.headline)
      Spacer()
      accessory
    }
    .frame(minHeight: 24)
  }
}

extension SectionTitle where Accessory == EmptyView {
  init(_ title: String, live: Bool = false) {
    self.init(title: title, live: live) { EmptyView() }
  }
}

struct RowList<Item: Identifiable, Row: View>: View {
  let items: [Item]
  @ViewBuilder let row: (Item) -> Row

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
        if index > 0 { Divider() }
        row(item)
          .padding(.horizontal, 14)
          .padding(.vertical, 10)
      }
    }
    .card()
  }
}

struct Card: ViewModifier {
  func body(content: Content) -> some View {
    content
      .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
  }
}

extension View {
  func card() -> some View {
    modifier(Card())
  }
}

struct Avatar: View {
  let name: String
  let url: String?
  var size: CGFloat = 28

  var body: some View {
    AsyncImage(url: url.flatMap(URL.init(string:))) { image in
      image.resizable().scaledToFill()
    } placeholder: {
      Text(String(name.prefix(1)).uppercased())
        .font(.system(size: size * 0.42, weight: .semibold))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary)
    }
    .frame(width: size, height: size)
    .clipShape(.circle)
  }
}

struct JoinButton: View {
  let code: String
  @Environment(AppModel.self) private var model
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Button {
      model.navigator.open(code)
      openWindow(id: "call", value: CallRequest(code: code))
    } label: {
      Label("Join", systemImage: "video.fill")
    }
  }
}

enum Clipboard {
  static func copy(_ url: URL) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(url.absoluteString, forType: .string)
  }
}
