import AppKit
import SwiftUI

@MainActor
final class PullRequestStore: ObservableObject {
    @Published private(set) var pullRequests: [PullRequest] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var annotations: [String: [Annotation]] = [:]
    @Published private(set) var mergingID: String?
    @Published var expandedID: String?
    @Published var confirmingID: String?

    private let client = GitHubClient()
    private var pollingTask: Task<Void, Never>?

    init() {
        startPolling()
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
        pullRequests.contains { $0.health == .pending } ? 25 : 90
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let fetched = try await client.fetchPullRequests()
            pullRequests = fetched
            errorMessage = nil
            lastUpdated = Date()
            annotations = annotations.filter { key, _ in fetched.contains { $0.id == key } }
            if let expandedID, let pr = fetched.first(where: { $0.id == expandedID }), !pr.failingChecks.isEmpty {
                await loadAnnotations(for: pr)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleExpansion(_ pr: PullRequest) {
        if expandedID == pr.id {
            expandedID = nil
        } else {
            expandedID = pr.id
            confirmingID = nil
            if !pr.failingChecks.isEmpty, annotations[pr.id] == nil {
                Task { await loadAnnotations(for: pr) }
            }
        }
    }

    private func loadAnnotations(for pr: PullRequest) async {
        guard let result = try? await client.fetchFailureAnnotations(for: pr) else { return }
        annotations[pr.id] = result
    }

    func merge(_ pr: PullRequest, method: MergeMethod) {
        guard mergingID == nil else { return }
        mergingID = pr.id
        confirmingID = nil
        Task {
            do {
                try await client.merge(pr, method: method)
                mergingID = nil
                await refresh()
            } catch {
                errorMessage = error.localizedDescription
                mergingID = nil
            }
        }
    }

    func open(_ urlString: String?) {
        guard let urlString, let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }
}
