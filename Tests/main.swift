import Foundation

var performed = 0
var failures: [String] = []

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String, line: Int = #line) {
    performed += 1
    guard actual != expected else { return }
    failures.append("line \(line): \(label) — expected \(expected), got \(actual)")
}

func expectTrue(_ value: Bool, _ label: String, line: Int = #line) {
    performed += 1
    guard !value else { return }
    failures.append("line \(line): \(label) — expected true")
}

func expectFalse(_ value: Bool, _ label: String, line: Int = #line) {
    performed += 1
    guard value else { return }
    failures.append("line \(line): \(label) — expected false")
}

func makePullRequest(
    repo: String = "umaArtemis/pr-watch",
    number: Int = 1,
    url: String = "https://github.com/umaArtemis/pr-watch/pull/1",
    isDraft: Bool = false,
    mergeable: String = "MERGEABLE",
    mergeStateStatus: String = "CLEAN",
    reviewDecision: String? = nil,
    checks: [Check] = [],
    autoMergeAllowed: Bool = true,
    autoMergeEnabled: Bool = false
) -> PullRequest {
    PullRequest(
        repo: repo,
        number: number,
        title: "Title",
        url: url,
        isDraft: isDraft,
        updatedAt: Date(timeIntervalSince1970: 0),
        baseRef: "main",
        mergeable: mergeable,
        mergeStateStatus: mergeStateStatus,
        reviewDecision: reviewDecision,
        checks: checks,
        allowedMerges: [.squash],
        autoMergeAllowed: autoMergeAllowed,
        autoMergeEnabled: autoMergeEnabled
    )
}

func makeCheck(_ state: CheckState, name: String = "check") -> Check {
    Check(name: name, state: state, url: nil)
}

@MainActor
func drainsBothPipesWithoutDeadlocking() async {
    let script = "head -c 200000 /dev/zero | tr '\\0' 'x' >&2; head -c 120000 /dev/zero | tr '\\0' 'y'"
    do {
        let data = try await GitHubClient.execute("/bin/sh", ["-c", script], timeout: 20)
        expectEqual(data.count, 120_000, "stdout fully read while stderr overflows the pipe buffer")
    } catch {
        performed += 1
        failures.append("large stderr deadlocked: \(error.localizedDescription)")
    }
}

@MainActor
func failedCommandReportsStderr() async {
    do {
        _ = try await GitHubClient.execute("/bin/sh", ["-c", "echo boom >&2; exit 3"], timeout: 10)
        performed += 1
        failures.append("expected a thrown error for a non-zero exit")
    } catch {
        expectEqual((error as? GitHubError)?.errorDescription, "boom", "stderr surfaced")
    }
}

@MainActor
func hangingCommandTimesOut() async {
    let started = Date()
    do {
        _ = try await GitHubClient.execute("/bin/sh", ["-c", "sleep 30"], timeout: 1)
        performed += 1
        failures.append("expected a timeout")
    } catch {
        expectEqual((error as? GitHubError)?.errorDescription, GitHubError.timedOut.errorDescription, "timed out")
        expectTrue(Date().timeIntervalSince(started) < 10, "timeout fires without waiting for the process")
    }
}

func pollIntervalAdaptsAndBacksOff() {
    expectEqual(pollInterval(hasPendingChecks: true, consecutiveFailures: 0, panelOpen: false), 25, "pending checks poll faster")
    expectEqual(pollInterval(hasPendingChecks: false, consecutiveFailures: 0, panelOpen: false), 90, "stable poll")
    expectEqual(pollInterval(hasPendingChecks: true, consecutiveFailures: 1, panelOpen: false), 30, "first failure")
    expectEqual(pollInterval(hasPendingChecks: true, consecutiveFailures: 2, panelOpen: false), 60, "second failure")
    expectEqual(pollInterval(hasPendingChecks: true, consecutiveFailures: 4, panelOpen: false), 240, "fourth failure")
    expectEqual(pollInterval(hasPendingChecks: true, consecutiveFailures: 9, panelOpen: false), 300, "capped at five minutes")
}

func pollIntervalIsShortWhilePanelIsOpen() {
    expectEqual(pollInterval(hasPendingChecks: false, consecutiveFailures: 0, panelOpen: true), 10, "open panel refreshes often")
    expectEqual(pollInterval(hasPendingChecks: true, consecutiveFailures: 0, panelOpen: true), 10, "open panel ignores the check state")
    expectEqual(pollInterval(hasPendingChecks: true, consecutiveFailures: 3, panelOpen: true), 120, "backoff wins over the open panel")
}

func relativeAgeReadsAsAClock() {
    expectEqual(relativeAge(0), "just now", "zero")
    expectEqual(relativeAge(4.9), "just now", "under five seconds")
    expectEqual(relativeAge(5), "5s ago", "five seconds")
    expectEqual(relativeAge(59), "59s ago", "just under a minute")
    expectEqual(relativeAge(60), "1m ago", "one minute")
    expectEqual(relativeAge(3599), "59m ago", "just under an hour")
    expectEqual(relativeAge(3600), "1h ago", "one hour")
    expectEqual(relativeAge(7200), "2h ago", "two hours")
}

func browsableURLRejectsNonWebSchemes() {
    expectEqual(browsableURL("https://github.com/run/1")?.absoluteString, "https://github.com/run/1", "https")
    expectEqual(browsableURL("http://ghe.local/run/1")?.absoluteString, "http://ghe.local/run/1", "http")
    expectEqual(browsableURL("file:///etc/passwd"), nil, "file")
    expectEqual(browsableURL("x-apple-something://boom"), nil, "custom scheme")
    expectEqual(browsableURL("/tmp/local"), nil, "no scheme")
    expectEqual(browsableURL(nil), nil, "nil")
}

func runStatusStaysPendingUntilCompleted() {
    expectEqual(CheckState(runStatus: "IN_PROGRESS", conclusion: nil), .pending, "in progress")
    expectEqual(CheckState(runStatus: "QUEUED", conclusion: nil), .pending, "queued")
    expectEqual(CheckState(runStatus: "", conclusion: "SUCCESS"), .pending, "missing status")
}

func runConclusionsMapToStates() {
    expectEqual(CheckState(runStatus: "COMPLETED", conclusion: "SUCCESS"), .success, "success")
    expectEqual(CheckState(runStatus: "COMPLETED", conclusion: "FAILURE"), .failure, "failure")
    expectEqual(CheckState(runStatus: "COMPLETED", conclusion: "TIMED_OUT"), .failure, "timed out")
    expectEqual(CheckState(runStatus: "COMPLETED", conclusion: "STARTUP_FAILURE"), .failure, "startup failure")
    expectEqual(CheckState(runStatus: "COMPLETED", conclusion: "SKIPPED"), .skipped, "skipped")
    expectEqual(CheckState(runStatus: "COMPLETED", conclusion: "CANCELLED"), .cancelled, "cancelled")
    expectEqual(CheckState(runStatus: "COMPLETED", conclusion: nil), .neutral, "no conclusion")
    expectEqual(CheckState(runStatus: "COMPLETED", conclusion: "BRAND_NEW"), .neutral, "unknown conclusion")
}

func statusContextStatesMap() {
    expectEqual(CheckState(statusContext: "SUCCESS"), .success, "context success")
    expectEqual(CheckState(statusContext: "PENDING"), .pending, "context pending")
    expectEqual(CheckState(statusContext: "EXPECTED"), .pending, "context expected")
    expectEqual(CheckState(statusContext: "ERROR"), .failure, "context error")
    expectEqual(CheckState(statusContext: "FAILURE"), .failure, "context failure")
    expectEqual(CheckState(statusContext: ""), .neutral, "context empty")
}

func healthPrefersFailingOverDraft() {
    expectEqual(makePullRequest(isDraft: true, checks: [makeCheck(.failure)]).health, .failing, "draft with failure")
}

func healthIsPendingWhileMergeStateUnknown() {
    expectEqual(
        makePullRequest(mergeStateStatus: "UNKNOWN", checks: [makeCheck(.success)]).health,
        .pending,
        "unknown merge state"
    )
}

func healthReflectsMergeability() {
    expectEqual(makePullRequest().health, .ready, "clean is ready")
    expectEqual(makePullRequest(mergeable: "CONFLICTING", mergeStateStatus: "DIRTY").health, .blocked, "dirty is blocked")
    expectEqual(makePullRequest(isDraft: true).health, .draft, "draft")
}

func canMergeRejectsPendingChecks() {
    let pr = makePullRequest(checks: [makeCheck(.success), makeCheck(.pending, name: "other")])
    expectFalse(pr.canMerge, "pending check blocks merge")
    expectEqual(pr.health, .pending, "pending check drives health")
}

func canMergeAcceptsUnstableAndHooks() {
    expectTrue(makePullRequest(mergeStateStatus: "UNSTABLE").canMerge, "unstable merges")
    expectTrue(makePullRequest(mergeStateStatus: "HAS_HOOKS").canMerge, "hooks merge")
    expectFalse(makePullRequest(mergeStateStatus: "BLOCKED").canMerge, "blocked does not merge")
}

func autoMergeRequiresRepositorySupport() {
    expectTrue(
        makePullRequest(mergeStateStatus: "BLOCKED", checks: [makeCheck(.pending)]).canEnableAutoMerge,
        "blocked with pending checks offers auto-merge"
    )
    expectFalse(
        makePullRequest(mergeStateStatus: "BLOCKED", checks: [makeCheck(.pending)], autoMergeAllowed: false)
            .canEnableAutoMerge,
        "repository without auto-merge"
    )
}

func autoMergeRejectsEnabledFailingAndConflicting() {
    expectFalse(
        makePullRequest(mergeStateStatus: "BLOCKED", checks: [makeCheck(.pending)], autoMergeEnabled: true)
            .canEnableAutoMerge,
        "already enabled"
    )
    expectFalse(
        makePullRequest(mergeStateStatus: "BLOCKED", checks: [makeCheck(.failure)]).canEnableAutoMerge,
        "failing checks"
    )
    expectFalse(
        makePullRequest(mergeable: "CONFLICTING", mergeStateStatus: "DIRTY").canEnableAutoMerge,
        "conflicting"
    )
}

func autoMergeIsHiddenWhenMergeableNow() {
    expectTrue(makePullRequest().canMerge, "clean merges now")
    expectFalse(makePullRequest().canEnableAutoMerge, "no auto-merge when mergeable now")
}

func updateBranchOnlyWhenBehind() {
    expectTrue(makePullRequest(mergeStateStatus: "BEHIND").canUpdateBranch, "behind")
    expectFalse(makePullRequest(mergeStateStatus: "DIRTY").canUpdateBranch, "dirty")
    expectFalse(makePullRequest(isDraft: true, mergeStateStatus: "BEHIND").canUpdateBranch, "draft behind")
}

func blockReasonUsesReviewDecision() {
    expectEqual(
        makePullRequest(mergeStateStatus: "BLOCKED", reviewDecision: "REVIEW_REQUIRED").blockReason,
        "Needs approval",
        "review required"
    )
    expectEqual(
        makePullRequest(mergeStateStatus: "BLOCKED", reviewDecision: "CHANGES_REQUESTED").blockReason,
        "Changes requested",
        "changes requested"
    )
    expectEqual(
        makePullRequest(mergeStateStatus: "BLOCKED").blockReason,
        "Blocked by branch rules",
        "blocked without review decision"
    )
    expectEqual(makePullRequest(mergeStateStatus: "BEHIND").blockReason, "Behind main", "behind")
    expectEqual(makePullRequest(mergeStateStatus: "DIRTY").blockReason, "Conflicts with main", "dirty")
    expectEqual(makePullRequest().blockReason, nil, "clean has no reason")
}

func checkProgressCountsSettledChecks() {
    expectEqual(makePullRequest(checks: []).checkProgress, nil, "no checks")
    expectEqual(makePullRequest(checks: [makeCheck(.success)]).checkProgress, nil, "nothing pending")
    let mixed = makePullRequest(checks: [
        makeCheck(.success, name: "a"),
        makeCheck(.pending, name: "b"),
        makeCheck(.pending, name: "c"),
        makeCheck(.pending, name: "d"),
    ])
    expectEqual(mixed.checkProgress, 0.25, "one of four settled")
    let almost = makePullRequest(checks: [
        makeCheck(.success, name: "a"),
        makeCheck(.failure, name: "b"),
        makeCheck(.skipped, name: "c"),
        makeCheck(.pending, name: "d"),
    ])
    expectEqual(almost.checkProgress, 0.75, "failed and skipped count as settled")
}

func repoNameDropsOwner() {
    expectEqual(makePullRequest(repo: "umaArtemis/pr-watch").repoName, "pr-watch", "repo name")
}

func decodesBothCheckShapesAndSorts() throws {
    let snapshot = try GitHubClient.decodeSnapshot(from: Data(searchFixture.utf8))

    expectEqual(snapshot.login, "umaArtemis", "viewer login")
    expectEqual(snapshot.pullRequests.count, 3, "skips non pull request nodes")
    expectEqual(snapshot.pullRequests.map(\.number), [1, 3, 2], "sorted by health then recency")

    let failing = snapshot.pullRequests[0]
    expectEqual(failing.checks.map(\.name), ["build", "CodeRabbit"], "both check shapes decoded")
    expectEqual(failing.checks.map(\.state), [.failure, .success], "check states decoded")
    expectEqual(failing.checks[1].url, "https://coderabbit.ai/report", "status context url")
    expectEqual(failing.health, .failing, "failing health")
    expectEqual(failing.allowedMerges, [.squash, .rebase], "allowed merge methods")

    let pending = snapshot.pullRequests[2]
    expectEqual(pending.number, 2, "pending pull request last")
    expectTrue(pending.autoMergeEnabled, "auto merge request decoded")
    expectEqual(pending.checks.map(\.state), [.pending], "in progress check is pending")

    let ready = snapshot.pullRequests[1]
    expectFalse(ready.autoMergeEnabled, "null auto merge request")
    expectFalse(ready.canEnableAutoMerge, "repository without auto-merge support")
}

func decodesDuplicateCheckNames() throws {
    let snapshot = try GitHubClient.decodeSnapshot(from: Data(duplicateChecksFixture.utf8))
    expectEqual(snapshot.pullRequests.first?.checks.map(\.name), ["build", "build"], "duplicates kept")
}

func buildsCommandArguments() {
    let pr = makePullRequest(url: "https://github.com/umaArtemis/pr-watch/pull/7")
    expectEqual(
        GitHubClient.arguments(for: .merge(.squash), on: pr),
        ["pr", "merge", pr.url, "--squash"],
        "merge"
    )
    expectEqual(
        GitHubClient.arguments(for: .enableAutoMerge(.rebase), on: pr),
        ["pr", "merge", pr.url, "--rebase", "--auto"],
        "auto merge"
    )
    expectEqual(
        GitHubClient.arguments(for: .disableAutoMerge, on: pr),
        ["pr", "merge", pr.url, "--disable-auto"],
        "disable auto merge"
    )
    expectEqual(
        GitHubClient.arguments(for: .updateBranch, on: pr),
        ["pr", "update-branch", pr.url],
        "update branch"
    )
}

func classifiesAuthenticationFailure() {
    expectEqual(
        GitHubClient.classify("To get started with GitHub CLI, please run: gh auth login").errorDescription,
        GitHubError.notAuthenticated.errorDescription,
        "auth login hint"
    )
    expectEqual(GitHubClient.classify("").errorDescription, "Could not run gh", "empty stderr")
    expectEqual(GitHubClient.classify("boom").errorDescription, "boom", "verbatim stderr")
}

let searchFixture = """
{
  "data": {
    "viewer": { "login": "umaArtemis" },
    "search": {
      "nodes": [
        {},
        {
          "number": 1,
          "title": "Fix the parser",
          "url": "https://github.com/umaArtemis/pr-watch/pull/1",
          "isDraft": false,
          "updatedAt": "2026-08-13T10:00:00Z",
          "baseRefName": "main",
          "mergeable": "MERGEABLE",
          "mergeStateStatus": "BLOCKED",
          "reviewDecision": "APPROVED",
          "autoMergeRequest": null,
          "repository": {
            "nameWithOwner": "umaArtemis/pr-watch",
            "squashMergeAllowed": true,
            "mergeCommitAllowed": false,
            "rebaseMergeAllowed": true,
            "autoMergeAllowed": true
          },
          "commits": {
            "nodes": [
              {
                "commit": {
                  "statusCheckRollup": {
                    "contexts": {
                      "nodes": [
                        { "name": "build", "status": "COMPLETED", "conclusion": "FAILURE", "detailsUrl": "https://github.com/run/1" },
                        { "context": "CodeRabbit", "state": "SUCCESS", "targetUrl": "https://coderabbit.ai/report" }
                      ]
                    }
                  }
                }
              }
            ]
          }
        },
        {
          "number": 2,
          "title": "Add notifications",
          "url": "https://github.com/umaArtemis/pr-watch/pull/2",
          "isDraft": false,
          "updatedAt": "2026-08-13T11:00:00Z",
          "baseRefName": "main",
          "mergeable": "MERGEABLE",
          "mergeStateStatus": "BLOCKED",
          "reviewDecision": "APPROVED",
          "autoMergeRequest": { "enabledAt": "2026-08-13T11:05:00Z" },
          "repository": {
            "nameWithOwner": "umaArtemis/pr-watch",
            "squashMergeAllowed": true,
            "mergeCommitAllowed": true,
            "rebaseMergeAllowed": true,
            "autoMergeAllowed": true
          },
          "commits": {
            "nodes": [
              {
                "commit": {
                  "statusCheckRollup": {
                    "contexts": {
                      "nodes": [
                        { "name": "test", "status": "IN_PROGRESS", "conclusion": null, "detailsUrl": "https://github.com/run/2" }
                      ]
                    }
                  }
                }
              }
            ]
          }
        },
        {
          "number": 3,
          "title": "Update README",
          "url": "https://github.com/umaArtemis/pr-watch/pull/3",
          "isDraft": false,
          "updatedAt": "2026-08-13T09:00:00Z",
          "baseRefName": "main",
          "mergeable": "MERGEABLE",
          "mergeStateStatus": "CLEAN",
          "reviewDecision": null,
          "autoMergeRequest": null,
          "repository": {
            "nameWithOwner": "umaArtemis/pr-watch",
            "squashMergeAllowed": true,
            "mergeCommitAllowed": false,
            "rebaseMergeAllowed": false,
            "autoMergeAllowed": false
          },
          "commits": {
            "nodes": [
              {
                "commit": {
                  "statusCheckRollup": {
                    "contexts": {
                      "nodes": [
                        { "name": "lint", "status": "COMPLETED", "conclusion": "SUCCESS", "detailsUrl": null }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      ]
    }
  }
}
"""

let duplicateChecksFixture = """
{
  "data": {
    "viewer": { "login": "umaArtemis" },
    "search": {
      "nodes": [
        {
          "number": 9,
          "title": "Two workflows with the same job name",
          "url": "https://github.com/umaArtemis/pr-watch/pull/9",
          "isDraft": false,
          "updatedAt": "2026-08-13T12:00:00Z",
          "baseRefName": "main",
          "mergeable": "MERGEABLE",
          "mergeStateStatus": "CLEAN",
          "reviewDecision": null,
          "autoMergeRequest": null,
          "repository": {
            "nameWithOwner": "umaArtemis/pr-watch",
            "squashMergeAllowed": true,
            "mergeCommitAllowed": false,
            "rebaseMergeAllowed": false,
            "autoMergeAllowed": false
          },
          "commits": {
            "nodes": [
              {
                "commit": {
                  "statusCheckRollup": {
                    "contexts": {
                      "nodes": [
                        { "name": "build", "status": "COMPLETED", "conclusion": "SUCCESS", "detailsUrl": "https://github.com/run/a" },
                        { "name": "build", "status": "COMPLETED", "conclusion": "SUCCESS", "detailsUrl": "https://github.com/run/b" }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      ]
    }
  }
}
"""

pollIntervalAdaptsAndBacksOff()
pollIntervalIsShortWhilePanelIsOpen()
relativeAgeReadsAsAClock()
browsableURLRejectsNonWebSchemes()
runStatusStaysPendingUntilCompleted()
runConclusionsMapToStates()
statusContextStatesMap()
healthPrefersFailingOverDraft()
healthIsPendingWhileMergeStateUnknown()
healthReflectsMergeability()
canMergeRejectsPendingChecks()
canMergeAcceptsUnstableAndHooks()
autoMergeRequiresRepositorySupport()
autoMergeRejectsEnabledFailingAndConflicting()
autoMergeIsHiddenWhenMergeableNow()
updateBranchOnlyWhenBehind()
blockReasonUsesReviewDecision()
checkProgressCountsSettledChecks()
repoNameDropsOwner()
try decodesBothCheckShapesAndSorts()
try decodesDuplicateCheckNames()
buildsCommandArguments()
classifiesAuthenticationFailure()
await drainsBothPipesWithoutDeadlocking()
await failedCommandReportsStderr()
await hangingCommandTimesOut()

if failures.isEmpty {
    print("\(performed) checks, all passed.")
    exit(0)
}

print("\(performed) checks, \(failures.count) failed:")
for failure in failures { print("  " + failure) }
exit(1)
