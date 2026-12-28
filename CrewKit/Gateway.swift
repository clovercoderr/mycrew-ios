import Foundation

/// The only thing that talks to a Kiro Crew server.
///
/// Credentials go to the exact scheme, host and port the person connected to, and no redirect is ever followed.
public actor Gateway {
    public struct Account: Sendable, Equatable {
        public let host: String
        public let hasFrontDoor: Bool
    }

    public enum Decision: Sendable { case allowOnce, denyOnce }
    public enum Sent: Sendable { case started, queued }

    private let vault: any SessionVault
    private let http: URLSession
    private var session: DeviceSession?
    private var isUnsaved = false
    private var renewal: Task<Void, any Error>?

    public init(vault: any SessionVault = KeychainVault()) { self.init(vault: vault, configuration: .ephemeral) }

    init(vault: any SessionVault, configuration: URLSessionConfiguration) {
        self.vault = vault
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 20
        http = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    // MARK: Sign-in

    /// The saved sign-in, if this device has one.
    public func restore() throws -> Account? {
        if session == nil { session = try vault.load() }
        return account
    }

    public var account: Account? { session.map { Account(host: $0.base.host ?? "", hasFrontDoor: $0.pass != nil) } }
    public var base: URL? { session?.base }
    /// The front door sign-in in use, kept when only the Kiro Crew sign-in has to be renewed.
    public var pass: FrontDoorPass? { session?.pass }

    /// Asks an address, without any Kiro Crew credential, whether Kiro Crew is there.
    /// Throws `.frontDoor` when the address wants its own sign-in first.
    public func check(_ base: URL, pass: FrontDoorPass?) async throws {
        let (data, response) = try await load(Self.request(.version, base: base, pass: pass))
        try Self.rejectFrontDoor(response)
        if Self.isDown(response) { throw CrewError.unreachable }
        // Without a sign-in Kiro Crew answers 403, in JSON.
        guard [200, 401, 403].contains(response.statusCode), let json = try? JSON(data: data),
              json["error"].text != nil || json["version"].text != nil else { throw CrewError.notKiroCrew }
    }

    /// Trades the link for this device's own sign-in.
    public func connect(_ link: CrewLink, pass: FrontDoorPass?) async throws {
        let request = Self.request(.signIn, base: link.base, pass: pass, query: [Contract.linkTokenQuery: link.token])
        let (_, response) = try await load(request)
        try Self.rejectFrontDoor(response)
        if Self.isDown(response) { throw CrewError.unreachable }
        guard response.statusCode == 200, let url = request.url, let cookies = DeviceSession.cookies(in: response, for: url)
        else { throw CrewError.linkExpired }
        let new = DeviceSession(base: link.base, cookies: cookies, pass: pass)
        try vault.save(new)
        (session, isUnsaved) = (new, false)
    }

    /// A fresh front door sign-in for the connected address. The Kiro Crew sign-in stays as it is.
    public func renewFrontDoor(_ pass: FrontDoorPass) {
        guard pass.host == session?.base.host else { return }
        session?.pass = pass
        isUnsaved = true
        saveIfNeeded()
    }

    /// Ends this device's sign-in only. Throws when the server could not confirm it; nothing is removed then.
    public func signOut() async throws {
        guard session != nil else { return }
        do { _ = try await call(.logout) } catch CrewError.signedOut {}
        try forget()
    }

    /// Removes the sign-in from this device without telling the server.
    public func forget() throws {
        try vault.clear()
        session = nil
    }

    // MARK: Reading

    public func version() async throws -> String {
        guard let version = try await call(.version)["version"].text else { throw CrewError.incompatible("version") }
        return version
    }

    public func chats() async throws -> [ChatSummary] {
        try Self.list(await call(.chats, query: Contract.everyChat), "chats", ChatSummary.init)
    }

    public func bots() async throws -> [Bot] {
        try Self.list(await call(.bots)[Contract.Bot.members], "bots", Bot.init)
    }

    public func page(of chat: String, before: Int? = nil) async throws -> ChatPage {
        var query = ["limit": "100"]
        if let before { query["before"] = String(before) }
        return try ChatPage(await call(.chat, chat, query: query))
    }

    /// The workers of a conductor's chat or a bot's. nil when the server has no such list: `workers(of:)` of the chats then knows the open ones.
    public func crew(of chat: String) async throws -> Crew? {
        do { return try Crew(await call(.crew, chat)) } catch CrewError.refused(let status, _, _) where [403, 404].contains(status) {
            return nil
        } catch CrewError.incompatible(_) { return nil }
    }

    public func questions() async throws -> [QuestionCard] {
        // A question this app cannot read is still answerable on the Mac, so it is skipped.
        (try await call(.questions)[Contract.Card.pending].array ?? []).compactMap(QuestionCard.init)
    }

    /// The chats with a message that matches, by transcript key: the chat's id, sometimes with a word before it.
    public func search(_ text: String) async throws -> [String] {
        typealias Field = Contract.Found
        return (try await call(.search, query: ["q": text])[Field.results].array ?? []).compactMap { $0[Field.key].text }
    }

    /// What the Mac calls itself.
    public func macName() async throws -> String? {
        try await call(.system)[Contract.System.hostname].text.map { $0.replacing(/\.(local|lan|home)$/, with: "") }
    }

    /// How Kiro Crew looks on the Mac. Only ever read.
    public func look() async throws -> Look { Look(try await call(.theme)) }

    /// Themes the person made or installed, with their colours.
    public func ownThemes() async throws -> [OwnTheme] {
        typealias Field = Contract.OwnTheme
        var themes: [OwnTheme] = []
        for row in try await call(.ownThemes)[Field.themes].array ?? [] {
            guard let slug = row[Field.slug].text, let detail = try? await call(.ownTheme, slug) else { continue }
            if let theme = OwnTheme(detail, emoji: row[Field.emoji].text ?? "🎨") { themes.append(theme) }
        }
        return themes
    }

    /// A picture or a PDF.
    public func picture(at file: FilePath) async throws -> Data {
        try await answer(.file, query: ["path": file.path]).0
    }

    public enum PathKind: Sendable { case file, folder, missing }

    /// What the Mac has at a path, and the path itself when `name:12` turns out to be a file's whole name.
    public func kind(of file: FilePath) async throws -> (PathKind, FilePath) {
        typealias Field = Contract.FileKind
        let choices = [file.literal, file].compactMap { $0 }
        let kinds = try await call(.fileKinds, body: .object([Field.paths.rawValue: .array(choices.map { .string($0.path) })]))[Field.kinds]
        for choice in choices {
            switch kinds[choice.path].text {
            case Field.file.rawValue: return (.file, choice)
            case Field.dir.rawValue: return (.folder, choice)
            default: continue
            }
        }
        return (.missing, file)
    }

    public struct FileText: Sendable {
        public let text: String
        /// The Mac left out the end, or secrets in it.
        public let isPartial: Bool, isRedacted: Bool
    }

    /// nil when the file is not text.
    public func text(of file: FilePath) async throws -> FileText? {
        typealias Note = Contract.FileNote
        let (data, response) = try await answer(.fileText, query: ["path": file.path, "resolve": "1"])
        func has(_ note: Note) -> Bool { response.value(forHTTPHeaderField: note.rawValue) == "true" }
        return has(.binary) ? nil : FileText(text: String(decoding: data, as: UTF8.self), isPartial: has(.truncated), isRedacted: has(.redacted))
    }

    /// The file as it is on the Mac.
    /// shortcut: held in memory, stream it to disk if somebody opens files of several hundred MB
    public func original(of file: FilePath) async throws -> Data {
        try await answer(.fileOriginal, query: ["path": file.path, "resolve": "1"]).0
    }

    /// The picture somebody uploaded for a bot.
    public func picture(of bot: Bot) async throws -> Data {
        try await answer(.botPicture, bot.agent ?? bot.id).0
    }

    // MARK: Doing

    public func createChat() async throws -> ChatSummary {
        guard let chat = ChatSummary(try await call(.createChat, body: .object([:]))) else { throw CrewError.incompatible("new chat") }
        return chat
    }

    /// The id of the bot's one lasting chat.
    public func chat(withBot id: String) async throws -> String {
        guard let key = try await call(.botThread, id, body: .object([:]))[Contract.Bot.slotKey].text else { throw CrewError.incompatible("bot chat") }
        return key
    }

    /// Never sends twice by itself: after `.unconfirmed` the chat has to be read again.
    public func send(_ message: ChatTimeline.Outgoing, to chat: String, steer: Bool = false) async throws -> Sent {
        let (text, files) = Attachment.compose(message.text, message.attachments)
        var meta: [String: JSON] = ["sendId": .string(message.id)]
        if let quote = message.quote { meta[Contract.Quoted.quote.rawValue] = quote.json }
        if !files.isEmpty { meta["files"] = .array(files.map(JSON.string)) }
        let whole = [message.quote?.block, text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        var body: [String: JSON] = ["message": .string(whole), "slot": .string(chat), "meta": .object(meta)]
        if steer { body["steer"] = .bool(true) }
        let answer = try await call(.send, query: ["ws": "1"], body: .object(body))
        return answer["queued"].flag ? .queued : .started
    }

    public func stop(_ chat: String) async throws { _ = try await call(.stop, chat, body: .object([:])) }

    public func decide(_ decision: Decision, on request: ApprovalRequest, in chat: String) async throws {
        typealias Field = Contract.ApproveBody
        _ = try await call(.approve, chat, body: .object([
            Field.action.rawValue: .string(decision == .allowOnce ? "approved" : "rejected_once"),
            Field.requestID.rawValue: .string(request.requestID),
            Field.origin.rawValue: .string("native"),
            Field.requestRow.rawValue: .string(request.rowID),
        ]))
    }

    /// One answer per question, in order.
    public func answer(_ card: QuestionCard, _ answers: [String]) async throws {
        if card.isBlocking {
            let pairs = zip(card.questions.map(\.text), answers.map(JSON.string))
            _ = try await call(.answer, card.id, body: .object([Contract.Card.answers.rawValue: .object(Dictionary(pairs) { $1 })]))
        } else {
            _ = try await send(.init(text: card.message(answers), attachments: []), to: card.chatID, steer: card.isNative)
        }
    }

    public func dismiss(_ card: QuestionCard) async throws {
        typealias Field = Contract.Card
        if card.isBlocking {
            _ = try await call(.answer, card.id, body: .object([Field.dismissed.rawValue: .bool(true)]))
        } else {
            _ = try await call(.dismissQuestion, body: .object([Field.slot.rawValue: .string(card.chatID), Field.cardID.rawValue: .string(card.id)]))
        }
    }

    public func upload(_ data: Data, name: String) async throws -> Attachment {
        // Plain names only: the path is later read out of message text.
        let safe = String(name.map { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) ? $0 : "-" }.suffix(80))
        let boundary = "mycrew-\(UUID().uuidString)"
        var form = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(safe)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)
        form.append(data)
        form.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let answer = try Self.json(await answer(.upload, form: (form, "multipart/form-data; boundary=\(boundary)")), .upload)
        guard let path = answer["paths"].array?.first?.text else { throw CrewError.incompatible("upload") }
        return Attachment(path: path, name: name)
    }

    // MARK: Live connection

    /// Opens the live connection. Reading from it is `live()`'s job.
    func openLive() async throws -> URLSessionWebSocketTask {
        let session = try await validSession()
        var request = Self.request(.live, base: session.base, pass: session.pass, cookies: [session.accessName: session.access])
        guard var parts = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else { throw CrewError.unreachable }
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        request.url = parts.url
        // The server takes live connections only from its own address, which is the one this device is connected to.
        request.setValue(session.base.absoluteString, forHTTPHeaderField: "Origin")
        let task = http.webSocketTask(with: request)
        task.maximumMessageSize = 64 << 20
        return task
    }

    /// Why a live connection was refused or lost: throws the reason, or returns when all is well.
    func probe() async throws { _ = try await call(.me) }

    // MARK: Calls

    private func call(_ route: Contract.Route, _ value: String? = nil, query: [String: String] = [:], body: JSON? = nil) async throws -> JSON {
        try Self.json(await answer(route, value, query: query, form: body.map { ($0.data, "application/json") }), route)
    }

    private func answer(_ route: Contract.Route, _ value: String? = nil, query: [String: String] = [:],
                        form: (data: Data, type: String)? = nil) async throws -> (Data, HTTPURLResponse) {
        var session = try await validSession()
        for isRetry in [false, true] {
            var cookies = [session.accessName: session.access]
            if route == .logout { cookies[session.refreshName] = session.refresh }
            var request = Self.request(route, value, base: session.base, pass: session.pass, cookies: cookies, query: query)
            if let form {
                request.httpBody = form.data
                request.setValue(form.type, forHTTPHeaderField: "Content-Type")
            }
            if [.upload, .file, .fileOriginal].contains(route) { request.timeoutInterval = 300 }
            let (data, response) = try await load(request)
            try Self.rejectFrontDoor(response)
            if Self.isDown(response) { throw route == .send ? CrewError.unconfirmed : CrewError.unreachable }
            // A file that is itself a web page comes with its name.
            if Self.isHTML(response), response.value(forHTTPHeaderField: "Content-Disposition") == nil { throw CrewError.frontDoor }
            let error = (try? JSON(data: data)) ?? .null
            // Only the sign-in check answers like this, before anything was done, so asking once more is safe.
            if !isRetry, response.statusCode == 401 || (response.statusCode == 403 && error["code"].text == "forbidden") {
                try await renew(replacing: session.access)
                guard let renewed = self.session else { throw CrewError.signedOut }
                session = renewed
                continue
            }
            switch response.statusCode {
            case 200..<300: return (data, response)
            case 429: throw CrewError.busy(retryAfter: Self.retryAfter(response))
            case 404 where error["code"].text == nil && error["error"].text == nil, 405:
                if ![.file, .fileText, .fileOriginal].contains(route) { throw CrewError.incompatible(route.rawValue) }
            default: break
            }
            throw CrewError.refused(status: response.statusCode, code: error["code"].text ?? "", message: error["error"].text ?? "")
        }
        throw CrewError.signedOut
    }

    private func validSession() async throws -> DeviceSession {
        if session == nil { session = try vault.load() }
        saveIfNeeded()
        guard let current = session else { throw CrewError.signedOut }
        guard current.accessExpires < Date().addingTimeInterval(60) else { return current }
        try await renew(replacing: current.access)
        guard let renewed = session else { throw CrewError.signedOut }
        return renewed
    }

    // MARK: Renewal

    /// One renewal at a time: a second use of the same refresh cookie would end this device's sign-in.
    private func renew(replacing access: String) async throws {
        if let renewal { return try await renewal.value }
        guard session?.access == access else { return }
        let task = Task { try await self.performRenewal() }
        renewal = task
        defer { renewal = nil }
        try await task.value
    }

    private func performRenewal() async throws {
        guard let old = session else { throw CrewError.signedOut }
        let request = Self.request(.refresh, base: old.base, pass: old.pass, cookies: [old.refreshName: old.refresh, old.accessName: old.access])
        var loaded = try? await load(request)
        // A lost answer: within a minute the server gives the same new pair for the old cookie.
        if loaded == nil { loaded = try await load(request) }
        guard let (data, response) = loaded, let url = request.url else { throw CrewError.unreachable }
        // The front door answered, so Kiro Crew never saw the refresh cookie. It is still good.
        try Self.rejectFrontDoor(response)
        if Self.isDown(response) { throw CrewError.unreachable }
        if Self.isHTML(response) { throw CrewError.frontDoor }
        switch response.statusCode {
        case 200:
            guard let cookies = DeviceSession.cookies(in: response, for: url) else { throw CrewError.incompatible(Contract.Route.refresh.rawValue) }
            // `session?.pass`: a new front door sign-in may have come in meanwhile.
            session = DeviceSession(base: old.base, cookies: cookies, pass: session?.pass ?? old.pass)
            isUnsaved = true
            saveIfNeeded()
        case 401:
            // The Mac cannot see the tailnet right now; the sign-in itself is fine.
            if (try? JSON(data: data))?["code"].text == "peer_identity_unverified" { throw CrewError.unreachable }
            throw CrewError.signedOut
        case 429, 503: throw CrewError.busy(retryAfter: Self.retryAfter(response))
        default: throw CrewError.refused(status: response.statusCode, code: "refresh", message: "")
        }
    }

    /// A Keychain that is briefly locked must not cost the new sign-in: it stays in memory and is saved with the next call.
    private func saveIfNeeded() {
        guard isUnsaved, let session else { return }
        isUnsaved = (try? vault.save(session)) == nil
    }

    // MARK: Requests and answers

    private static func request(_ route: Contract.Route, _ value: String? = nil, base: URL, pass: FrontDoorPass?,
                                cookies: [String: String] = [:], query: [String: String] = [:]) -> URLRequest {
        var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) ?? URLComponents()
        parts.percentEncodedPath = route.path(value)
        if !query.isEmpty {
            parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var request = URLRequest(url: parts.url ?? base)
        request.httpMethod = route.method
        let front = pass?.host == base.host ? pass?.cookies ?? [:] : [:]
        let all = front.merging(cookies) { $1 }
        if !all.isEmpty {
            request.setValue(all.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        }
        return request
    }

    private func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await http.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw CrewError.unreachable }
            return (data, response)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            let neverLeft: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
                                                 .secureConnectionFailed, .serverCertificateUntrusted, .dataNotAllowed]
            let isSend = request.url?.path == Contract.Route.send.path() && request.httpMethod == "POST"
            throw isSend && !neverLeft.contains(error.code) ? CrewError.unconfirmed : CrewError.unreachable
        }
    }

    /// A front door shows itself by a redirect or by naming its own sign-in in a header. Kiro Crew does neither.
    private static func rejectFrontDoor(_ response: HTTPURLResponse) throws {
        let challenge = response.value(forHTTPHeaderField: "WWW-Authenticate")?.lowercased() ?? ""
        if (300..<400).contains(response.statusCode) || challenge.hasPrefix("cloudflare-access")
            || (response.statusCode == 401 && challenge.contains("resource_metadata")) { throw CrewError.frontDoor }
    }

    private static func isHTML(_ response: HTTPURLResponse) -> Bool { response.mimeType == "text/html" }

    /// A tunnel or proxy answers in place of the Mac. Kiro Crew's own errors are JSON.
    private static func isDown(_ response: HTTPURLResponse) -> Bool { response.statusCode >= 502 && response.mimeType != "application/json" }

    private static func retryAfter(_ response: HTTPURLResponse) -> TimeInterval {
        min(max(response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) ?? 5, 1), 60)
    }

    private static func json(_ answer: (Data, HTTPURLResponse), _ route: Contract.Route) throws -> JSON {
        guard let json = try? JSON(data: answer.0) else { throw CrewError.incompatible(route.rawValue) }
        return json
    }

    private static func list<Model>(_ json: JSON, _ what: String, _ make: (JSON) -> Model?) throws -> [Model] {
        guard let rows = json.array else { throw CrewError.incompatible(what) }
        let models = rows.compactMap(make)
        if models.isEmpty, !rows.isEmpty { throw CrewError.incompatible(what) }
        return models
    }
}

/// Cookies must not travel to an address the person did not choose, so a redirect is an answer, not a direction.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
