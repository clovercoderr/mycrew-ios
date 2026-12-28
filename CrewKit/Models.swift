import Foundation

public struct ChatSummary: Identifiable, Codable, Sendable, Hashable {
    public enum State: Sendable, Equatable { case waiting, running, done, failed }

    public let id: String
    public var title: String
    public var isRunning: Bool
    public var isStopping: Bool
    public var needsApproval: Bool
    public var needsAnswer: Bool
    /// Something in this chat can only be answered on the Mac.
    public var needsMac: Bool
    public var failed: Bool
    public var lastMessage: String
    public var date: Date?
    /// Who works on it, as the server names them.
    public var agent: String
    /// The newest thing to look at. What was seen is this device's own business.
    public var unread: Date?
    /// Answers the agent offered at the end of its last reply.
    public var options: [String]
    /// The folder on the Mac it works in. Short file names in replies start there.
    public var project: String?
    /// The conductor's chat, or the bot's, that opened this one and shows what it does.
    /// These four are optional so that a list kept by an older version can still be read.
    public var conductor: String?, bot: String?
    var listsWorkers: Bool?, isHidden: Bool?
    /// Its last turn ended without a reply.
    var isInterrupted: Bool?
    /// How many of its workers wait for the person, and how many are at it. Filled in by `withWorkers`.
    public internal(set) var asking: Int?, helping: Int?

    init?(_ json: JSON) {
        typealias Field = Contract.Chat
        typealias Owner = Contract.Owner
        guard let key = json[Field.key].text else { return nil }
        id = key
        title = json[Field.title].text ?? ""
        isRunning = json[Field.running].flag
        isStopping = json[Field.stopping].flag
        needsApproval = json[Field.pendingApproval].flag
        needsAnswer = json[Field.needsInput].flag
        needsMac = json[Field.needsFullChat].flag
        failed = json[Field.unreadFailed].flag
        lastMessage = json[Field.lastMessage].text ?? ""
        date = json[Field.lastTurn].date ?? json[Field.lastActivity].date ?? json[Field.created].date
        agent = json[Field.agent].text ?? json[Field.worker].text ?? ""
        unread = json[Field.unread].date
        project = json[Field.project].text
        options = (json[Field.options].array ?? []).compactMap { $0.text ?? $0[Contract.Question.label].text }
        (conductor, bot) = (json[Owner.conductor].text, json[Owner.bot].text)
        (listsWorkers, isHidden) = (json[Owner.listsWorkers].flag, json[Owner.isHidden].flag)
        isInterrupted = json[Field.interrupted].flag
    }

    public var owner: String? { conductor ?? bot }

    /// The lasting chat of a bot. It belongs to the bot, not to the list of sessions.
    public var isBotChat: Bool { id.hasPrefix("member-") }

    public var state: State {
        if needsApproval || needsAnswer || needsMac { return .waiting }
        if isRunning { return .running }
        return failed ? .failed : .done
    }
}

public struct Bot: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public var name: String
    public var about: String
    public var isRunning: Bool
    public var lastMessage: String
    public var lastActive: Date?
    /// The bot's one lasting chat, once it exists.
    public var chatID: String?
    /// The name its face is drawn from and its picture is kept under.
    public var agent: String?
    public var face: Face?

    public enum Face: Codable, Sendable, Hashable {
        case ghost(Ghost)
        case pose(String, color: String)
        case picture(version: Int)
    }

    /// The parts of a ghost face, by Kiro Crew's own names.
    public struct Ghost: Codable, Sendable, Hashable {
        public var eyes, brows, mouth, accessory, prop: String
        public var blush, flip: Bool
        public var tile: String

        public init(eyes: String, brows: String, mouth: String, accessory: String, prop: String, blush: Bool, flip: Bool, tile: String) {
            (self.eyes, self.brows, self.mouth, self.accessory, self.prop) = (eyes, brows, mouth, accessory, prop)
            (self.blush, self.flip, self.tile) = (blush, flip, tile)
        }
    }

    init?(_ json: JSON) {
        typealias Field = Contract.Bot
        guard let slug = json[Field.slug].text else { return nil }
        id = slug
        name = json[Field.displayName].text ?? json[Field.name].text ?? slug
        about = json[Field.description].text ?? ""
        isRunning = json[Field.running].flag
        lastMessage = json[Field.lastMessage].text ?? ""
        lastActive = json[Field.lastActive].date
        chatID = json[Field.slotKey].text
        agent = json[Field.name].text
        face = Face(json[Field.avatar])
    }
}

extension Bot.Face {
    /// nil is the ghost that belongs to the bot's name. An appearance pack is drawn as that ghost too.
    init?(_ json: JSON) {
        typealias Field = Contract.Face
        switch json[Field.kind].text {
        case Field.ghost.rawValue:
            let traits = json[Field.traits]
            guard traits[Field.eyes].text != nil else { return nil }
            func name(_ field: Field) -> String { traits[field].text ?? "" }
            self = .ghost(Bot.Ghost(eyes: name(.eyes), brows: name(.brows), mouth: name(.mouth), accessory: name(.accessory), prop: name(.prop),
                                    blush: traits[Field.blush].flag, flip: traits[Field.flip].flag, tile: name(.tile)))
        case Field.icon.rawValue: self = .pose(json[Field.pose].text ?? "", color: json[Field.bg].text ?? "")
        case Field.image.rawValue: self = .picture(version: json[Field.v].int ?? 0)
        default: return nil
        }
    }
}

/// A file on the Mac that a message carries.
public struct Attachment: Codable, Sendable, Hashable, Identifiable {
    public var id: String { path }
    public let path: String
    public let name: String

    public init(path: String, name: String) { (self.path, self.name) = (path, name) }
    init(path: String) {
        // The upload route puts 32 hex digits and "_" before the name.
        let file = (path as NSString).lastPathComponent
        self.init(path: path, name: file.replacing(/^[0-9a-f]{32}_/, with: ""))
    }

    public var isImage: Bool { ["png", "jpg", "jpeg", "gif", "webp", "bmp"].contains((path as NSString).pathExtension.lowercased()) }

    /// Message text as the server's own page writes it: images as Markdown, other files as numbered marks.
    static func compose(_ text: String, _ attachments: [Attachment]) -> (text: String, files: [String]) {
        let files = attachments.filter { !$0.isImage }
        let marks = attachments.filter(\.isImage).map { "![\($0.name)](\($0.path))" }
            + files.enumerated().map { "[attached_file \($0 + 1)] \($1.path)" }
        return (([text] + marks).filter { !$0.isEmpty }.joined(separator: "\n"), files.map(\.path))
    }

    /// The opposite: what a person wrote, and what came with it.
    /// In a reply the pictures stay in the text, at their place.
    static func split(_ content: String, keepsPictures: Bool = false) -> (text: String, attachments: [Attachment]) {
        var found: [Attachment] = []
        let mark = /!\[([^\]\n]*)\]\((\/[^)\n]+)\)|\[attached_file \d+\] (\S+)/
        let text = content.replacing(mark) { match in
            if keepsPictures, match.output.2 != nil { return String(match.output.0) }
            found.append(match.output.2.map { Attachment(path: String($0), name: String(match.output.1 ?? "")) }
                ?? Attachment(path: String(match.output.3 ?? "")))
            return ""
        }
        return found.isEmpty ? (content, []) : (text.trimmed, found)
    }
}

public struct ApprovalRequest: Sendable, Equatable, Identifiable {
    public var id: String { requestID }
    let requestID: String
    /// The transcript row, which the server checks so an old card cannot answer a new request.
    let rowID: String
    /// The agent's own words, or nil. Never made up here.
    public let purpose: String?
    public let command: String
    public let isShell: Bool
    /// The tool in the server's words.
    public let title: String
    public let toolCallID: String?
    public internal(set) var isResolved: Bool

    init?(_ card: JSON, title: String, rowID: String) {
        typealias Field = Contract.Approval
        guard let requestID = card[Field.requestID].text else { return nil }
        self.requestID = requestID
        self.rowID = rowID
        purpose = card[Field.purpose].text
        isShell = card[Field.isShell].flag
        self.title = card[Field.title].text ?? title
        toolCallID = card[Field.callID].text
        let input = card[Field.input].readable
        command = card[Field.fullCommand].text ?? JSON(text: input)["command"].text
            ?? (input.isEmpty ? card[Field.title].text ?? title : input)
        isResolved = !card[Field.resolved].isNull
    }
}

/// Another message, quoted at the top of this one.
public struct Quote: Sendable, Equatable {
    public let isOwn: Bool
    public let text: String
    /// The quoted message, or "" when the sender did not say.
    public let messageID: String
    public let date: Date?
    public let author: String

    public init(_ message: ChatMessage, author: String) {
        (isOwn, messageID, date, self.author) = (message.role == .user, message.id, message.date, author)
        text = Self.shorten(message.plainText)
    }

    init?(_ json: JSON) {
        guard let text = json[Contract.Quoted.text].text, let role = json[Contract.Quoted.role].text else { return nil }
        (self.text, isOwn) = (text, role == "user")
        (messageID, date, author) = (json["mid"].text ?? "", json["ts"].date, json["author"].text ?? "")
    }

    static func shorten(_ text: String) -> String {
        guard text.count > 1500 else { return text }
        let head = text.prefix(1500)
        let late = head.index(head.startIndex, offsetBy: 900)
        return head[..<(head[late...].lastIndex { $0.isWhitespace } ?? head.endIndex)] + "…"
    }

    /// Exactly the lines the server and the web page look for; anything else would show as raw text there.
    var block: String {
        (text.components(separatedBy: "\n") + ["— quoting an earlier message from the \(isOwn ? "user" : "assistant")"]).map { "> " + $0 }.joined(separator: "\n")
    }

    var json: JSON {
        var fields: [String: JSON] = ["role": .string(isOwn ? "user" : "assistant"), "text": .string(text), "author": .string(author)]
        if !messageID.isEmpty { fields["mid"] = .string(messageID) }
        if let date { fields["ts"] = .string(date.ISO8601Format()) }
        return .object(fields)
    }
}

/// A file as it was before and after a turn.
public struct FileChange: Sendable, Equatable, Identifiable {
    public struct Line: Sendable, Equatable {
        public enum Kind: Sendable { case same, added, removed }
        public let kind: Kind, number: Int, text: String
    }

    public var id: String { path }
    public let path: String
    public let lines: [Line]
    public var name: String { (path as NSString).lastPathComponent }
    public var added: Int { lines.count { $0.kind == .added } }
    public var removed: Int { lines.count { $0.kind == .removed } }

    init?(_ json: JSON) {
        guard let path = json[Contract.FileChange.path].text else { return nil }
        self.path = path
        lines = Self.compare(json[Contract.FileChange.before].string ?? "", json[Contract.FileChange.after].string ?? "")
    }

    /// Changed lines with two lines around them.
    static func compare(_ before: String, _ after: String) -> [Line] {
        let old = before.isEmpty ? [] : before.components(separatedBy: "\n"), new = after.isEmpty ? [] : after.components(separatedBy: "\n")
        // shortcut: very long files show no lines, compare them on the Mac
        guard old.count + new.count < 8000 else { return [] }
        let changes = new.difference(from: old)
        let removed = Set(changes.removals.map { if case .remove(let at, _, _) = $0 { at } else { -1 } })
        let added = Set(changes.insertions.map { if case .insert(let at, _, _) = $0 { at } else { -1 } })
        var all: [Line] = []
        var (i, j) = (0, 0)
        while i < old.count || j < new.count {
            if i < old.count, removed.contains(i) {
                all.append(Line(kind: .removed, number: i + 1, text: old[i])); i += 1
            } else if j < new.count, added.contains(j) {
                all.append(Line(kind: .added, number: j + 1, text: new[j])); j += 1
            } else {
                if j < new.count { all.append(Line(kind: .same, number: j + 1, text: new[j])) }
                i += 1; j += 1
            }
        }
        let near = Set(all.indices.filter { all[$0].kind != .same }.flatMap { ($0 - 2)...($0 + 2) })
        return all.indices.filter(near.contains).map { all[$0] }
    }
}

public struct ChatMessage: Identifiable, Sendable, Equatable {
    public enum Role: Sendable, Equatable { case user, assistant, tool, approval, error, notice, other(String) }
    public enum Outcome: Sendable, Equatable { case call, approved, refused }

    public internal(set) var id: String
    public internal(set) var role: Role
    public internal(set) var text: String
    public internal(set) var attachments: [Attachment] = []
    public internal(set) var date: Date?
    public internal(set) var quote: Quote?
    public internal(set) var changes: [FileChange] = []
    var sendID: String?
    public internal(set) var toolCallID: String?
    public internal(set) var purpose: String?
    public internal(set) var input: String?
    public internal(set) var output: String?
    public internal(set) var outcome = Outcome.call
    public internal(set) var approval: ApprovalRequest?
    /// Built from live events; the next transcript read replaces it.
    var isProvisional = false
    /// The timeline revision that last touched it.
    var revision = 0

    /// Without the marks that are only for the app: for copying and quoting.
    public var plainText: String { role == .assistant ? ReplyText(text).plain : text }
    /// The answers the agent offers at the end.
    public var options: [String] { role == .assistant ? ReplyText(text).options : [] }

    init(id: String, role: Role, text: String) {
        (self.id, self.role, self.text) = (id, role, text)
    }

    init?(_ json: JSON) {
        typealias Field = Contract.Message
        guard let role = json[Field.role].text else { return nil }
        let meta = json[Field.meta]
        let content = json[Field.content].string ?? ""
        let mid = meta["mid"].text
        id = mid ?? "row-\(role)-\(json[Field.ts].string ?? "")-\(content.hashValue)"
        text = content
        sendID = meta["sendId"].text
        date = json[Field.ts].date
        quote = Quote(meta[Contract.Quoted.quote])
        changes = (meta[Contract.FileChange.list].array ?? []).compactMap(FileChange.init)
        switch role {
        case "user", "assistant":
            self.role = role == "user" ? .user : .assistant
            var content = content
            if let block = quote?.block, content.hasPrefix(block) { content = String(content.dropFirst(block.count)).trimmed } else { quote = nil }
            (text, attachments) = Attachment.split(content, keepsPictures: role == "assistant")
        case "error": self.role = .error
        case "system", "notice": self.role = .notice
        case "permission":
            self.role = .approval
            approval = ApprovalRequest(JSON(text: json[Field.cls].string ?? ""), title: content, rowID: mid ?? "")
        case "tool":
            self.role = .tool
            toolCallID = meta[Contract.Tool.callID].text
            purpose = meta[Contract.Tool.purpose].text
            input = meta[Contract.Tool.input].text.map(Self.readable)
            output = meta[Contract.Tool.output].text
            (outcome, text) = Self.splitLead(content)
            if outcome == .call, let toolCallID { id = Self.stepID(toolCallID) }
        default: self.role = .other(role)
        }
    }

    /// A step's input is often `{"command": "…"}`; people want the command.
    static func readable(input: String) -> String { JSON(text: input)["command"].text ?? input }

    static func stepID(_ callID: String) -> String { "tool-\(callID)" }

    static func splitLead(_ text: String) -> (Outcome, String) {
        for lead in Contract.ToolLead.allCases {
            for word in [lead.rawValue, lead.older] where text.hasPrefix(word) {
                let outcome: Outcome = switch lead { case .call: .call; case .approved: .approved; case .refused: .refused }
                return (outcome, String(text.dropFirst(word.count)).trimmed)
            }
        }
        return (.call, text)
    }
}

public struct QuestionCard: Identifiable, Sendable, Equatable {
    public struct Option: Sendable, Equatable { public let label: String, about: String }
    public struct Question: Sendable, Equatable {
        public let text: String
        public let header: String
        public let options: [Option]
        public let allowsSeveral: Bool
    }

    public let id: String
    public let chatID: String
    public let questions: [Question]
    /// The agent is parked on the answer route. Otherwise the answer goes out as a message.
    let isBlocking: Bool
    let isNative: Bool

    init?(_ json: JSON) {
        typealias Field = Contract.Card
        typealias Item = Contract.Question
        let ask = json[Field.askID].text
        guard let id = ask ?? json[Field.cardID].text, let chat = json[Field.slot].text else { return nil }
        self.id = id
        chatID = chat
        isBlocking = ask != nil
        isNative = json[Field.native].flag
        questions = (json[Field.questions].array ?? []).compactMap { item in
            guard let text = item[Item.question].text else { return nil }
            let options = (item[Item.options].array ?? []).compactMap { option in
                (option[Item.label].text ?? option.text).map { Option(label: $0, about: option[Item.description].text ?? "") }
            }
            return Question(text: text, header: item[Item.header].text ?? "", options: options, allowsSeveral: item[Item.multiSelect].flag)
        }
        if questions.isEmpty { return nil }
    }

    /// The answers, in question order, as an ordinary message.
    func message(_ answers: [String]) -> String {
        questions.count == 1 ? answers.first ?? "" : zip(questions, answers).map { "\($0.text)\n\($1)" }.joined(separator: "\n\n")
    }
}

/// One read of a chat: the newest page, or an older one.
public struct ChatPage: Sendable {
    struct Streaming: Sendable { let text: String, seq: Int?, gen: String? }

    public let title: String
    let isRunning: Bool
    let isStopping: Bool
    let messages: [ChatMessage]
    /// The reply being written right now, with the number of the last piece it contains.
    let streaming: Streaming?
    let queuedSendIDs: Set<String>
    let hasMore: Bool
    let nextBefore: Int?

    init(_ json: JSON) throws(CrewError) {
        typealias Field = Contract.Detail
        typealias Row = Contract.Message
        guard json[Field.key].text != nil, let rows = json[Field.messages].array else { throw .incompatible("chat") }
        guard rows.allSatisfy({ $0[Row.role].text != nil }) else { throw .incompatible("message") }
        title = json[Field.title].text ?? ""
        isRunning = json[Field.running].flag
        isStopping = json[Field.stopping].flag
        messages = rows.filter { $0[Row.role].string != "streaming" }.compactMap(ChatMessage.init)
        streaming = rows.last { $0[Row.role].string == "streaming" }
            .map { Streaming(text: $0[Row.content].string ?? "", seq: $0[Row.seq].int, gen: $0[Row.gen].string) }
        queuedSendIDs = Set((json[Field.queue].array ?? []).compactMap { $0[Row.meta]["sendId"].text })
        hasMore = json[Field.hasMore].flag
        nextBefore = json[Field.nextBefore].int
    }
}

/// How Kiro Crew looks on the Mac.
public struct Look: Codable, Sendable, Equatable {
    /// "dark", "light", "system" or "schedule".
    public let mode: String
    /// A built-in theme, or `custom-` and the name of an own one.
    public let color: String
    /// "HH:MM"
    public let lightFrom: String, darkFrom: String

    init(_ json: JSON) {
        typealias Field = Contract.Look
        (mode, color) = (json[Field.mode].text ?? "", json[Field.color].text ?? "")
        (lightFrom, darkFrom) = (json[Field.lightFrom].text ?? "", json[Field.darkFrom].text ?? "")
    }
}

/// A theme made or installed in Kiro Crew: its style variables for each mode.
public struct OwnTheme: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "custom-" + slug }
    public let slug: String, name: String, emoji: String
    public let light: [String: String], dark: [String: String]

    /// Starts the slug of a theme that was made in this app and is unknown to the Mac.
    public static let madeHere = "here-"

    public init(slug: String, name: String, emoji: String, light: [String: String], dark: [String: String]) {
        (self.slug, self.name, self.emoji, self.light, self.dark) = (slug, name, emoji, light, dark)
    }

    init?(_ json: JSON, emoji: String) {
        typealias Field = Contract.OwnTheme
        guard let slug = json[Field.slug].text else { return nil }
        self.slug = slug
        name = json[Field.name].text ?? slug
        self.emoji = json[Field.emoji].text ?? emoji
        light = json[Field.light].strings
        dark = json[Field.dark].strings
    }
}
