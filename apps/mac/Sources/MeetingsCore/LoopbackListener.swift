import Foundation
import Network

public enum LoopbackError: Error, LocalizedError, Equatable {
  case portInUse
  case cancelled

  public var errorDescription: String? {
    switch self {
    case .portInUse: "Meetings couldn't listen for the sign-in. Quit other copies of Meetings and try again."
    case .cancelled: "Sign-in was cancelled."
    }
  }
}

public final class LoopbackListener: @unchecked Sendable {
  public static let port: UInt16 = 43117
  public static let redirectURL = URL(string: "http://127.0.0.1:43117/auth")!

  private static let returnPage = """
    <!doctype html><html><head><meta charset="utf-8"><title>Meetings</title>
    <style>body{font:16px -apple-system,system-ui,sans-serif;display:grid;place-items:center;min-height:90vh;color:#222}
    @media (prefers-color-scheme: dark){body{background:#111;color:#eee}}</style></head>
    <body><main><h1>Go back to Meetings</h1><p>You can close this tab.</p></main></body></html>
    """

  private let queue = DispatchQueue(label: "stream.convex-meetings.loopback")
  private var listener: NWListener?
  private var continuation: CheckedContinuation<[String: String], Error>?

  public init() {}

  public func waitForCallback(path: String = "/auth") async throws -> [String: String] {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        queue.async { self.start(path: path, continuation: continuation) }
      }
    } onCancel: {
      queue.async { self.finish(.failure(LoopbackError.cancelled)) }
    }
  }

  public func cancel() {
    queue.async { self.finish(.failure(LoopbackError.cancelled)) }
  }

  public static func query(fromRequest data: Data, path: String) -> [String: String]? {
    guard let text = String(data: data, encoding: .utf8),
      let line = text.split(separator: "\r\n", maxSplits: 1).first
    else { return nil }
    let parts = line.split(separator: " ")
    guard parts.count >= 2, parts[0] == "GET",
      let components = URLComponents(string: String(parts[1])),
      components.path == path
    else { return nil }
    return Dictionary(
      (components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
      uniquingKeysWith: { first, _ in first }
    )
  }

  private static func response(status: String, body: String) -> Data {
    let bytes = Data(body.utf8)
    let head = [
      "HTTP/1.1 \(status)",
      "Content-Type: text/html; charset=utf-8",
      "Content-Length: \(bytes.count)",
      "Cache-Control: no-store",
      "Connection: close",
      "",
      "",
    ].joined(separator: "\r\n")
    return Data(head.utf8) + bytes
  }

  private func start(path: String, continuation: CheckedContinuation<[String: String], Error>) {
    finish(.failure(LoopbackError.cancelled))
    self.continuation = continuation
    let parameters = NWParameters.tcp
    parameters.requiredInterfaceType = .loopback
    parameters.allowLocalEndpointReuse = true
    guard let port = NWEndpoint.Port(rawValue: Self.port),
      let listener = try? NWListener(using: parameters, on: port)
    else {
      finish(.failure(LoopbackError.portInUse))
      return
    }
    listener.stateUpdateHandler = { [weak self] state in
      if case .failed = state { self?.finish(.failure(LoopbackError.portInUse)) }
    }
    listener.newConnectionHandler = { [weak self] connection in
      self?.handle(connection, path: path)
    }
    self.listener = listener
    listener.start(queue: queue)
  }

  private func handle(_ connection: NWConnection, path: String) {
    connection.start(queue: queue)
    connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) {
      [weak self] data, _, _, _ in
      let query = data.flatMap { Self.query(fromRequest: $0, path: path) }
      let response =
        query == nil
        ? Self.response(status: "404 Not Found", body: "")
        : Self.response(status: "200 OK", body: Self.returnPage)
      connection.send(
        content: response,
        completion: .contentProcessed { _ in connection.cancel() }
      )
      if let query { self?.finish(.success(query)) }
    }
  }

  private func finish(_ result: Result<[String: String], Error>) {
    listener?.cancel()
    listener = nil
    guard let continuation else { return }
    self.continuation = nil
    continuation.resume(with: result)
  }
}
