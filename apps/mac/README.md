# Meetings for Mac

A native macOS app for convex-meetings, written in SwiftUI on the official Convex Swift client ([`convex-swift`](https://github.com/convex/convex-swift) 0.9.0, which wraps the Convex Rust client). It signs in to the same Convex deployment as the website and shows the same home page, calendar, meeting pages (overview, chat, transcript, recaps) and calls. How it fits together is in the Mac app section of [`ARCHITECTURE.md`](../../ARCHITECTURE.md).

Needs macOS 14 or later on Apple silicon, and Swift 6 (Xcode 16 or the Command Line Tools).

## Run

```bash
./scripts/bundle.sh
open build/Meetings.app
```

`bundle.sh` builds a release binary, wraps it in `build/Meetings.app` and signs it ad hoc. It points at production unless you pass other URLs:

```bash
CONVEX_URL=http://127.0.0.1:3210 SITE_URL=http://localhost:3000 ./scripts/bundle.sh
```

`swift run Meetings` also works for quick checks; it reads `CONVEX_URL` and `SITE_URL` from the environment.

## Test

```bash
./scripts/test.sh
```

It runs `swift test`. With only the Command Line Tools installed, it adds the framework and library paths that swift-testing needs there.

## Against a local backend

1. In `packages/backend`, run `npx convex dev` with a local deployment.
2. Set `SITE_URL=http://localhost:3000` and `DEV_EMAIL_SIGN_IN=true` on it with `npx convex env set`. Google and GitHub need their `AUTH_*` variables even if you don't use them.
3. Run the website with `pnpm dev` and bundle the app with the local URLs above.
4. Sign in with the development email form.

## Sign-in

- Google and GitHub open in your browser and come back to the app on `http://127.0.0.1:43117/auth`. Port 43117 must be free while you sign in.
- The passkey step opens `/native/passkey` on the website, because passkeys belong to the site's domain. Once it's done there, the app moves on by itself.
- Tokens are kept in the keychain under `stream.convex-meetings.mac`.

## Calendar

Week and month views of your meetings, like the website's calendar. Drag one of your own one-off meetings to move it, or drag its bottom edge to change its length; both snap to 15 minutes and save at once. Double-click empty time to schedule a meeting there. Repeating meetings are changed on the website.

## Calls

The lobby, dock and side panels are SwiftUI; the video comes from RealtimeKit's web SDK running in a `WKWebView`, because RealtimeKit has no native SDK for macOS. A call needs `REALTIMEKIT_APP_ID` and `REALTIMEKIT_API_TOKEN` on the deployment. Without them the call window says video calls aren't set up yet, and everything else in the app still works.

macOS asks for the microphone and camera the first time you turn one on. If you said no, the lobby says so and has a button to open System Settings. `bundle.sh` signs ad hoc, so every build is a new app to macOS and may ask again.

## Known warnings

`ConvexMobile`'s prebuilt Rust library was built for a newer macOS than this package's minimum, so the linker prints "was built for newer 'macOS' version" warnings. They don't affect the app.
