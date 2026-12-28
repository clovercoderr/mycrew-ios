import CrewKit
import SwiftUI

private struct CardError: View {
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 6) {
            Icon("circle-alert", 14)
            Text("That didn't work. Try again.").style(.note)
        }
        .foregroundStyle(theme.text)
        .accessibilityElement(children: .combine)
    }
}

/// In place of the text field. Allows or rejects this one time: there is deliberately no lasting permission and no keyboard shortcut.
struct ApprovalCard: View {
    let request: ApprovalRequest
    let count: Int
    @ObservedObject var chat: ChatModel
    /// Who asks, when it is not the chat on screen.
    var worker: String?
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var size
    @AccessibilityFocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .footnote) private var line: CGFloat = 20
    @ViewState private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top
            if let worker { WorkerName(name: worker).padding(.top, 6) }
            VStack(alignment: .leading, spacing: 8) {
                kind
                // The whole command, always. If it does not fit, it scrolls and says so.
                ViewThatFits(in: .vertical) {
                    command
                    VStack(alignment: .leading, spacing: 0) {
                        ScrollView { command }
                        Button("Show all") { showsAll = true }.buttonStyle(CrewButton(.text)).padding(.leading, -16)
                    }
                }
                .frame(maxHeight: line * Size.commandLines + 16)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 22)
            .overlay(alignment: .leading) { theme.warn.opacity(0.7).frame(width: 2).padding(.leading, 6) }
            .padding(.top, 9)
            .padding(.bottom, 10)
            if chat.cardFailed { CardError().padding(.bottom, 8) }
            if size.isAccessibilitySize {
                VStack(spacing: 8) { allow; reject }
            } else {
                HStack(spacing: 8) { Spacer(minLength: 0); reject; allow }
            }
        }
        .padding(.top, 10)
        .padding([.horizontal, .bottom], 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .approvalGlass()
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(theme.warn.opacity(0.55)).allowsHitTesting(false) }
        .sheet(isPresented: $showsAll) { SheetPage(title: "", copy: request.command) { CodeLines(lines: request.command.components(separatedBy: "\n")) }.themed(theme) }
        .onAppear {
            isFocused = true
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private var top: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                PulsingDot(color: theme.pillText, size: 6)
                Text("Waiting for approval").style(.segment).foregroundStyle(theme.pillText)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 20)
            .background(theme.pillBg, in: .capsule)
            .fixedSize(horizontal: !size.isAccessibilitySize, vertical: false)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($isFocused)
            if let purpose = request.purpose, !size.isAccessibilitySize { Text(verbatim: purpose).style(.card).foregroundStyle(theme.text).lineLimit(1) }
            Spacer(minLength: 0)
            if count > 1 { Text("1 of \(count)").style(.note).foregroundStyle(theme.mutedOnGlass).fixedSize() }
        }
    }

    private var kind: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let purpose = request.purpose, size.isAccessibilitySize { Text(verbatim: purpose).style(.card).foregroundStyle(theme.text).lineLimit(2) }
            HStack(spacing: 6) {
                Icon("terminal", 11)
                Group { if request.isShell { Text("Shell command") } else { Text(verbatim: request.title) } }.style(.rowStatus).lineLimit(1)
            }
            .foregroundStyle(theme.text)
            .padding(.horizontal, 8)
            .frame(minHeight: 22)
            .background(theme.bgElevated, in: .rect(cornerRadius: Radius.small))
            .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(theme.border) }
        }
    }

    private var command: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if request.isShell { Text(verbatim: "command").style(.code).foregroundStyle(theme.codeKey).accessibilityHidden(true) }
            Text(verbatim: request.command)
                .style(.code)
                .foregroundStyle(theme.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("command")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(theme.bgElevated, in: .rect(cornerRadius: Radius.small))
        .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(theme.border) }
    }

    private var reject: some View {
        Button { chat.decide(.denyOnce, on: request) } label: {
            HStack(spacing: 6) {
                if chat.deciding != .denyOnce { Icon("ban", 14) }
                Text("Reject")
            }
        }
        .buttonStyle(CrewButton(.reject, isBusy: chat.deciding == .denyOnce))
        .disabled(chat.deciding != nil || !app.canAct)
        .accessibilityLabel("Reject")
    }

    private var allow: some View {
        Button("Allow once") { chat.decide(.allowOnce, on: request) }
            .buttonStyle(CrewButton(.main, isBusy: chat.deciding == .allowOnce))
            .disabled(chat.deciding != nil || !app.canAct)
    }
}

/// Above the text field: one question at a time, with the agent's options and an own answer.
struct QuestionView: View {
    let card: QuestionCard
    @ObservedObject var chat: ChatModel
    /// How tall the choices may get, so that the text field below stays above the keyboard.
    let room: CGFloat
    var worker: String?
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var size
    @ViewState private var needed: CGFloat = 1
    @ViewState private var index = 0
    @ViewState private var chosen: [Int: [String]] = [:]
    @ViewState private var typed: [Int: String] = [:]
    @FocusState private var isTyping: Bool

    private var question: QuestionCard.Question { card.questions[index] }
    private var isLast: Bool { index == card.questions.count - 1 }

    private func answer(_ index: Int) -> String {
        let own = (typed[index] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? (chosen[index] ?? []).joined(separator: ", ") : own
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Many options scroll, so the buttons below always stay in reach.
            ScrollView { choices.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { needed = $0 } }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(needed, room, Size.picture))
            if chat.cardFailed { CardError().padding(.horizontal, 16).padding(.bottom, 8) }
            theme.border.frame(height: 1)
            HStack(spacing: 8) {
                if index > 0 { Button { index -= 1 } label: { Icon("chevron-left", 16) }.buttonStyle(IconButton()).accessibilityLabel("Back") }
                Spacer(minLength: 0)
                Button("Dismiss") { chat.dismiss(card) }.buttonStyle(CrewButton(.quiet)).disabled(chat.isAnswering || !app.canAct)
                Button {
                    if isLast { chat.answer(card, card.questions.indices.map(answer)) } else { index += 1 }
                } label: {
                    HStack(spacing: 8) {
                        if isLast, !chat.isAnswering { Icon("message-square", 14) }
                        Text(isLast ? "Submit" : "Next")
                    }
                }
                .buttonStyle(CrewButton(.main, isBusy: chat.isAnswering))
                .disabled(answer(index).isEmpty || chat.isAnswering || !app.canAct)
                .accessibilityLabel(isLast ? "Submit" : "Next")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .questionGlass()
        .onAppear { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let worker { WorkerName(name: worker) }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if !question.header.isEmpty {
                    Text(verbatim: question.header).style(.badge).foregroundStyle(theme.badgeText).lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(theme.accentSubtle, in: .rect(cornerRadius: Radius.badge))
                }
                Text(verbatim: question.text).style(.card).foregroundStyle(theme.text).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if card.questions.count > 1 { Text("\(index + 1) of \(card.questions.count)").style(.note).foregroundStyle(theme.mutedOnGlass).fixedSize() }
            }
            .padding(.bottom, 6)
            if question.allowsSeveral { Text("Choose any").style(.note).foregroundStyle(theme.mutedOnGlass) }
            ForEach(question.options, id: \.label) { row($0) }
            TextField(text: Binding { typed[index] ?? "" } set: { text in
                typed[index] = text
                chat.typedAnswer = text
                if !text.isEmpty { chosen[index] = [] }
            }, prompt: Text("Or type a custom answer…").foregroundStyle(theme.muted), axis: .vertical) { Text("Or type a custom answer…") }
                .style(.card)
                .foregroundStyle(theme.text)
                .focused($isTyping)
                .padding(.horizontal, 12)
                .frame(minHeight: Size.tap)
                .background(theme.bg, in: .rect(cornerRadius: Radius.option))
                .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(isTyping ? theme.accent : theme.border) }
                .contentShape(.rect)
                .onTapGesture { isTyping = true }
                .padding(.top, 2)
                .accessibilityIdentifier("own-answer")
        }
        .padding(.top, 11)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private func row(_ option: QuestionCard.Option) -> some View {
        let isOn = chosen[index]?.contains(option.label) == true
        let words = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return Button { choose(option.label) } label: {
            words {
                Text(verbatim: option.label).style(.card).foregroundStyle(isOn ? theme.text : theme.muted)
                if !option.about.isEmpty { Text(verbatim: option.about).style(.note).foregroundStyle(theme.muted) }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading)
            .background(theme.bg, in: .rect(cornerRadius: Radius.option))
            .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(isOn ? theme.accent : theme.border) }
        }
        .buttonStyle(RowButton(radius: Radius.option))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func choose(_ label: String) {
        typed[index] = ""
        chat.typedAnswer = ""
        guard question.allowsSeveral else { chosen[index] = [label]; return }
        var now = chosen[index] ?? []
        if now.contains(label) { now.removeAll { $0 == label } } else { now.append(label) }
        // In the order they are offered, whatever the order of tapping.
        chosen[index] = question.options.map(\.label).filter(now.contains)
    }
}

private struct WorkerName: View {
    let name: String
    @Environment(\.theme) private var theme
    var body: some View { Text("From \(name)").style(.note).foregroundStyle(theme.mutedOnGlass).lineLimit(1) }
}

/// What a worker waits for, in the chat of its conductor or bot.
struct WorkerCard: View {
    let worker: ChatSummary
    @ObservedObject var chat: ChatModel
    let room: CGFloat
    @EnvironmentObject private var app: AppModel

    private var name: String { worker.title.isEmpty ? worker.agent : worker.title }

    var body: some View {
        Group {
            if let request = chat.timeline.approvals.first {
                ApprovalCard(request: request, count: chat.timeline.approvals.count, chat: chat, worker: name).id(request.id)
            } else if let card = app.questions.first(where: { $0.chatID == worker.id }) {
                QuestionView(card: card, chat: chat, room: room, worker: name).id(card.id)
            } else if worker.needsMac || chat.loadFailed {
                Notice(text: Text("\(name): Answer this one on your Mac"))
            } else { Color.clear.frame(height: 0) }
        }
        .task { chat.reload() }
    }
}

/// One line where a card or the text field would be.
struct Notice: View {
    let text: Text
    @Environment(\.theme) private var theme

    var body: some View {
        text.style(.card).foregroundStyle(theme.text)
            .padding(.horizontal, 16).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).glass(.rect(cornerRadius: Radius.signIn))
    }
}

/// Either sign-in can run out while a chat is open. The chat and the draft stay.
struct SignInCard: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var size

    private var isDomain: Bool { app.trouble == .domain }

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Icon("key-round", 15).foregroundStyle(theme.accent)
            VStack(alignment: .leading, spacing: 0) {
                Text("Sign in again").style(.card).foregroundStyle(theme.textStrong).accessibilityAddTraits(.isHeader)
                Group {
                    if isDomain { Text("Your sign-in to \(app.account?.host ?? "") has ended. Your chat and draft stay here.") } else {
                        Text("Your Kiro Crew sign-in has ended. Your chat and draft stay here.")
                    }
                }
                .style(.note).foregroundStyle(theme.mutedOnGlass)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(isDomain ? "Sign in" : "Scan code") { app.signIn = isDomain ? .domain : .kiroCrew }.buttonStyle(CrewButton(.main))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .glass(.rect(cornerRadius: Radius.signIn))
    }
}
