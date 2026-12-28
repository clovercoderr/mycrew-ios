import CrewKit
import SwiftUI

/// Kiro Crew's order: one list, the newest activity first.
struct SessionsList: View {
    let search: String
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    private var rows: [ChatSummary] {
        let all = app.sessions.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return search.isEmpty ? all : all.filter { app.isFound($0.id) || [$0.title, $0.lastMessage, $0.agent].contains { $0.localizedStandardContains(search) } }
    }

    var body: some View {
        let rows = rows, selected = app.openChat
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    Button { app.show(.session(row.id)) } label: { SessionRow(row: row, isSelected: row.id == selected, isUnread: app.isUnread(row)) }
                        .buttonStyle(RowButton(isSelected: row.id == selected))
                        .accessibilityAddTraits(row.id == selected ? .isSelected : [])
                        .overlay(alignment: .bottom) {
                            if index + 1 < rows.count, row.id != selected, rows[index + 1].id != selected {
                                theme.border.zoomFrame(height: 1).zoomPadding(.leading, 14).zoomPadding(.trailing, 12)
                            }
                        }
                }
            }
            .zoomPadding(.horizontal, 8)
            .zoomPadding(.bottom, 12)
        }
        .overlay { if rows.isEmpty { empty } }
        .refreshable { await app.refresh() }
    }

    @ViewBuilder private var empty: some View {
        if !search.isEmpty { Hint(title: "Nothing found") } else if app.hasLoaded {
            Hint(title: "No sessions yet", text: "Tap New and describe a task. Your Mac gets started.")
        } else if app.listFailed || !app.outdated.isEmpty {
            Hint(title: "Sessions couldn't be loaded", action: "Try again") { Task { await app.refresh() } }
        } else if app.trouble == nil { LoadingRows() }
    }
}

private struct SessionRow: View {
    let row: ChatSummary
    let isSelected: Bool
    let isUnread: Bool
    @Environment(\.theme) private var theme
    @Environment(\.isTight) private var isTight

    private var quiet: Color { isSelected ? theme.mutedOnSelected : theme.muted }
    private var last: String { row.lastMessage.firstPlainLine }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: row.agent).style(.rowName).foregroundStyle(quiet)
                Spacer(minLength: 0)
                if let date = row.date { ShortDate(date: date).style(.rowTime).foregroundStyle(quiet).fixedSize() }
            }
            HStack(spacing: 6) {
                if row.state == .running { PulsingDot(color: theme.accent, size: 7) }
                row.shownTitle.style(.rowTitle).foregroundStyle(theme.isDark ? theme.textStrong : theme.text)
            }
            status
        }
        .lineLimit(isTight ? 2 : 1)
        .zoomPadding(.leading, 14).zoomPadding(.trailing, 12)
        .zoomFrame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    private var spoken: String {
        [row.title.isEmpty ? String(localized: "New session") : row.title, row.agent, word, last].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var word: String {
        guard asking + helping > 0 else { return ownWord }
        return [asking > 0 ? String(localized: "\(asking) needs you") : "", helping > 0 ? String(localized: "\(helping) working") : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var ownWord: String {
        switch row.state {
        case .waiting where row.needsApproval: String(localized: "Needs approval")
        case .waiting where row.needsAnswer: String(localized: "Needs your answer")
        case .waiting: String(localized: "Answer this one on your Mac")
        case .running: String(localized: "Thinking…")
        case .failed: String(localized: "Failed")
        case .done: isUnread ? String(localized: "unread") : ""
        }
    }

    private var asking: Int { row.asking ?? 0 }
    private var helping: Int { row.helping ?? 0 }

    @ViewBuilder private var status: some View {
        // Its workers are not in the list, so their main chat speaks for them.
        if asking + helping > 0 {
            HStack(spacing: 10) {
                if asking > 0 { part(Text("\(asking) needs you"), theme.warnText) { Icon("hand", 12) } }
                if helping > 0 { part(Text("\(helping) working"), asking > 0 ? quiet : isSelected ? theme.badgeText : theme.accentText) { SpinningIcon(name: "loader", size: 12) } }
            }
        } else { ownStatus }
    }

    private func part(_ text: Text, _ color: Color, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 4) {
            icon()
            text.style(.rowStatus)
        }
        .foregroundStyle(color)
    }

    @ViewBuilder private var ownStatus: some View {
        switch row.state {
        case .waiting where row.needsAnswer && !row.needsApproval: mark("message-circle-question-mark", theme.infoText)
        case .waiting: mark("shield-alert", theme.warnText, more: row.needsApproval ? last : "")
        case .running:
            HStack(spacing: 6) {
                SpinningIcon(name: "loader", size: 12)
                Text(verbatim: ownWord).style(.rowStatus)
            }
            .foregroundStyle(isSelected ? theme.badgeText : theme.accentText)
        case .failed: mark("circle-alert", theme.dangerText)
        case .done:
            HStack(spacing: 6) {
                if isUnread { Circle().fill(theme.ok).zoomFrame(width: 8, height: 8) }
                Text(verbatim: last).style(.row).foregroundStyle(quiet)
            }
        }
    }

    private func mark(_ icon: String, _ color: Color, more: String = "") -> some View {
        HStack(spacing: 6) {
            Icon(icon, 11).foregroundStyle(color)
            Text("\(Text(verbatim: ownWord).foregroundStyle(color))\(Text(verbatim: more.isEmpty ? "" : " · " + more).foregroundStyle(quiet))" as LocalizedStringKey).style(.rowStatus)
        }
    }
}

extension ChatSummary {
    var shownTitle: Text { title.isEmpty ? Text("New session") : Text(verbatim: title) }
}

/// Some rows without words, after a moment.
struct LoadingRows: View {
    var height: CGFloat = 64
    var count = 6
    @Environment(\.theme) private var theme
    @ViewState private var isShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<count, id: \.self) { row in
                VStack(alignment: .leading, spacing: 8) {
                    Capsule().zoomFrame(width: 120 + CGFloat(row * 37 % 60), height: 9)
                    Capsule().zoomFrame(width: 170, height: 7).opacity(0.6)
                }
                .foregroundStyle(theme.bgHover)
                .zoomFrame(height: height)
            }
            Spacer(minLength: 0)
        }
        .zoomPadding(.horizontal, 22)
        .zoomFrame(maxWidth: .infinity, alignment: .leading)
        .opacity(isShown ? 1 : 0)
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            isShown = true
        }
        .accessibilityElement()
        .accessibilityLabel("Loading")
    }
}
