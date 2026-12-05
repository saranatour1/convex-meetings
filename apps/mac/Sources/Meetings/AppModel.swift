import AppKit
import ConvexMobile
import MeetingsCore
import Observation

@MainActor
@Observable
final class AppModel {
  enum Phase {
    case starting, signedOut, signedIn
  }

  enum Waiting {
    case browser, password
  }

  let config: AppConfig
  let client: ConvexClientWithAuth<TokenBundle>
  let navigator = Navigator()
  var phase: Phase = .starting
  var waiting: Waiting?
  var signInError: String?

  @ObservationIgnored private let authApi: AuthApi
  @ObservationIgnored private let store: SessionStore
  @ObservationIgnored private var signInTask: Task<Void, Never>?
  @ObservationIgnored private var attempt = 0

  init(config: AppConfig = .resolve()) {
    let authApi = AuthApi(deploymentUrl: config.convexURL)
    let store = SessionStore(keychain: Keychain(service: "stream.convex-meetings.mac"))
    self.config = config
    self.authApi = authApi
    self.store = store
    client = ConvexClientWithAuth(
      deploymentUrl: config.convexURL,
      authProvider: MeetingsAuthProvider(api: authApi, store: store)
    )
  }

  func restore() async {
    guard phase == .starting else { return }
    switch await client.loginFromCache() {
    case .success: phase = .signedIn
    case .failure: phase = .signedOut
    }
  }

  func signIn(with provider: OAuthProvider) {
    let authApi = authApi
    begin(.browser) {
      try await SignInFlow.oauth(provider, api: authApi) { url in
        Task { @MainActor in NSWorkspace.shared.open(url) }
      }
    }
  }

  func signIn(email: String, password: String, newAccount: Bool) {
    let authApi = authApi
    begin(.password) {
      try await SignInFlow.password(
        email: email, password: password, newAccount: newAccount, api: authApi)
    }
  }

  func cancelSignIn() {
    signInTask?.cancel()
    signInTask = nil
    waiting = nil
  }

  func signOut() async {
    cancelSignIn()
    await client.logout()
    NSApp.dockTile.badgeLabel = nil
    navigator.route = .home
    phase = .signedOut
  }

  func handle(_ error: Error) {
    guard Failure.isSignedOut(error), phase == .signedIn else { return }
    Task { await signOut() }
  }

  func devEmailAvailable() async -> Bool {
    await authApi.devEmailSignIn()
  }

  func openPasskeyPage() async throws {
    let result: PasskeyTicket = try await client.mutation(Api.passkeyTicket)
    NSWorkspace.shared.open(config.passkeyURL(ticket: result.ticket))
  }

  private func begin(_ kind: Waiting, _ run: @escaping @Sendable () async throws -> TokenBundle) {
    signInTask?.cancel()
    attempt += 1
    let current = attempt
    signInError = nil
    waiting = kind
    signInTask = Task {
      defer { if attempt == current { waiting = nil } }
      do {
        let tokens = try await run()
        try Task.checkCancellation()
        await store.save(tokens)
        switch await client.login() {
        case .success: phase = .signedIn
        case .failure(let error): signInError = Failure.message(error)
        }
      } catch is CancellationError {
      } catch LoopbackError.cancelled {
      } catch {
        if attempt == current { signInError = Failure.message(error) }
      }
    }
  }
}
