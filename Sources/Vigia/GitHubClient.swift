import Foundation

enum GitHubError: LocalizedError {
    case ghNotFound
    case notAuthenticated
    case timedOut
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .ghNotFound:
            return "GitHub CLI (gh) não encontrado. Instale com: brew install gh"
        case .notAuthenticated:
            return "gh não está autenticado. Rode: gh auth login"
        case .timedOut:
            return "O gh não respondeu a tempo."
        case .commandFailed(let message):
            return message
        }
    }
}

struct Snapshot: Sendable {
    let login: String?
    let pullRequests: [PullRequest]
}

struct GitHubClient: Sendable {
    private static let searchQuery = """
    query {
      viewer { login }
      search(query: "is:pr is:open author:@me archived:false", type: ISSUE, first: 50) {
        nodes {
          ... on PullRequest {
            number
            title
            url
            isDraft
            updatedAt
            baseRefName
            mergeable
            mergeStateStatus
            reviewDecision
            autoMergeRequest { enabledAt }
            repository {
              nameWithOwner
              squashMergeAllowed
              mergeCommitAllowed
              rebaseMergeAllowed
              autoMergeAllowed
            }
            commits(last: 1) {
              nodes {
                commit {
                  statusCheckRollup {
                    contexts(first: 100) {
                      nodes {
                        ... on CheckRun { name conclusion status detailsUrl }
                        ... on StatusContext { context state targetUrl }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
    """

    private static func annotationsQuery(owner: String, name: String, number: Int) -> String {
        """
        query {
          repository(owner: "\(owner)", name: "\(name)") {
            pullRequest(number: \(number)) {
              commits(last: 1) {
                nodes {
                  commit {
                    statusCheckRollup {
                      contexts(first: 100) {
                        nodes {
                          ... on CheckRun {
                            name
                            conclusion
                            annotations(first: 20) {
                              nodes { title message path annotationLevel }
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
        """
    }

    static func locateGH() -> String? {
        let candidates = [
            "/opt/homebrew/bin/gh",
            "/usr/local/bin/gh",
            "/usr/bin/gh",
            NSHomeDirectory() + "/bin/gh",
            NSHomeDirectory() + "/Library/pnpm/bin/gh",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func fetchSnapshot() async throws -> Snapshot {
        let data = try await Self.run(["api", "graphql", "-f", "query=\(Self.searchQuery)"])
        return try Self.decodeSnapshot(from: data)
    }

    static func decodeSnapshot(from data: Data) throws -> Snapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(SearchPayload.self, from: data)
        let sorted = payload.data.search.nodes.compactMap(\.?.pullRequest).sorted {
            $0.sortKey.0 != $1.sortKey.0 ? $0.sortKey.0 < $1.sortKey.0 : $0.sortKey.1 > $1.sortKey.1
        }
        return Snapshot(login: payload.data.viewer?.login, pullRequests: sorted)
    }

    func fetchFailureAnnotations(for pr: PullRequest) async throws -> [Annotation] {
        let parts = pr.repo.split(separator: "/")
        guard parts.count == 2 else { return [] }
        let query = Self.annotationsQuery(owner: String(parts[0]), name: String(parts[1]), number: pr.number)
        let data = try await Self.run(["api", "graphql", "-f", "query=\(query)"])
        let payload = try JSONDecoder().decode(AnnotationsPayload.self, from: data)
        let contexts = payload.data.repository?.pullRequest?.commits.nodes.first?.commit.statusCheckRollup?.contexts.nodes ?? []
        return contexts.flatMap { context -> [Annotation] in
            guard let name = context.name else { return [] }
            return (context.annotations?.nodes ?? [])
                .filter { $0.annotationLevel == "FAILURE" }
                .map {
                    Annotation(
                        checkName: name,
                        title: $0.title ?? "",
                        message: $0.message ?? "",
                        path: $0.path ?? ""
                    )
                }
        }
    }

    func perform(_ action: PullRequestAction, on pr: PullRequest) async throws {
        _ = try await Self.run(Self.arguments(for: action, on: pr), timeout: 90)
    }

    static func arguments(for action: PullRequestAction, on pr: PullRequest) -> [String] {
        switch action {
        case .merge(let method):
            return ["pr", "merge", pr.url, method.flag]
        case .enableAutoMerge(let method):
            return ["pr", "merge", pr.url, method.flag, "--auto"]
        case .disableAutoMerge:
            return ["pr", "merge", pr.url, "--disable-auto"]
        case .updateBranch:
            return ["pr", "update-branch", pr.url]
        }
    }

    @discardableResult
    private static func run(_ arguments: [String], timeout: TimeInterval = 30) async throws -> Data {
        guard let executable = locateGH() else { throw GitHubError.ghNotFound }
        return try await execute(executable, arguments, timeout: timeout)
    }

    static func execute(_ executable: String, _ arguments: [String], timeout: TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                var environment = ProcessInfo.processInfo.environment
                environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
                environment["GH_PAGER"] = "cat"
                environment["NO_COLOR"] = "1"
                process.environment = environment

                let output = Pipe()
                let errorPipe = Pipe()
                process.standardOutput = output
                process.standardError = errorPipe
                process.standardInput = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: GitHubError.commandFailed(error.localizedDescription))
                    return
                }

                var outputData = Data()
                var errorData = Data()
                let drained = DispatchGroup()

                drained.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    outputData = output.fileHandleForReading.readDataToEndOfFile()
                    drained.leave()
                }

                drained.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                    drained.leave()
                }

                guard drained.wait(timeout: .now() + timeout) == .success else {
                    process.terminate()
                    if drained.wait(timeout: .now() + 3) == .timedOut {
                        kill(process.processIdentifier, SIGKILL)
                        _ = drained.wait(timeout: .now() + 2)
                    }
                    continuation.resume(throwing: GitHubError.timedOut)
                    return
                }

                process.waitUntilExit()

                guard process.terminationStatus == 0 else {
                    let message = String(decoding: errorData, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: classify(message))
                    return
                }

                continuation.resume(returning: outputData)
            }
        }
    }

    static func classify(_ message: String) -> GitHubError {
        if message.localizedCaseInsensitiveContains("auth login")
            || message.localizedCaseInsensitiveContains("not logged") {
            return .notAuthenticated
        }
        return .commandFailed(message.isEmpty ? "Falha ao executar gh" : message)
    }
}

struct SearchPayload: Decodable {
    let data: Container

    struct Container: Decodable {
        let viewer: Viewer?
        let search: Search
    }

    struct Viewer: Decodable {
        let login: String
    }

    struct Search: Decodable {
        let nodes: [Node?]
    }

    struct Node: Decodable {
        let pullRequest: PullRequest?

        private enum CodingKeys: String, CodingKey {
            case number, title, url, isDraft, updatedAt, baseRefName
            case mergeable, mergeStateStatus, reviewDecision, repository, commits, autoMergeRequest
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            guard let number = try container.decodeIfPresent(Int.self, forKey: .number),
                  let repository = try container.decodeIfPresent(Repository.self, forKey: .repository) else {
                pullRequest = nil
                return
            }

            let commits = try container.decodeIfPresent(Commits.self, forKey: .commits)
            let contexts = commits?.nodes.first?.commit.statusCheckRollup?.contexts.nodes ?? []

            var allowed: [MergeMethod] = []
            if repository.squashMergeAllowed { allowed.append(.squash) }
            if repository.mergeCommitAllowed { allowed.append(.merge) }
            if repository.rebaseMergeAllowed { allowed.append(.rebase) }

            pullRequest = PullRequest(
                repo: repository.nameWithOwner,
                number: number,
                title: try container.decodeIfPresent(String.self, forKey: .title) ?? "",
                url: try container.decodeIfPresent(String.self, forKey: .url) ?? "",
                isDraft: try container.decodeIfPresent(Bool.self, forKey: .isDraft) ?? false,
                updatedAt: try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast,
                baseRef: try container.decodeIfPresent(String.self, forKey: .baseRefName) ?? "main",
                mergeable: try container.decodeIfPresent(String.self, forKey: .mergeable) ?? "UNKNOWN",
                mergeStateStatus: try container.decodeIfPresent(String.self, forKey: .mergeStateStatus) ?? "UNKNOWN",
                reviewDecision: try container.decodeIfPresent(String.self, forKey: .reviewDecision),
                checks: contexts.compactMap(\.check),
                allowedMerges: allowed.isEmpty ? [.squash] : allowed,
                autoMergeAllowed: repository.autoMergeAllowed ?? false,
                autoMergeEnabled: try container.decodeIfPresent(AutoMergeRequest.self, forKey: .autoMergeRequest) != nil
            )
        }
    }

    struct AutoMergeRequest: Decodable {
        let enabledAt: String?
    }

    struct Repository: Decodable {
        let nameWithOwner: String
        let squashMergeAllowed: Bool
        let mergeCommitAllowed: Bool
        let rebaseMergeAllowed: Bool
        let autoMergeAllowed: Bool?
    }

    struct Commits: Decodable {
        let nodes: [CommitNode]
    }

    struct CommitNode: Decodable {
        let commit: Commit
    }

    struct Commit: Decodable {
        let statusCheckRollup: Rollup?
    }

    struct Rollup: Decodable {
        let contexts: Contexts
    }

    struct Contexts: Decodable {
        let nodes: [ContextNode]
    }

    struct ContextNode: Decodable {
        let check: Check?

        private enum CodingKeys: String, CodingKey {
            case name, conclusion, status, detailsUrl
            case context, state, targetUrl
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let name = try container.decodeIfPresent(String.self, forKey: .name) {
                check = Check(
                    name: name,
                    state: CheckState(
                        runStatus: try container.decodeIfPresent(String.self, forKey: .status) ?? "",
                        conclusion: try container.decodeIfPresent(String.self, forKey: .conclusion)
                    ),
                    url: try container.decodeIfPresent(String.self, forKey: .detailsUrl)
                )
            } else if let context = try container.decodeIfPresent(String.self, forKey: .context) {
                check = Check(
                    name: context,
                    state: CheckState(statusContext: try container.decodeIfPresent(String.self, forKey: .state) ?? ""),
                    url: try container.decodeIfPresent(String.self, forKey: .targetUrl)
                )
            } else {
                check = nil
            }
        }
    }
}

private struct AnnotationsPayload: Decodable {
    let data: Container

    struct Container: Decodable {
        let repository: Repository?
    }

    struct Repository: Decodable {
        let pullRequest: PullRequestNode?
    }

    struct PullRequestNode: Decodable {
        let commits: Commits
    }

    struct Commits: Decodable {
        let nodes: [CommitNode]
    }

    struct CommitNode: Decodable {
        let commit: Commit
    }

    struct Commit: Decodable {
        let statusCheckRollup: Rollup?
    }

    struct Rollup: Decodable {
        let contexts: Contexts
    }

    struct ContextNode: Decodable {
        let name: String?
        let annotations: AnnotationList?
    }

    struct Contexts: Decodable {
        let nodes: [ContextNode]
    }

    struct AnnotationList: Decodable {
        let nodes: [AnnotationNode]
    }

    struct AnnotationNode: Decodable {
        let title: String?
        let message: String?
        let path: String?
        let annotationLevel: String?
    }
}
