import CrewKit
import SwiftUI

/// What the agent did: one line each while it works, folded into one line afterwards.
struct StepsView: View {
    let steps: [ChatMessage]
    @ObservedObject var chat: ChatModel
    /// The turn is still running.
    let isLive: Bool
    @Environment(\.theme) private var theme
    @ViewState private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isLive {
                Button { withAnimation(Motion.fold) { isOpen.toggle() } } label: {
                    HStack(spacing: 8) {
                        Icon(isOpen ? "chevron-down" : "chevron-right", 12)
                        Text("Worked through \(steps.count) steps").style(.small)
                    }
                    .foregroundStyle(theme.muted)
                    .zoomFrame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                }
                .buttonStyle(IconButton(width: 0, height: 32))
                .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
            }
            if isLive || isOpen { ForEach(steps) { StepRow(step: $0, state: state($0)) } }
        }
        .zoomPadding(.vertical, isLive ? 2 : 4)
    }

    private func state(_ step: ChatMessage) -> StepRow.State {
        if step.outcome == .refused { return .refused }
        if let call = step.toolCallID, chat.timeline.approvals.contains(where: { $0.toolCallID == call }) { return .waiting }
        return isLive && step.output == nil && step.id == steps.last?.id ? .running : .done
    }
}

private struct StepRow: View {
    enum State {
        case done, running, waiting, refused
        var icon: String {
            switch self {
            case .done: "circle-dot"
            case .running: "loader-circle"
            case .waiting: "lock"
            case .refused: "circle-slash"
            }
        }
        var word: LocalizedStringKey {
            switch self {
            case .done: "Done:"
            case .running: "Running:"
            case .waiting: "Waiting for approval:"
            case .refused: "Rejected:"
            }
        }
    }

    let step: ChatMessage
    let state: State
    @Environment(\.theme) private var theme
    @ViewState private var isOpen = false

    private var color: Color {
        switch state {
        case .done: theme.ok
        case .running: theme.accent
        case .waiting: theme.warn
        case .refused: theme.danger
        }
    }

    var body: some View {
        Button { withAnimation(Motion.fold) { isOpen.toggle() } } label: {
            HStack(spacing: 8) {
                if state == .running { SpinningIcon(name: state.icon, size: 12).foregroundStyle(color) } else { Icon(state.icon, 12).foregroundStyle(color) }
                Text(verbatim: step.text).style(.code).lineLimit(1).truncationMode(.tail).foregroundStyle(theme.muted)
            }
            .zoomFrame(maxWidth: .infinity, minHeight: 32.7, alignment: .leading)
        }
        .buttonStyle(IconButton(width: 0, height: 32.7))
        .accessibilityLabel(Text("\(Text(state.word)) \(Text(verbatim: step.text))" as LocalizedStringKey))
        .accessibilityHint(Text(verbatim: step.purpose ?? ""))
        if state == .running, let start = step.date {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("Running · \(ChatView.length(from: start, to: context.date))").style(.code).foregroundStyle(theme.muted).zoomPadding(.leading, 20)
            }
        }
        if isOpen {
            let parts = [step.input, step.output].compactMap { $0 }.filter { !$0.isEmpty }
            CodeBlock(name: step.purpose ?? step.text, code: parts.isEmpty ? step.text : parts.joined(separator: "\n\n"), limit: Size.outputLines)
                .zoomPadding(.bottom, 8)
        }
    }
}

/// A file the turn changed: a chip that opens in place. One column, never side by side.
struct FileChangeView: View {
    let change: FileChange
    @Environment(\.theme) private var theme
    @ViewState private var isOpen = false
    @ViewState private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { withAnimation(Motion.fold) { isOpen.toggle() } } label: {
                HStack(spacing: 6) {
                    Icon("file-diff", 12)
                    Text(verbatim: change.name).style(.code).lineLimit(1).truncationMode(.middle)
                    counts
                    Icon(isOpen ? "chevron-up" : "chevron-down", 12)
                }
                .foregroundStyle(theme.muted)
                .zoomPadding(.horizontal, 8)
                .zoomFrame(minHeight: 26)
                .background(theme.bgElevated, in: .rect(cornerRadius: Radius.small))
                .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(theme.border) }
                .zoomPadding(.vertical, 9)
                .contentShape(.rect)
            }
            .buttonStyle(IconButton(width: 0))
            .accessibilityLabel(Text("\(change.name), \(change.removed) lines removed, \(change.added) added"))
            .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
            if isOpen { opened }
        }
        .zoomPadding(.vertical, 3)
        .sheet(isPresented: $showsAll) { SheetPage(title: change.name, copy: whole) { DiffLines(lines: change.lines) }.themed(theme) }
    }

    private var counts: some View {
        HStack(spacing: 6) {
            Text(verbatim: "-\(change.removed)").foregroundStyle(theme.dangerText)
            Text(verbatim: "+\(change.added)").foregroundStyle(theme.diffAddText)
        }
        .style(.code)
    }

    private var whole: String {
        change.lines.map { ($0.kind == .added ? "+ " : $0.kind == .removed ? "- " : "  ") + $0.text }.joined(separator: "\n")
    }

    private var opened: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(verbatim: change.name).style(.code).foregroundStyle(theme.text).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                counts
                CopyButton(text: whole).zoomPadding(.trailing, -14)
            }
            .zoomPadding(.horizontal, 14)
            .zoomFrame(minHeight: Size.tap)
            .background(theme.bgAccent)
            theme.border.zoomFrame(height: 1)
            DiffLines(lines: Array(change.lines.prefix(Size.codeLines)))
            if change.lines.count > Size.codeLines { Button("Show all") { showsAll = true }.buttonStyle(CrewButton(.text)) }
        }
        .clipShape(.rect(cornerRadius: Radius.message))
        .overlay { RoundedRectangle(cornerRadius: Radius.message).strokeBorder(theme.border).allowsHitTesting(false) }
    }
}

struct DiffLines: View {
    let lines: [FileChange.Line]
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .footnote) private var number: CGFloat = 26
    /// Short lines are coloured up to the edge, long ones go on sideways.
    @ViewState private var width: CGFloat = 0

    var body: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    let color = line.kind == .added ? theme.diffAddText : line.kind == .removed ? theme.dangerText : theme.text
                    HStack(spacing: 10) {
                        Text(verbatim: "\(line.number)").foregroundStyle(line.kind == .same ? theme.muted : color).zoomFrame(width: number, alignment: .trailing)
                        Text(verbatim: line.kind == .added ? "+" : line.kind == .removed ? "-" : " ")
                        Text(verbatim: line.text.isEmpty ? " " : line.text).fixedSize()
                    }
                    .style(.code)
                    .foregroundStyle(color)
                    .zoomPadding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(line.kind == .added ? theme.diffAddBg : line.kind == .removed ? theme.diffDelBg : .clear)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("\(line.kind == .added ? Text("Added:") : line.kind == .removed ? Text("Removed:") : Text(verbatim: "")) \(Text(verbatim: line.text))" as LocalizedStringKey))
                }
            }
            .frame(minWidth: width, alignment: .leading)
            .fixedSize()
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
