# PR Watch

macOS menu bar app that tracks the pull requests you opened on GitHub. Swift
package, no dependencies, shells out to the `gh` CLI.

## Conventions for this repository

**This repository is public.** Never commit anything that identifies an
employer, an internal repository, a colleague or a customer — that includes
test fixtures, screenshots and commit messages. Fixtures use neutral names
(`acme/store-web`, `umaArtemis/pr-watch`).

**Everything is in English**, overriding the global preference for Portuguese:
source, user interface strings, notifications, error messages, README, commit
messages and pull request descriptions.

**No comments in code**, per the global instructions. Names carry the meaning.

## Building and testing

```sh
./test.sh              # assertion harness, runs without full Xcode
./build.sh --install   # builds and installs into ~/Applications
./scripts/make-dmg.sh  # builds the DMG for distribution
```

This machine has only the Command Line Tools, so `XCTest` and `swift-testing`
do not exist and `swift test` cannot run. `test.sh` compiles `Models.swift`,
`GitHubClient.swift` and `Tests/main.swift` with `swiftc` into a plain binary
of assertions. Keep new tests there.

Notifications only work when the app runs from `~/Applications` or
`/Applications`; from `dist/` macOS denies the permission without prompting.
`pkill -f "PR Watch"` kills whatever instance is in the menu bar, including the
one in use.

## Verifying the interface without a screen

Compile the sources plus a scratch `main.swift` with `swiftc`. Three harnesses
have paid off:

1. `ImageRenderer` to PNG for visual checks. It does not materialize content
   inside a `ScrollView` — render the rows outside the scroll.
2. `NSWindow` plus `NSHostingView` for real layout. `cacheDisplay` does not
   draw text, so measure instead of looking: scan the `NSBitmapImageRep` for
   the first row containing ink, or instrument sections with a `GeometryReader`
   that prints heights.
3. `NSStatusItem` and `MenuPanel` instantiated for real, finding the panel in
   `NSApp.windows`, to measure open/close/expand and hotkey registration.

Top level code compiled straight with `swiftc` is not `@MainActor`; wrap it in
`MainActor.assumeIsolated { }`. `PullRequestStore(fixtures:)` fills the store
without touching the network.

## Traps already paid for

- `MenuBarExtraHostingView.fittingSize` returns zero, and the `MenuBarExtra`
  window only grows. That is why the shell is `NSStatusItem` plus a panel, and
  why `WindowSizeSync` measures height in SwiftUI via `PreferenceKey`.
- Reading stdout and stderr in sequence deadlocks past 64KB on stderr.
- `fixedSize(vertical:)` on a `ScrollView` makes it claim the content's ideal
  height, so a `maxHeight` clips nothing and the list draws over the footer.
- `Text("#\(number)")` applies a thousands separator; use `Text(verbatim:)`.

## Still unverified

Merge, auto-merge and update-branch have never run end to end against the API —
only their argument construction and the `gh` error path are covered. Confirm
against a real pull request before claiming they work.
