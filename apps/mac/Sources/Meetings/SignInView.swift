import MeetingsCore
import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    switch model.phase {
    case .starting:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    case .signedOut:
      SignInView()
    case .signedIn:
      SignedInView()
    }
  }
}

struct SignInView: View {
  @Environment(AppModel.self) private var model
  @State private var devEmail = false
  @State private var email = ""
  @State private var password = ""

  var body: some View {
    VStack(spacing: 18) {
      Image(systemName: "video.bubble.fill")
        .font(.system(size: 44))
        .foregroundStyle(.tint)
      Text("Meetings").font(.largeTitle.bold())
      Text("Sign in with the account you use on \(model.config.siteURL.host() ?? "the web").")
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)

      if model.waiting == .browser {
        ProgressView()
        Text("Finish signing in in your browser, then come back here.")
          .multilineTextAlignment(.center)
        Button("Cancel") { model.cancelSignIn() }
      } else {
        ForEach(OAuthProvider.allCases) { provider in
          Button {
            model.signIn(with: provider)
          } label: {
            Text("Continue with \(provider.title)").frame(maxWidth: .infinity)
          }
          .controlSize(.large)
          .disabled(model.waiting != nil)
        }
        if devEmail { devEmailForm }
      }

      if let error = model.signInError {
        Text(error)
          .foregroundStyle(.red)
          .multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: 320)
    .padding(40)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .task { devEmail = await model.devEmailAvailable() }
  }

  private var devEmailForm: some View {
    VStack(spacing: 10) {
      Divider()
      Text("Development sign-in").font(.caption).foregroundStyle(.secondary)
      TextField("Email", text: $email)
        .textContentType(.username)
      SecureField("Password", text: $password)
        .textContentType(.password)
        .onSubmit { model.signIn(email: email, password: password, newAccount: false) }
      HStack {
        Button("Create account") {
          model.signIn(email: email, password: password, newAccount: true)
        }
        Spacer()
        Button("Sign in") {
          model.signIn(email: email, password: password, newAccount: false)
        }
        .keyboardShortcut(.defaultAction)
      }
      .disabled(email.isEmpty || password.isEmpty || model.waiting != nil)
    }
    .textFieldStyle(.roundedBorder)
  }
}

struct SignedInView: View {
  @Environment(AppModel.self) private var model
  @State private var step = Live<PasskeyStep?>()

  var body: some View {
    Group {
      switch step.state {
      case .loading:
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      case .failed(let error):
        Problem(title: "Couldn't reach Meetings", message: Failure.message(error))
      case .loaded(let value):
        switch value {
        case .done: HomeView()
        case .enroll: PasskeyView(enrolling: true)
        case .verify: PasskeyView(enrolling: false)
        case .oauth: OAuthOnlyView()
        case nil: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }
    .task { await step.follow(model.client, Api.passkeyStep) }
    .onChange(of: step.value == .some(nil)) { _, signedOut in
      if signedOut { Task { await model.signOut() } }
    }
  }
}

struct PasskeyView: View {
  let enrolling: Bool
  @Environment(AppModel.self) private var model
  @State private var opening = false
  @State private var error: String?

  var body: some View {
    VStack(spacing: 16) {
      Image(systemName: "person.badge.key.fill")
        .font(.system(size: 40))
        .foregroundStyle(.tint)
      Text(enrolling ? "Add a passkey" : "Confirm it's you").font(.title2.bold())
      Text(
        enrolling
          ? "Your account needs a passkey. Your browser will help you make one, then you'll come back here."
          : "Your browser will ask for your passkey, then you'll come back here."
      )
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
      Button {
        Task { await open() }
      } label: {
        Text("Continue in browser").frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(opening)
      if let error { Text(error).foregroundStyle(.red) }
      Button("Sign out") { Task { await model.signOut() } }
        .buttonStyle(.link)
    }
    .frame(maxWidth: 340)
    .padding(40)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func open() async {
    opening = true
    error = nil
    do {
      try await model.openPasskeyPage()
    } catch {
      self.error = Failure.message(error)
    }
    opening = false
  }
}

struct OAuthOnlyView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(spacing: 14) {
      Text("Sign in with Google or GitHub").font(.title2.bold())
      Text("This account was made with a username, which Meetings no longer supports.")
        .foregroundStyle(.secondary)
      Button("Sign out") { Task { await model.signOut() } }
    }
    .padding(40)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct Problem: View {
  let title: String
  let message: String

  var body: some View {
    ContentUnavailableView(
      title, systemImage: "exclamationmark.triangle", description: Text(message))
  }
}
