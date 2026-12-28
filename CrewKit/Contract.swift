import Foundation

// THE ONE PLACE to change after a Kiro Crew update.
//
// Every route, event and field name MyCrew relies on is written here and nowhere else in the app.
// `tools/contract_check.py` reads this file and compares it with an installed Kiro Crew.
// Each `@source` note names the server files that must still contain the names in the enum below it.

public enum Contract {
    /// Versions the contract check and the tests passed against.
    public static let testedVersions = ["0.17.0"]
    /// Anything older lacks routes used here.
    public static let minimumVersion = "0.17.0"

    static let linkTokenQuery = "token"
    static let accessCookiePrefix = "mc_token"
    static let refreshCookiePrefix = "mc_refresh"

    /// The list with every worker's chat in it, as the live connection sends it.
    static let everyChat = ["crew": "all"]

    enum Route: String, CaseIterable, Sendable {
        case signIn = "GET /"
        case version = "GET /api/version"
        case me = "GET /api/auth/me"
        case refresh = "POST /api/auth/refresh"
        case logout = "POST /api/auth/logout"
        case live = "GET /api/ws"
        case chats = "GET /api/chat/slots"
        case createChat = "POST /api/chat/slots"
        case chat = "GET /api/chat/slots/{slot}"
        case stop = "POST /api/chat/slots/{slot}/stop"
        case approve = "POST /api/chat/slots/{slot}/approve"
        case crew = "GET /api/chat/slots/{slot}/crew-workers"
        case send = "POST /api/chat"
        case upload = "POST /api/upload/file"
        /// Pictures and PDF. Everything else is refused there: text has `fileText`, the rest `fileOriginal`.
        case file = "GET /api/file-raw"
        case fileText = "GET /api/file-read"
        case fileOriginal = "GET /api/file-download"
        case fileKinds = "POST /api/file-kinds"
        case editedFiles = "GET /api/project/session-files"
        case fileChange = "GET /api/project/session-file-diff"
        case projectTree = "GET /api/project/tree"
        case questions = "GET /api/ask-question/pending"
        case answer = "POST /api/ask-question/{ask_id}/answer"
        case dismissQuestion = "POST /api/ask-question/dismiss"
        case bots = "GET /api/members"
        case botThread = "POST /api/members/{slug}/thread"
        case botPicture = "GET /api/agents/{name}/avatar"
        case search = "GET /api/sessions/search/messages"
        case system = "GET /api/system"
        // Reading only: writing the theme would change how Kiro Crew looks on the Mac.
        case theme = "GET /api/config/theme"
        case ownThemes = "GET /api/themes"
        case ownTheme = "GET /api/themes/{slug}"

        var method: String { String(rawValue.prefix { $0 != " " }) }

        /// The path, percent-encoded, with its one `{placeholder}` filled in.
        func path(_ value: String? = nil) -> String {
            let path = String(rawValue.drop { $0 != " " }.dropFirst())
            guard let value, let open = path.firstIndex(of: "{"), let close = path.firstIndex(of: "}") else { return path }
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
            return path.replacingCharacters(in: open...close, with: value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }
    }

    enum Event: String, CaseIterable, Sendable {
        case slots
        case chatMessage = "chat_message"
        case chatMessageUpdate = "chat_message_update"
        case chatChunk = "chat_chunk"
        case chatSegment = "chat_segment"
        case chatStatus = "chat_status"
        case chatDone = "chat_done"
        case toolCall = "tool_call"
        case toolResult = "tool_result"
        case approvalResolved = "approval_resolved"
        case questionCard = "question_card"
        case questionResolved = "question_card_resolved"
        case queuePush = "queue_push"
        case queuePop = "queue_pop"
        case queueCancel = "queue_cancel"
        case slotTitle = "slot_title"
        case slotClear = "slot_clear"
    }

    // @source dashboard/slot_projection.py
    enum Chat: String, CaseIterable {
        case key, title, running, stopping, created, options, agent, project, interrupted
        case unread = "unread_ts"
        case worker = "effective_agent"
        case pendingApproval = "pending_approval"
        case needsInput = "needs_input"
        case needsFullChat = "needs_full_chat"
        case unreadFailed = "unread_failed"
        case lastTurn = "last_turn_ts"
        case lastActivity = "last_activity_ts"
        case lastMessage = "last_message"
    }

    /// Whose chat it is. The first two are only there when a conductor or a bot opened it.
    // @source crew_mode.py dashboard/slack_session_list.py
    enum Owner: String, CaseIterable {
        case conductor = "crew_root"
        case bot = "mate_root"
        /// On a bot's own chat: its sessions stay in the person's list.
        case listsWorkers = "bot_sessions_listed"
        case isHidden = "slack_list_hidden"
    }

    /// The workers of one chat.
    // @source dashboard/handlers/crew_workers.py
    enum Crew: String, CaseIterable {
        case workers, key, title, agent, group, summary
        case lastActivity = "last_activity"
        case created = "created_at"
        case computer = "remote_crew"
        case leftOut = "closed_omitted"
    }

    // @source dashboard/handlers/crew_worker_status.py
    enum CrewGroup: String, CaseIterable {
        case approval, working, interrupted, waiting, done
        case withConductor = "with_conductor"
    }

    // @source dashboard/chat_api/slot_detail.py
    enum Detail: String, CaseIterable {
        case key, title, running, stopping, messages, queue
        case hasMore = "has_more"
        case nextBefore = "next_before"
    }

    // @source dashboard/chat_utils_display.py dashboard/state_parts/transcript_rows.py
    enum Message: String, CaseIterable {
        case role, content, cls, ts, meta, seq, gen
    }

    /// What is at a path. A path the Mac refuses to talk about is `missing` too.
    // @source dashboard/file_api/pinned_io.py
    enum FileKind: String, CaseIterable {
        case paths, kinds, file, dir, missing
    }

    /// Headers of a text file's answer: the text is not the whole file as it is on the Mac.
    // @source dashboard/file_api/editor.py
    enum FileNote: String, CaseIterable {
        case binary = "X-File-Binary"
        case truncated = "X-Truncated"
        case redacted = "X-Redacted"
    }

    /// Inside a message's `meta`: the message it quotes. The server drops the record when the text no longer has the block.
    // @source dashboard/slot_queue_repository.py
    enum Quoted: String, CaseIterable {
        case quote, text, role
    }

    /// Inside a reply's `meta`: the files its turn changed.
    // @source dashboard/chat_turn/file_changes.py
    enum FileChange: String, CaseIterable {
        case list = "file_changes"
        case path, before, after
    }

    /// The files a chat changed, and one of them before and after (`FileChange`).
    // @source dashboard/session_files.py
    enum EditedFile: String, CaseIterable {
        case slot, files, path, exists, available
        case date = "ts"
    }

    /// One folder of a project.
    // @source dashboard/file_api/project_tree.py
    enum ProjectTree: String, CaseIterable {
        case shallow, path, paths, directories
        case folder = "dir"
    }

    // @source dashboard/handlers/sessions_parts/message_search.py
    enum Found: String, CaseIterable {
        case results, key
    }

    // @source dashboard/handlers_system.py
    enum System: String, CaseIterable {
        case hostname
    }

    // @source dashboard/handlers/core.py
    enum Look: String, CaseIterable {
        case mode, color
        case lightFrom = "schedule_light"
        case darkFrom = "schedule_dark"
    }

    // @source dashboard/handlers/themes.py
    enum OwnTheme: String, CaseIterable {
        case themes, slug, name, emoji, light, dark
    }

    // @source dashboard/chat_turn/tool_rows.py dashboard/chat_turn/tool_results.py
    enum Tool: String, CaseIterable {
        case callID = "tool_call_id"
        case purpose, input, output
    }

    /// The JSON text inside a permission row's `cls`.
    // @source dashboard/chat_turn/permission_prompt.py
    enum Approval: String, CaseIterable {
        case requestID = "request_id"
        case purpose = "tool_purpose"
        case input = "tool_input"
        case title = "tool_title"
        case fullCommand = "full_command"
        case resolved
        case isShell = "is_shell"
        case callID = "tool_call_id"
    }

    // @source dashboard/chat_api/slot_approve.py
    enum ApproveBody: String, CaseIterable {
        case action, origin
        case requestID = "request_id"
        case requestRow = "request_mid"
    }

    // @source validation_parts/ask_question_card.py
    enum Question: String, CaseIterable {
        case question, header, options, label, description, multiSelect
    }

    // @source dashboard/handlers/ask_question.py
    enum Card: String, CaseIterable {
        case pending, questions, slot, native, answers, dismissed
        case askID = "ask_id"
        case cardID = "card_id"
    }

    // @source dashboard/handlers/members_roster.py
    enum Bot: String, CaseIterable {
        case members, name, slug, description, running, avatar
        case displayName = "display_name"
        case slotKey = "slot_key"
        case lastMessage = "last_message"
        case lastActive = "last_active_ts"
    }

    /// What a bot's `avatar` holds: a ghost with fixed parts, one of the poses, or an uploaded picture.
    // @source config/sections_agent_fields.py
    enum Face: String, CaseIterable {
        case kind, traits, eyes, brows, mouth, accessory, prop, blush, flip, tile, pose, bg, v
        case ghost, icon, image
    }

    /// Lead words of a `tool` row: the current spelling, and the signs kept in old history.
    // @source tool_row_prefix.py
    enum ToolLead: String, CaseIterable {
        case call = "Tool:"
        case approved = "Approved:"
        case refused = "Refused:"

        var older: String {
            switch self {
            case .call: "\u{1F527}"
            case .approved: "\u{2705}"
            case .refused: "\u{1F6AB}"
            }
        }
    }
}

/// What to make of the server version found.
public enum Compatibility: Equatable, Sendable {
    case tested
    /// Newer than tested. The app keeps working for as long as the answers still make sense.
    case newer(String)
    case tooOld(String)

    public static func of(_ version: String) -> Compatibility {
        if Contract.testedVersions.contains(version) { return .tested }
        return version.compare(Contract.minimumVersion, options: .numeric) == .orderedAscending ? .tooOld(version) : .newer(version)
    }
}
