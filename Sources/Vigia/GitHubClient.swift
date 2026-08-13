import Foundation

enum GitHubError: LocalizedError {
    case ghNotFound
    case notAuthenticated
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .ghNotFound:
            return "GitHub CLI (gh) não encontrado. Instale com: brew install gh"
        case .notAuthenticated:
            return "gh não está autenticado. Rode: gh auth login"
        case .commandFailed(let message):
            return message
        }
    }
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
            repository {
              nameWithOwner
              squashMergeAllowed
              mergeCommitAllowed
              rebaseMergeAllowed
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

    func fetchPullRequests() async throws -> [PullRequest] {
        let data = try await Self.run(["api", "graphql", "-f", "query=\(Self.searchQuery)"])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(SearchPayload.self, from: data)
        return payload.data.search.nodes.compactMap(\.?.pullRequest).sorted {
            $0.sortKey.0 != $1.sortKey.0 ? $0.sortKey.0 < $1.sortKey.0 : $0.sortKey.1 > $1.sortKey.1
        }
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

    func merge(_ pr: PullRequest, method: MergeMethod) async throws {
        _ = try await Self.run(["pr", "merge", pr.url, method.flag])
    }

    @discardableResult
    private static func run(_ arguments: [String]) async throws -> Data {
        guard let executable = locateGH() else { throw GitHubError.ghNotFound }

        return try await withCheckedThrowingContinuation { continuation in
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

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: GitHubError.commandFailed(error.localizedDescription))
                    return
                }

                let outputData = output.fileHandleForReading.readDataToEndOfFile()
                let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()

                guard process.terminationStatus == 0 else {
                    let message = String(decoding: errorData, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if message.localizedCaseInsensitiveContains("auth login")
                        || message.localizedCaseInsensitiveContains("not logged") {
                        continuation.resume(throwing: GitHubError.notAuthenticated)
                    } else {
                        continuation.resume(
                            throwing: GitHubError.commandFailed(message.isEmpty ? "Falha ao executar gh" : message)
                        )
                    }
                    return
                }

                continuation.resume(returning: outputData)
            }
        }
    }
}

private struct SearchPayload: Decodable {
    let data: Container

    struct Container: Decodable {
        let search: Search
    }

    struct Search: Decodable {
        let nodes: [Node?]
    }

    struct Node: Decodable {
        let pullRequest: PullRequest?

        private enum CodingKeys: String, CodingKey {
            case number, title, url, isDraft, updatedAt, baseRefName
            case mergeable, mergeStateStatus, reviewDecision, repository, commits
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
                allowedMerges: allowed.isEmpty ? [.squash] : allowed
            )
        }
    }

    struct Repository: Decodable {
        let nameWithOwner: String
        let squashMergeAllowed: Bool
        let mergeCommitAllowed: Bool
        let rebaseMergeAllowed: Bool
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

    struct Contexts: Decodable {
        let nodes: [ContextNode]
    }

    struct ContextNode: Decodable {
        let name: String?
        let annotations: AnnotationList?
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
