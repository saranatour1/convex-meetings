import ConvexMobile
import Foundation

public enum SessionError: Error, LocalizedError, Equatable {
  case signedOut
  case refused(String)

  public var errorDescription: String? {
    switch self {
    case .signedOut: "You're signed out."
    case .refused(let reason): reason
    }
  }
}

public final class AuthApi: @unchecked Sendable {
  private let client: ConvexClient

  public init(deploymentUrl: String) {
    client = ConvexClient(deploymentUrl: deploymentUrl)
  }

  public func startOAuth(_ provider: OAuthProvider, redirectTo: URL) async throws -> OAuthStart {
    try await client.mutation(provider.start, with: ["redirectTo": redirectTo.absoluteString])
  }

  public func completeOAuth(_ provider: OAuthProvider, code: String, state: String) async throws
    -> SignInEnvelope
  {
    try await client.mutation(provider.complete, with: ["code": code, "state": state])
  }

  public func password(email: String, password: String, newAccount: Bool) async throws
    -> SignInEnvelope
  {
    try await client.mutation(
      newAccount ? Api.signUpWithPassword : Api.signInWithPassword,
      with: ["username": email, "password": password]
    )
  }

  public func refresh(_ refreshToken: String) async throws -> RefreshResult {
    try await client.mutation(Api.refreshSession, with: ["refreshToken": refreshToken])
  }

  public func signOut(_ refreshToken: String) async throws {
    try await client.mutation(Api.signOut, with: ["refreshToken": refreshToken])
  }

  public func devEmailSignIn() async -> Bool {
    let values = client.subscribe(to: Api.devEmailSignIn, yielding: Bool.self)
      .replaceError(with: false)
      .values
    for await value in values { return value }
    return false
  }
}

public actor SessionStore {
  private static let account = "session"

  private let keychain: Keychain
  private var tokens: TokenBundle?
  private var refreshing: Task<TokenBundle, Error>?
  private var scheduled: Task<Void, Never>?

  public init(keychain: Keychain) {
    self.keychain = keychain
  }

  public var current: TokenBundle? { tokens }

  public func save(_ bundle: TokenBundle) {
    tokens = bundle
    if let data = try? JSONEncoder().encode(bundle), let text = String(data: data, encoding: .utf8) {
      keychain.write(text, for: Self.account)
    }
  }

  public func clear() -> String? {
    let refreshToken = tokens?.refreshToken ?? stored()?.refreshToken
    tokens = nil
    refreshing?.cancel()
    refreshing = nil
    scheduled?.cancel()
    scheduled = nil
    keychain.delete(Self.account)
    return refreshToken
  }

  public func validTokens(
    now: Date = Date(),
    refresh: @escaping @Sendable (String) async throws -> RefreshResult
  ) async throws -> TokenBundle {
    if let tokens, AccessToken.refreshDelay(for: tokens.accessToken, now: now) > 5 {
      return tokens
    }
    return try await rotate(refresh: refresh)
  }

  public func rotate(refresh: @escaping @Sendable (String) async throws -> RefreshResult)
    async throws -> TokenBundle
  {
    if let refreshing { return try await refreshing.value }
    guard let refreshToken = tokens?.refreshToken ?? stored()?.refreshToken else {
      throw SessionError.signedOut
    }
    let task = Task { () throws -> TokenBundle in
      let result = try await refresh(refreshToken)
      guard result.kind == "rotated", let rotated = result.tokens else {
        throw SessionError.signedOut
      }
      return rotated
    }
    refreshing = task
    defer { refreshing = nil }
    do {
      let rotated = try await task.value
      save(rotated)
      return rotated
    } catch SessionError.signedOut {
      _ = clear()
      throw SessionError.signedOut
    }
  }

  public func keepFresh(
    refresh: @escaping @Sendable (String) async throws -> RefreshResult,
    onIdToken: @escaping @Sendable (String?) -> Void
  ) {
    scheduled?.cancel()
    guard let tokens else { return }
    let delay = AccessToken.refreshDelay(for: tokens.accessToken)
    scheduled = Task { [weak self] in
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled, let self else { return }
      do {
        let rotated = try await self.rotate(refresh: refresh)
        onIdToken(rotated.accessToken)
        await self.keepFresh(refresh: refresh, onIdToken: onIdToken)
      } catch SessionError.signedOut {
        onIdToken(nil)
      } catch {
        try? await Task.sleep(for: .seconds(30))
        await self.keepFresh(refresh: refresh, onIdToken: onIdToken)
      }
    }
  }

  private func stored() -> TokenBundle? {
    guard let text = keychain.read(Self.account) else { return nil }
    return try? JSONDecoder().decode(TokenBundle.self, from: Data(text.utf8))
  }
}

public final class MeetingsAuthProvider: AuthProvider, @unchecked Sendable {
  public typealias T = TokenBundle

  private let api: AuthApi
  private let store: SessionStore

  public init(api: AuthApi, store: SessionStore) {
    self.api = api
    self.store = store
  }

  private var refresh: @Sendable (String) async throws -> RefreshResult {
    { [api] refreshToken in try await api.refresh(refreshToken) }
  }

  public func login(onIdToken: @Sendable @escaping (String?) -> Void) async throws -> TokenBundle {
    guard let tokens = await store.current else { throw SessionError.signedOut }
    await store.keepFresh(refresh: refresh, onIdToken: onIdToken)
    return tokens
  }

  public func loginFromCache(onIdToken: @Sendable @escaping (String?) -> Void) async throws
    -> TokenBundle
  {
    let tokens = try await store.validTokens(refresh: refresh)
    await store.keepFresh(refresh: refresh, onIdToken: onIdToken)
    return tokens
  }

  public func logout() async throws {
    guard let refreshToken = await store.clear() else { return }
    try? await api.signOut(refreshToken)
  }

  public func extractIdToken(from authResult: TokenBundle) -> String {
    authResult.accessToken
  }
}
