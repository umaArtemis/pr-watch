import Foundation

enum CheckState: String, Sendable, Hashable {
    case success
    case failure
    case pending
    case neutral
    case skipped
    case cancelled

    init(runStatus: String, conclusion: String?) {
        guard runStatus == "COMPLETED" else {
            self = .pending
            return
        }
        switch conclusion {
        case "SUCCESS": self = .success
        case "NEUTRAL": self = .neutral
        case "SKIPPED": self = .skipped
        case "CANCELLED": self = .cancelled
        case "FAILURE", "TIMED_OUT", "STARTUP_FAILURE", "ACTION_REQUIRED", "STALE": self = .failure
        default: self = .neutral
        }
    }

    init(statusContext state: String) {
        switch state {
        case "SUCCESS": self = .success
        case "PENDING", "EXPECTED": self = .pending
        case "FAILURE", "ERROR": self = .failure
        default: self = .neutral
        }
    }

    var isFailure: Bool { self == .failure }
    var isPending: Bool { self == .pending }
}

struct Check: Sendable, Hashable {
    let name: String
    let state: CheckState
    let url: String?
}

struct Annotation: Sendable, Hashable {
    let checkName: String
    let title: String
    let message: String
    let path: String
}

enum MergeMethod: String, Sendable, CaseIterable {
    case squash
    case merge
    case rebase

    var label: String {
        switch self {
        case .squash: return "Squash"
        case .merge: return "Merge"
        case .rebase: return "Rebase"
        }
    }

    var flag: String { "--\(rawValue)" }
}

enum MergeIntent: Sendable, Equatable {
    case now
    case whenChecksPass
}

struct MergeConfirmation: Sendable, Equatable {
    let pullRequestID: String
    let intent: MergeIntent
}

enum PullRequestAction: Sendable {
    case merge(MergeMethod)
    case enableAutoMerge(MergeMethod)
    case disableAutoMerge
    case updateBranch
}

func pollInterval(hasPendingChecks: Bool, consecutiveFailures: Int, panelOpen: Bool) -> Int {
    guard consecutiveFailures == 0 else {
        return min(30 << min(consecutiveFailures - 1, 4), 300)
    }
    if panelOpen { return 10 }
    return hasPendingChecks ? 25 : 90
}

func relativeAge(_ seconds: TimeInterval) -> String {
    if seconds < 5 { return "just now" }
    if seconds < 60 { return "\(Int(seconds))s ago" }
    if seconds < 3600 { return "\(Int(seconds / 60))m ago" }
    return "\(Int(seconds / 3600))h ago"
}

func browsableURL(_ string: String?) -> URL? {
    guard let string,
          let url = URL(string: string),
          let scheme = url.scheme?.lowercased(),
          scheme == "https" || scheme == "http" else { return nil }
    return url
}

enum Health: Int, Sendable, Comparable {
    case failing = 0
    case ready = 1
    case blocked = 2
    case pending = 3
    case draft = 4

    static func < (lhs: Health, rhs: Health) -> Bool { lhs.rawValue < rhs.rawValue }
}

struct PullRequest: Identifiable, Sendable {
    let repo: String
    let number: Int
    let title: String
    let url: String
    let isDraft: Bool
    let updatedAt: Date
    let baseRef: String
    let mergeable: String
    let mergeStateStatus: String
    let reviewDecision: String?
    let checks: [Check]
    let allowedMerges: [MergeMethod]
    let autoMergeAllowed: Bool
    let autoMergeEnabled: Bool

    var id: String { "\(repo)#\(number)" }

    var repoName: String { repo.split(separator: "/").last.map(String.init) ?? repo }

    var failingChecks: [Check] { checks.filter(\.state.isFailure) }

    var pendingChecks: [Check] { checks.filter(\.state.isPending) }

    var passingCount: Int { checks.filter { $0.state == .success }.count }

    var checkProgress: Double? {
        guard !checks.isEmpty, !pendingChecks.isEmpty else { return nil }
        return Double(checks.count - pendingChecks.count) / Double(checks.count)
    }

    var health: Health {
        if !failingChecks.isEmpty { return .failing }
        if isDraft { return .draft }
        if !pendingChecks.isEmpty || mergeStateStatus == "UNKNOWN" { return .pending }
        if canMerge { return .ready }
        return .blocked
    }

    var canMerge: Bool {
        guard !isDraft, mergeable == "MERGEABLE" else { return false }
        guard failingChecks.isEmpty, pendingChecks.isEmpty else { return false }
        return ["CLEAN", "UNSTABLE", "HAS_HOOKS"].contains(mergeStateStatus)
    }

    var canEnableAutoMerge: Bool {
        guard autoMergeAllowed, !autoMergeEnabled, !isDraft, !canMerge else { return false }
        guard failingChecks.isEmpty, mergeable != "CONFLICTING" else { return false }
        return ["BLOCKED", "BEHIND", "UNSTABLE", "UNKNOWN", "CLEAN"].contains(mergeStateStatus)
    }

    var canUpdateBranch: Bool { !isDraft && mergeStateStatus == "BEHIND" }

    var blockReason: String? {
        if isDraft { return "Draft" }
        switch mergeStateStatus {
        case "DIRTY": return "Conflicts with \(baseRef)"
        case "BEHIND": return "Behind \(baseRef)"
        case "UNKNOWN": return "Checking…"
        case "BLOCKED":
            switch reviewDecision {
            case "CHANGES_REQUESTED": return "Changes requested"
            case "REVIEW_REQUIRED": return "Needs approval"
            default: return !failingChecks.isEmpty ? "Required check failed" : "Blocked by branch rules"
            }
        default: return nil
        }
    }

    var reviewLabel: String? {
        switch reviewDecision {
        case "APPROVED": return "Approved"
        case "CHANGES_REQUESTED": return "Changes requested"
        case "REVIEW_REQUIRED": return "Review required"
        default: return nil
        }
    }

    var sortKey: (Int, Date) { (health.rawValue, updatedAt) }
}
