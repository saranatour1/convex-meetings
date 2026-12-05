import Foundation

public enum SignInFlow {
  public static let codeParam = "convexAuthCode"
  public static let errorParam = "convexAuthError"

  private static let messages = [
    "ACCESS_DENIED": "Sign-in was cancelled in the browser.",
    "EXPIRED": "That took too long. Try again.",
    "INVALID_FLOW": "That sign-in didn't start here. Try again.",
    "USER_NOT_FOUND": "No account uses that email. Create one instead.",
    "INVALID_PASSWORD": "That password isn't right.",
    "INVALID_CREDENTIALS": "That email or password isn't right.",
    "RATE_LIMITED": "Too many attempts. Try again shortly.",
  ]

  public static func describe(_ code: String) -> String {
    messages[code] ?? "Sign-in failed. Try again."
  }

  public static func tokens(from envelope: SignInEnvelope) throws -> TokenBundle {
    if envelope.status == "complete", let tokens = envelope.tokens { return tokens }
    throw SessionError.refused(describe(envelope.userError?.error ?? ""))
  }

  public static func code(from query: [String: String]) throws -> String {
    if let error = query[errorParam] { throw SessionError.refused(describe(error)) }
    guard let code = query[codeParam], !code.isEmpty else {
      throw SessionError.refused("Sign-in didn't finish. Try again.")
    }
    return code
  }

  public static func oauth(
    _ provider: OAuthProvider,
    api: AuthApi,
    open: @escaping @Sendable (URL) -> Void
  ) async throws -> TokenBundle {
    let listener = LoopbackListener()
    let callback = Task { try await listener.waitForCallback() }
    do {
      let started = try await api.startOAuth(provider, redirectTo: LoopbackListener.redirectURL)
      guard let url = URL(string: started.redirect) else {
        throw SessionError.refused("Sign-in failed. Try again.")
      }
      open(url)
      let query = try await withTaskCancellationHandler {
        try await callback.value
      } onCancel: {
        callback.cancel()
      }
      let envelope = try await api.completeOAuth(
        provider, code: try code(from: query), state: started.state)
      return try tokens(from: envelope)
    } catch {
      callback.cancel()
      throw error
    }
  }

  public static func password(
    email: String,
    password: String,
    newAccount: Bool,
    api: AuthApi
  ) async throws -> TokenBundle {
    let envelope = try await api.password(
      email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
      password: password,
      newAccount: newAccount
    )
    return try tokens(from: envelope)
  }
}
