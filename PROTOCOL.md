# How MyCrew talks to Kiro Crew

Checked against Kiro Crew 0.17.0 on 27 December 2026.

- **Tested** means seen on a separate test gateway that runs the real 0.17.0 server code.
- **Source** means read in the installed server code, not seen running.
- **Docs** means taken from Cloudflare's documentation.
- **Built** means how the app behaves, checked against the pretend server in `tools/fake_gateway.py`.

## 1. Which API

MyCrew signs in with the phone link and uses the dashboard's own routes (`/api/*`) and live connection (`/api/ws`).

The versioned API (`/v1/crew/*`) would be more stable, but it cannot create a dashboard chat, send to it, stop it, attach files or answer its questions. (Source)

The dashboard routes are private and may change in any update. So every route, event and field name belongs in one file, `CrewKit/Contract.swift`, and `tools/run.sh contract` compares that file with the installed Kiro Crew. (Built)

## 2. Two sign-ins

| | Front door | Kiro Crew |
|---|---|---|
| What | Cloudflare Access, only if the address has it | Always |
| Proves | You may reach the Mac's address | This device may use Kiro Crew |
| Kept as | Cookies for that one host, such as `CF_Authorization` | An access cookie and a renewal cookie |
| Lasts | Set in Cloudflare; 24 hours if nothing is set (Docs) | Access about 20 hours, renewal about 30 days (Tested with a normal link) |
| Runs out | Sign in at the front door again | Scan a new code |

A tailnet address normally has no front door. Nothing in the app may depend on the address being a tailnet name or a Cloudflare one.

### Connect flow (Built)

1. Read the link. Accept any `https` host. Plain `http` only for loopback in the simulator.
2. Ask `GET /api/version` without any credentials.
3. JSON, also a 403 in JSON: no front door. Go to step 5.
4. A front door answer: show its sign-in, take its cookies, repeat step 2.
5. Open the link and store both Kiro Crew cookies.
6. No cookies in the answer: the code ran out. Keep the front door session and ask for a new code.

Links have the form `https://<host>/?token=...` or `https://<host>?token=...`. Both occur. (Tested) They last about 5 minutes. A startup link worked twice in that time, so treat a link as a password, not as single use. (Tested)

### Recognising the front door

At an address behind Cloudflare Access, every path tried answered 302 with:

- `Location` on another host, with `/cdn-cgi/access/login/` in the path
- `WWW-Authenticate: Cloudflare-Access resource_metadata="..."`

An answer counts as "front door" when it has that header, redirects to another host, or is an HTML page where JSON belongs. A 5xx HTML page means the Mac or its tunnel is not reachable. (Built)

### Why a web view and not the system sign-in sheet

The `resource_metadata` header alone does not mean a native app can use OAuth.

- Cloudflare offers this as **Managed OAuth**, a setting on the Access application. When it is on, Access answers non-browser clients with 401 instead of 302. (Docs)
- The address tried answers 302, and its metadata lists only the `cloudflared` command line tool. So Managed OAuth appears to be off there.
- With it on, a native app needs its exact redirect address in the allowed list, for example `com.example.mycrew:/oauth/callback`. (Docs)
- The system sheet does not give its cookies to the app, so without Managed OAuth it cannot help.

The choice is therefore a web view that stores nothing on disk. Its cookies for the connected host go to the app's requests. The web view never sees the Kiro Crew link or cookies.

Access can offer an emailed code. It needs no outside provider, so it should work in a web view. Google refuses sign-in inside web views, so an address that offers only Google needs Managed OAuth.

If Access uses the optional binding cookie, `CF_Binding` has to be sent along with `CF_Authorization`. (Docs) The app therefore takes all front door cookies of that host.

No service token goes into the app: it would be one shared key for everybody.

## 3. Rules for credentials (Built)

- Send cookies only to the exact scheme, host and port the person connected to.
- Never follow a redirect. A redirect is an answer to look at, not an address to go to.
- Send the front door cookies with every request: chat, WebSocket, upload, image and renewal.
- Store everything in the Keychain, for this device only. Never log a link, cookie or header.
- A front door answer never deletes or replaces the Kiro Crew cookies.

## 4. Renewal

`POST /api/auth/refresh` returns a new pair in `Set-Cookie`. (Tested)

- Only one renewal at a time. Save the new pair before using it. (Built)
- If the answer is lost, ask again within 60 seconds with the old cookie. The server returns the same pair. (Tested right away; the 60 seconds are from the source)
- Later reuse of an old cookie cancels this device's sign-in. (Source)
- 302 or HTML: the front door has expired. The request never reached Kiro Crew, so the renewal cookie is still good. (Built)
- 401: scan a new code. 429 or 503: wait and retry. (Source)

## 5. Several devices

Each link opens a separate sign-in. With two devices signed in, `POST /api/auth/logout` on one left the other working. (Tested)

Never call `POST /api/logout`: it signs out everyone. (Source)

Two devices cannot share one front door session either. Each signs in at the front door itself.

## 6. Tailscale, Cloudflare, or neither

| | Tailscale | Cloudflare with Access | Neither |
|---|---|---|---|
| Example | `https://mac.tailnet.ts.net` | `https://crew.example.com` | Simulator on the same Mac |
| App needed on the phone | Tailscale | None | None |
| Front door sign-in | No | Yes, again after it expires | No |
| Kiro Crew link | Yes | Yes | Yes |
| Chats, bots, upload, live connection | Expected | Tested in tunnel form, without Access | Tested |
| Sign-out of one device only | Expected | Expected | Tested |

"Tunnel form" means requests to the test gateway with a public host name and the forwarding headers a tunnel adds. It was not a real tunnel. Tailscale was not tested. A real phone needs one of the first two, or another proxy with `https`.

What differs once a proxy is in between:

- **Address pinning:** the server sees 127.0.0.1 for every device behind the proxy. The address cannot tell devices apart, and the limit of 60 renewals a minute is shared by all of them. (Source)
- **Tailscale identity:** a phone QR sign-in can be tied to the tailnet device. Then the same device must come back through the tailnet. Cloudflare has no such tie. (Source)
- **Settings and secrets:** channel settings and secret reveals refuse forwarded requests, by Tailscale as well as by Cloudflare. MyCrew uses none of them. (Source)
- **Host name:** the server refuses a host it does not know (403). `dashboard.url` must name the public address. (Tested)
- **Phone link:** `POST /api/auth/mobile-link` works only when `dashboard.url` is set; otherwise 409. (Tested)
- **Cookies:** marked `Secure` when the proxy reports `https`. (Tested)

## 7. Routes

| Route | Use | State |
|---|---|---|
| `GET /?token=` | Sign in | Tested |
| `GET /api/version` | Version check | Tested |
| `GET /api/auth/me` | Is this device signed in | Tested |
| `POST /api/auth/refresh`, `/api/auth/logout` | Renew, sign out | Tested |
| `GET`, `POST /api/chat/slots` | List and create chats | Tested |
| `GET /api/chat/slots/{slot}?limit=&before=` | Read a chat | Tested |
| `POST /api/chat?ws=1` | Send | Tested without an agent reply |
| `POST /api/chat/slots/{slot}/stop` | Stop | Tested on an idle chat |
| `POST /api/chat/slots/{slot}/approve` | Allow or deny | Refusal of an unknown chat tested |
| `POST /api/upload/file` | Attach a file, field `file` | Tested |
| `GET /api/project/session-files?slot=` | The files a chat edited, newest first: `path`, `ts`, `exists` | Tested, empty |
| `GET /api/project/session-file-diff?slot=&path=` | One of them before and after. `available: false` while the turn still runs or when the Mac no longer has the older text, 404 `not_edited` for any other file | Built |
| `GET /api/project/tree?shallow=1&path=&dir=` | One folder of a project the server knows, 403 for any other. All names start at the project | Tested |
| `GET /api/ask-question/pending` | Open questions | Tested, empty |
| `POST /api/ask-question/{ask_id}/answer`, `/api/ask-question/dismiss` | Answer or close | Source |
| `GET /api/members`, `POST /api/members/{slug}/thread` | Bots and a bot's chat | Tested |
| `GET /api/agents/{name}/avatar` | The picture somebody uploaded for a bot. The ghosts need no request: a face is calculated from the bot's name, or comes as parts in `avatar` | Built |
| `GET /api/file-raw?path=` | Pictures and PDF only, 403 for all else | Tested with an uploaded file |
| `GET /api/file-read?path=&resolve=1` | Text and code. `X-File-Binary`, `X-Truncated` and `X-Redacted` say when it is not the whole text | Built |
| `GET /api/file-download?path=&resolve=1` | Any other file | Built |
| `POST /api/file-kinds` | What is at a path: `file`, `dir` or `missing`. A path that may not be read is `missing` too | Built |
| `GET /api/sessions/search/messages?q=` | Chats with a matching message | Built |
| `GET /api/system` | The Mac's name | Built |
| `GET /api/config/theme`, `/api/themes`, `/api/themes/{slug}` | Look of the Mac and own themes. Only read: writing would change the Mac | Built |

Notes:

- **Sending:** the server does not remove duplicates. After a lost answer, read the chat again and look for the message's own `meta.sendId` before offering to resend. Never resend by itself. (Source)
- **Allow and deny:** send `approved` or `rejected_once`, with `request_id`, `origin: "native"` and the row's `request_mid`. Never offer the lasting modes. (Source)
- **Quote:** the text starts with the quoted lines, each with `> `, and the line `> — quoting an earlier message from the assistant` (or `the user`). The same quote goes along as `meta.quote`. The server drops the record when the block is missing. (Built)
- **File changes:** a reply's `meta.file_changes` holds each file before and after the turn. The app works out the changed lines itself. (Built)
- **Unread:** the server sends `unread_ts`, the time of the newest thing to look at, but not what was read. Each device keeps that itself. (Built)
- **Marks in replies:** a last line `[OPTIONS: A | B]` holds answers to offer as buttons, `<mcwidget title="…">` a small web page, `<!-- … -->` notes for the program. The app shows none of them as text. (Built)
- **Files:** the app asks for a file only after a tap, first its kind, then its content. A refusal is shown as such. (Built)
- **Panel:** the app reads the edited files every five seconds, only while Files or Changes is on screen, and a folder when somebody opens it. It works out the changed lines itself. (Built)
- **Attachments:** images go into the text as `![name](path)`, other files as `[attached_file 1] path` plus `meta.files`. (Source)

### Whose chat is it

The server marks every row, and the app shows it where it belongs (`ChatSummary.owner`, `CrewKit/SessionList.swift`):

- `crew_root`: a worker. It is a card in its conductor's chat, not a session. If the conductor is gone, it stays in the list but only for reading: the server refuses messages to it.
- `mate_root`: a session that a bot opened. It belongs to the bot, unless `bot_sessions_listed` on the bot's own row says otherwise.
- `slack_list_hidden`: not listed.
- `created_by` alone changes nothing.

`GET /api/chat/slots` leaves workers out, `?crew=all` has them, and the live `slots` frame always has them. A worker's question for permission is answered with the usual `approve` route of the worker's own chat.

`GET /api/chat/slots/{chat}/crew-workers` lists the workers of a conductor or a bot with their state (`group`), what each is doing and who is finished. It answers only the owner. A device that signed in with the phone link is the owner: it gets the same user as the page that made the link. (Tested: 200 with a phone's cookies on a test gateway, 403 without) Any other chat gets 404 `not_crew_mode_root`. Then, and with a server that has no such list, the live `slots` rows say who works and who asks. MyCrew reads the list when these rows change, else every 60 seconds, and only while it is on screen. (Built)

## 8. Live connection

`GET /api/ws` with the cookies and `Origin` set to the connected address. A foreign origin gets 403. (Tested)

Text frames are `{"type", "data"}`. Used: `slots`, `chat_message`, `chat_chunk`, `chat_segment`, `chat_status`, `chat_done`, `tool_call`, `tool_result`, `approval_resolved`, `question_card`, `question_card_resolved`, `queue_*`, `slot_title`, `slot_clear`, `browser_live`. Unknown ones are ignored. (Built)

- An open approval has no event of its own. It is a transcript row with the role `permission` and JSON in `cls`. Read the chat when `pending_approval` changes. (Source)
- After every connect and every `chat_done`, read the chat again. The transcript is the truth. Match rows by `meta.mid`. (Built)
- Streamed pieces carry `seq` and `gen`. Skip those a read already contains. (Source)
- When the connection is refused, ask `GET /api/auth/me` to learn why: front door, Kiro Crew sign-in, or no network. (Built)

## 9. Browser on iPad

The server sends pictures as binary frames on the same live connection: 4 bytes header length, a JSON header with `type: "browser_frame"`, then a JPEG. Each needs `POST /api/browser/live/ack`. (Source)

It is open to the owner's signed-in device, so a native app is admitted. No real picture arrived in a test, so MyCrew has no browser view and does not use these routes.

## 10. After a Kiro Crew update (Built)

1. Run `tools/run.sh contract`. `MISSING` has to be fixed in `CrewKit/Contract.swift` or in the model that reads it. `CHANGED` means the server code behind a route differs: read it, usually nothing to do.
2. Run the tests, then `CrewKitTests/RealGatewayTests` against a test gateway of the new version.
3. Add the version to `Contract.testedVersions` and run `tools/run.sh contract --record`.

Until then the app does this by itself:

- A version it knows: normal.
- A newer one: it keeps working, and Settings says that this version is untested.
- An answer without something it cannot do without: the bar "MyCrew needs an update". What is already on screen stays. It never crashes on unknown fields, events or roles.

## 11. Where the design and the server differ (the server wins)

| Design | Server | MyCrew |
|---|---|---|
| Notifications switch | Only web push for browsers, nothing for a native app | Left out |
| Browser on iPad | Pictures exist in the source, none arrived in a test | Left out |
| Theme editor that saves to the Mac | Would change the Mac's themes; not known to be allowed for a phone | The editor saves on this device only. Own themes from the Mac can be used |
| Failed tool step | Steps carry no failed state | Done, running, waiting, rejected |
| Reason a sign-in ended | One answer for all reasons | One text |

## Sources

- [Cloudflare: Managed OAuth](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/managed-oauth/)
- [Cloudflare: Authorization cookie](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/authorization-cookie/)
- [Google: sign-in in embedded web views](https://developers.googleblog.com/2021/06/upcoming-security-changes-to-googles-oauth-2.0-authorization-endpoint.html)
