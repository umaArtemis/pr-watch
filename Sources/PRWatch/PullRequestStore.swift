import AppKit
import SwiftUI

@MainActor
final class PullRequestStore: ObservableObject {
    @Published private(set) var pullRequests: [PullRequest] = []
    @Published private(set) var login: String?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var annotations: [String: [Annotation]] = [:]
    @Published private(set) var busyID: String?
    @Published private(set) var notificationsUnavailable = false
    @Published var expandedID: String?
    @Published var confirmation: MergeConfirmation?

    private let client = GitHubClient()
    private let notifier = Notifier()
    private var pollingTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var lastHealth: [String: Health] = [:]
    private var consecutiveFailures = 0
    private var isPanelOpen = false
    private let isPreview: Bool

    init() {
        isPreview = false
        startPolling()
    }

    init(fixtures: [PullRequest], loading: Bool = false) {
        isPreview = true
        pullRequests = fixtures
        lastUpdated = Date()
        isLoading = loading
    }

    var failingCount: Int { pullRequests.filter { $0.health == .failing }.count }
    var readyCount: Int { pullRequests.filter { $0.health == .ready }.count }
    var pendingCount: Int { pullRequests.filter { $0.health == .pending }.count }

    var menuBarSymbol: String {
        if errorMessage != nil { return "exclamationmark.triangle.fill" }
        if failingCount > 0 { return "xmark.octagon.fill" }
        if pendingCount > 0 { return "circle.dashed" }
        if readyCount > 0 { return "checkmark.circle.fill" }
        return "checkmark.seal"
    }

    var menuBarColor: NSColor {
        if errorMessage != nil { return .systemOrange }
        if failingCount > 0 { return .systemRed }
        if pendingCount > 0 { return .systemOrange }
        if readyCount > 0 { return .systemGreen }
        return .secondaryLabelColor
    }

    var menuBarBadge: String? {
        guard !pullRequests.isEmpty else { return nil }
        if failingCount > 0 { return "\(failingCount)" }
        return "\(pullRequests.count)"
    }

    func startPolling() {
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: .seconds(self.nextInterval()))
            }
        }
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    private func nextInterval() -> Int {
        pollInterval(
            hasPendingChecks: pullRequests.contains { $0.health == .pending },
            consecutiveFailures: consecutiveFailures,
            panelOpen: isPanelOpen
        )
    }

    func setPanelOpen(_ open: Bool) {
        guard isPanelOpen != open else { return }
        isPanelOpen = open
        stopPolling()
        startPolling()
    }

    func refresh() async {
        guard !isPreview else { return }
        let previous = refreshTask
        let task = Task { [weak self] in
            await previous?.value
            await self?.performRefresh()
        }
        refreshTask = task
        await task.value
    }

    private func performRefresh() async {
        await notifier.requestAuthorization()
        notificationsUnavailable = notifier.availability == .unavailable

        isLoading = true
        defer { isLoading = false }

        do {
            let snapshot = try await client.fetchSnapshot()
            let fetched = snapshot.pullRequests
            await notifyTransitions(in: fetched)
            pullRequests = fetched
            login = snapshot.login ?? login
            errorMessage = nil
            consecutiveFailures = 0
            lastUpdated = Date()
            annotations = annotations.filter { key, _ in fetched.contains { $0.id == key } }
            if let expandedID, let pr = fetched.first(where: { $0.id == expandedID }), !pr.failingChecks.isEmpty {
                await loadAnnotations(for: pr)
            }
        } catch {
            errorMessage = error.localizedDescription
            consecutiveFailures += 1
        }
    }

    private func notifyTransitions(in fetched: [PullRequest]) async {
        var current: [String: Health] = [:]
        for pr in fetched { current[pr.id] = pr.health }
        defer { lastHealth = current }

        guard !lastHealth.isEmpty else { return }

        for pr in fetched {
            guard let previous = lastHealth[pr.id], previous != pr.health else { continue }
            let reference = "\(pr.repoName) #\(pr.number)"
            switch pr.health {
            case .failing:
                await notifier.post(
                    title: "CI failed · \(reference)",
                    body: pr.title,
                    identifier: "\(pr.id)|failing"
                )
            case .ready:
                await notifier.post(
                    title: "Ready to merge · \(reference)",
                    body: pr.title,
                    identifier: "\(pr.id)|ready"
                )
            default:
                break
            }
        }
    }

    func toggleExpansion(_ pr: PullRequest) {
        if expandedID == pr.id {
            expandedID = nil
        } else {
            expandedID = pr.id
            confirmation = nil
            if !pr.failingChecks.isEmpty, annotations[pr.id] == nil {
                Task { await loadAnnotations(for: pr) }
            }
        }
    }

    private func loadAnnotations(for pr: PullRequest) async {
        guard let result = try? await client.fetchFailureAnnotations(for: pr) else { return }
        annotations[pr.id] = result
    }

    func ask(_ intent: MergeIntent, for pr: PullRequest) {
        confirmation = MergeConfirmation(pullRequestID: pr.id, intent: intent)
    }

    func perform(_ action: PullRequestAction, on pr: PullRequest) {
        guard busyID == nil else { return }
        busyID = pr.id
        confirmation = nil
        Task {
            do {
                try await client.perform(action, on: pr)
                errorMessage = nil
                busyID = nil
            } catch {
                errorMessage = error.localizedDescription
                busyID = nil
            }
            await refresh()
        }
    }

    func open(_ urlString: String?) {
        guard let url = browsableURL(urlString) else { return }
        NSWorkspace.shared.open(url)
    }
}
