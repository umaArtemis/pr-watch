# PR Watch

A macOS menu bar app that keeps an eye on the pull requests you opened on
GitHub: the CI state of each one, what broke when it broke, and the merge
button when it is actually allowed.

It exists to end the loop of opening GitHub every ten minutes to see whether
CI passed. The menu bar icon already tells you: red when a check is failing,
orange while checks are running, green when something is ready to merge.

![List of pull requests with their CI states](docs/list.png)

## What it does

- **Lists your open pull requests**, sorted by what needs you first: failing,
  ready to merge, blocked, running, draft.
- **Shows CI per pull request** — how many checks passed, are running or
  failed. It covers both GitHub Actions checks and external integrations
  (CodeRabbit, GitGuardian and friends). While checks run, the icon is a ring
  that fills up as each one finishes.
- **Tells you what went wrong** — expand a pull request to see check by check;
  for the failing ones it pulls the annotation message from the job itself
  (the TypeScript error, the assertion that broke). Clicking a check opens its
  log.
- **Explains why a merge is blocked**: conflicts with the base, behind the
  base, missing approval, changes requested, required check failed.
- **Merges in two steps** — the button only shows up when the pull request is
  mergeable and no check is failing or running. Clicking it reveals the merge
  methods that the repository allows. Nothing merges in a single click.
- **Auto-merge** — while CI is still running the button becomes "Auto-merge",
  and GitHub merges on its own once the required checks pass. You can cancel
  it from the panel.
- **Updates the branch** — when a pull request is behind its base, the
  "Update" button merges the base into it.
- **Notifies you** when a pull request breaks CI or becomes ready to merge.
- **Global shortcut** — `⌥P` opens and closes the panel from anywhere, and
  refreshes on open.

## Install

Requires macOS 14 or newer.

### From the DMG

Download the `.dmg` from the [latest release](../../releases/latest) and drag
the app into Applications.

The app is **not signed with an Apple Developer account**, so macOS blocks the
first launch. To allow it: try to open it, click "Done" on the warning, then go
to System Settings → Privacy & Security, scroll to the bottom and click "Open
Anyway". One time only. From the Terminal, the equivalent is:

```sh
xattr -dr com.apple.quarantine "/Applications/PR Watch.app"
```

### From source

Requires the Xcode Command Line Tools. This path skips the warning above,
because an app compiled on your own machine is never quarantined.

```sh
./build.sh --install
```

That builds the bundle into `dist/` and installs it into `~/Applications`,
replacing the previous version. Without the flag it only builds into `dist/`.

## Authentication

The app stores no token. It shells out to the
[GitHub CLI](https://cli.github.com) you already have authenticated, which
reads the credential from the keychain:

```sh
brew install gh
gh auth login
```

The `repo` scope is needed to read checks and to merge. If `gh` is not logged
in, the app says so instead of failing quietly.

## How it works

On each tick the app runs `gh api graphql` and reads the pull requests you
authored (`is:pr is:open author:@me`), across every organization your
credential can reach. Merging and updating a branch are `gh pr merge` and
`gh pr update-branch` — there is no API client of its own, and no token ever
passes through the app.

The interval adapts: 25s while a check is running, 90s when everything is
settled, backing off up to 5 minutes when `gh` fails.

## Development

```sh
./test.sh              # 85 assertions, no full Xcode required
./build.sh             # builds dist/PR Watch.app
./scripts/make-dmg.sh  # builds dist/PRWatch-<version>.dmg
```

The tests cover decoding the GitHub response, the pull request state rules
(what can merge, what is blocked and why) and running `gh` — including the
case where it writes enough to stderr to deadlock a naive pipe read, which
used to freeze the app.

Layout: `Models` (pure rules), `GitHubClient` (the `gh` process and decoding),
`PullRequestStore` (state and polling), `MenuView` (interface),
`StatusItemController` (menu bar icon and panel), `GlobalHotKey` (shortcut).

## Known limitations

- **Not signed or notarized.** Installing from the DMG means going through the
  Gatekeeper warning once per machine.
- **Notifications only work while the app lives in `~/Applications` or
  `/Applications`.** From anywhere else macOS denies the permission without
  asking, and the panel shows a crossed out bell in the footer.
- GitHub computes merge state on demand, so a freshly opened pull request
  shows up as "Checking…" until the next refresh.
- The auto-merge button depends on "Allow auto-merge" being enabled on the
  repository.
- Merging does not delete the branch; GitHub does that if the repository is
  configured for it.

## Login item

The app registers itself as a login item on first launch. To turn that off, go
to System Settings → General → Login Items. It respects the choice and will not
register itself again; to opt back in, run
`defaults delete com.artemis.prwatch loginItemRegistered` and open it again.

## License

MIT — see [LICENSE](LICENSE).
