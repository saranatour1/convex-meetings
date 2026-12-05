import ConvexMobile
import Foundation
import MeetingsCore
import Observation

enum LiveState<Value> {
  case loading
  case loaded(Value)
  case failed(Error)
}

@MainActor
@Observable
final class Live<Value: Decodable> {
  private(set) var state: LiveState<Value> = .loading

  var value: Value? {
    if case .loaded(let value) = state { return value }
    return nil
  }

  func follow(
    _ client: ConvexClient,
    _ name: String,
    _ args: [String: ConvexEncodable?]? = nil,
    onError: (Error) -> Void = { _ in }
  ) async {
    if case .failed = state { state = .loading }
    do {
      for try await next in client.subscribe(to: name, with: args, yielding: Value.self).values {
        state = .loaded(next)
      }
    } catch {
      guard !Task.isCancelled else { return }
      state = .failed(error)
      onError(error)
    }
  }
}

enum Once {
  static func value<Value: Decodable>(
    _ client: ConvexClient,
    _ name: String,
    _ args: [String: ConvexEncodable?]? = nil,
    as type: Value.Type = Value.self
  ) async throws -> Value {
    for try await next in client.subscribe(to: name, with: args, yielding: Value.self).values {
      return next
    }
    throw CancellationError()
  }
}
