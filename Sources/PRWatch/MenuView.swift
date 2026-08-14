import AppKit
import SwiftUI

struct MenuView: View {
    @EnvironmentObject private var store: PullRequestStore
    @State private var chromeHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0

    private static let maxListHeight: CGFloat = 460

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                Divider()
            }
            .measuring(ChromeHeightKey.self)

            content

            VStack(spacing: 0) {
                Divider()
                footer
            }
            .measuring(ChromeHeightKey.self)
        }
        .frame(width: 440)
        .onPreferenceChange(ChromeHeightKey.self) { chromeHeight = $0 }
        .onPreferenceChange(ListHeightKey.self) { listHeight = $0 }
        .background(WindowSizeSync(desiredHeight: desiredHeight))
    }

    private var desiredHeight: CGFloat {
        guard chromeHeight > 0, listHeight > 0 else { return 0 }
        return chromeHeight + min(listHeight, Self.maxListHeight)
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("My Pull Requests")
                    .font(.system(size: 13, weight: .semibold))
                Text(summaryLine)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await store.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .rotationEffect(.degrees(store.isLoading ? 360 : 0))
                    .animation(
                        store.isLoading
                            ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                            : .default,
                        value: store.isLoading
                    )
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Refresh now")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var summaryLine: String {
        if store.pullRequests.isEmpty { return store.login.map { "@\($0)" } ?? "—" }
        var parts: [String] = []
        if store.failingCount > 0 { parts.append("\(store.failingCount) failing") }
        if store.pendingCount > 0 { parts.append("\(store.pendingCount) running") }
        if store.readyCount > 0 {
            parts.append(store.readyCount == 1 ? "1 ready to merge" : "\(store.readyCount) ready to merge")
        }
        if parts.isEmpty {
            return store.pullRequests.count == 1 ? "1 open" : "\(store.pullRequests.count) open"
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var content: some View {
        if let errorMessage = store.errorMessage, store.pullRequests.isEmpty {
            errorState(errorMessage).measuring(ListHeightKey.self)
        } else if store.pullRequests.isEmpty {
            emptyState.measuring(ListHeightKey.self)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.pullRequests) { pr in
                        PRRow(pr: pr)
                        if pr.id != store.pullRequests.last?.id {
                            Divider().padding(.leading, 38)
                        }
                    }
                }
                .measuring(ListHeightKey.self)
            }
            .frame(maxHeight: Self.maxListHeight, alignment: .top)
            .clipped()
        }
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: store.isLoading ? "ellipsis" : "tray")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
                .frame(height: 26)
            Text(store.isLoading ? "Loading…" : "No open pull requests")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 34)
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if let lastUpdated = store.lastUpdated {
                TimelineView(.periodic(from: lastUpdated, by: 1)) { context in
                    Text("Updated \(relativeAge(context.date.timeIntervalSince(lastUpdated)))")
                }
                .help("Last refresh at \(lastUpdated.formatted(date: .omitted, time: .standard))")
            } else {
                Text("—")
            }

            if store.errorMessage != nil, !store.pullRequests.isEmpty {
                Text("· refresh failed").foregroundStyle(.orange)
            }

            if store.notificationsUnavailable {
                Image(systemName: "bell.slash")
                    .help("Notifications are off. Move the app to ~/Applications and allow them in System Settings → Notifications.")
            }

            Spacer()

            Button("Open GitHub") {
                store.open("https://github.com/pulls")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Text("·").foregroundStyle(.tertiary)

            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

struct ChromeHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
    }
}

struct ListHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

extension View {
    func measuring<Key: PreferenceKey>(_ key: Key.Type) -> some View where Key.Value == CGFloat {
        background(
            GeometryReader { proxy in
                Color.clear.preference(key: key, value: proxy.size.height)
            }
        )
    }
}

struct PRRow: View {
    let pr: PullRequest
    @EnvironmentObject private var store: PullRequestStore
    @State private var isHovering = false

    private var isExpanded: Bool { store.expandedID == pr.id }
    private var confirmationIntent: MergeIntent? {
        store.confirmation.flatMap { $0.pullRequestID == pr.id ? $0.intent : nil }
    }
    private var isBusy: Bool { store.busyID == pr.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary
            if let intent = confirmationIntent { confirmStrip(intent) }
            if isExpanded { details }
        }
        .background(isHovering ? Color.primary.opacity(0.045) : .clear)
        .onHover { isHovering = $0 }
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: 10) {
            StateGlyph(health: pr.health, progress: pr.checkProgress)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(pr.repoName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(verbatim: "#\(pr.number)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 4)
                    Text(pr.updatedAt.relativeShort)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }

                Text(pr.title)
                    .font(.system(size: 12.5))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 5) {
                    checksBadge
                    if pr.autoMergeEnabled {
                        Badge(text: "auto-merge", tone: .blue)
                    } else if let reason = pr.blockReason {
                        Badge(text: reason, tone: pr.health == .failing ? .red : .neutral)
                    } else if let review = pr.reviewLabel {
                        Badge(text: review, tone: pr.reviewDecision == "APPROVED" ? .green : .neutral)
                    }
                    Spacer(minLength: 4)
                    actions
                }
                .padding(.top, 1)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .padding(.top, 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { store.toggleExpansion(pr) }
        .contextMenu {
            Button("View pull request") { store.open(pr.url) }
            Button("Copy link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url, forType: .string)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if isBusy {
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.7)
                .frame(height: 16)
        } else if confirmationIntent == nil {
            HStack(spacing: 5) {
                if pr.canUpdateBranch {
                    Button("Update") { store.perform(.updateBranch, on: pr) }
                        .controlSize(.small)
                        .font(.system(size: 11))
                        .help("Merge \(pr.baseRef) into this branch")
                }

                if pr.canMerge {
                    Button("Merge") { store.ask(.now, for: pr) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .font(.system(size: 11, weight: .semibold))
                } else if pr.canEnableAutoMerge {
                    Button("Auto-merge") { store.ask(.whenChecksPass, for: pr) }
                        .controlSize(.small)
                        .font(.system(size: 11))
                        .help("Merge automatically once required checks pass")
                }
            }
            .disabled(store.busyID != nil)
        }
    }

    private var checksBadge: some View {
        Group {
            if pr.checks.isEmpty {
                Badge(text: "no checks", tone: .neutral)
            } else if !pr.failingChecks.isEmpty {
                Badge(text: "\(pr.failingChecks.count) failing", tone: .red)
            } else if !pr.pendingChecks.isEmpty {
                Badge(text: "\(pr.pendingChecks.count) running", tone: .orange)
            } else {
                Badge(text: pr.passingCount == 1 ? "1 check passed" : "\(pr.passingCount) checks passed", tone: .green)
            }
        }
    }

    private func confirmStrip(_ intent: MergeIntent) -> some View {
        HStack(spacing: 8) {
            Image(systemName: intent == .now ? "arrow.triangle.merge" : "clock.arrow.circlepath")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(intent == .now ? "Merge into \(pr.baseRef)?" : "Auto-merge into \(pr.baseRef)?")
                .fixedSize()
                .font(.system(size: 11.5, weight: .medium))
            Spacer(minLength: 4)
            ForEach(pr.allowedMerges, id: \.self) { method in
                Button(method.label) {
                    store.perform(intent == .now ? .merge(method) : .enableAutoMerge(method), on: pr)
                }
                .controlSize(.small)
            }
            Button("Cancel") { store.confirmation = nil }
                .controlSize(.small)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .font(.system(size: 11))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.08))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            if pr.checks.isEmpty {
                Text("This pull request has no checks.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 38)
                    .padding(.vertical, 8)
            }

            ForEach(pr.checks.indices, id: \.self) { index in
                CheckRow(check: pr.checks[index], annotations: annotations(for: pr.checks[index]))
            }

            HStack(spacing: 10) {
                Button("View PR") { store.open(pr.url) }
                Button("View checks") { store.open(pr.url + "/checks") }
                if pr.autoMergeEnabled {
                    Button("Cancel auto-merge") { store.perform(.disableAutoMerge, on: pr) }
                        .disabled(store.busyID != nil)
                }
            }
            .controlSize(.small)
            .font(.system(size: 11))
            .padding(.horizontal, 38)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
        .background(Color.primary.opacity(0.03))
    }

    private func annotations(for check: Check) -> [Annotation] {
        (store.annotations[pr.id] ?? []).filter { $0.checkName == check.name }
    }
}

struct CheckRow: View {
    let check: Check
    let annotations: [Annotation]
    @EnvironmentObject private var store: PullRequestStore
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: check.state.symbol)
                    .font(.system(size: 10.5))
                    .foregroundStyle(check.state.color)
                    .frame(width: 12)

                Text(check.name)
                    .font(.system(size: 11.5))
                    .foregroundStyle(check.state.isFailure ? .primary : .secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if check.url != nil, isHovering {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(annotations.indices, id: \.self) { index in
                Text(annotations[index].message)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    .padding(.leading, 20)
            }
        }
        .padding(.horizontal, 14)
        .padding(.leading, 24)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture { store.open(check.url) }
        .help(check.url != nil ? "Open check log" : check.name)
    }
}

struct StateGlyph: View {
    let health: Health
    var progress: Double?

    @ViewBuilder
    var body: some View {
        if health == .pending, let progress {
            ZStack {
                Circle()
                    .stroke(Color.orange.opacity(0.28), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color.green, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 12, height: 12)
            .frame(width: 14)
            .help("\(Int(progress * 100))% of checks finished")
        } else {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 14)
        }
    }

    private var symbol: String {
        switch health {
        case .failing: return "xmark.octagon.fill"
        case .blocked: return "exclamationmark.circle.fill"
        case .pending: return "circle.dashed"
        case .ready: return "checkmark.circle.fill"
        case .draft: return "pencil.circle"
        }
    }

    private var color: Color {
        switch health {
        case .failing: return .red
        case .blocked: return .yellow
        case .pending: return .orange
        case .ready: return .green
        case .draft: return .secondary
        }
    }
}

struct Badge: View {
    enum Tone { case red, green, orange, blue, neutral }

    let text: String
    let tone: Tone

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(foreground.opacity(0.13), in: Capsule())
    }

    private var foreground: Color {
        switch tone {
        case .red: return .red
        case .green: return .green
        case .orange: return .orange
        case .blue: return .blue
        case .neutral: return .secondary
        }
    }
}

extension CheckState {
    var symbol: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .failure: return "xmark.circle.fill"
        case .pending: return "circle.dotted"
        case .neutral: return "minus.circle"
        case .skipped: return "arrow.turn.down.right"
        case .cancelled: return "slash.circle"
        }
    }

    var color: Color {
        switch self {
        case .success: return .green
        case .failure: return .red
        case .pending: return .orange
        case .neutral, .skipped, .cancelled: return .secondary
        }
    }
}

extension Date {
    var relativeShort: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.locale = Locale(identifier: "en_US")
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}
