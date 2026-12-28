"""A pretend Kiro Crew gateway for tests. Invented content only, 127.0.0.1 only.

    tools/run.sh fake            (or: python fake_gateway.py --port 5610)

Links:  http://127.0.0.1:5610/?token=<world>   straight to "Kiro Crew"
        http://localhost:5610/?token=<world>   behind a pretend Cloudflare Access page

Each <world> is its own server state, so tests do not disturb each other. A world whose name starts with
"demo" has chats and bots, "empty" has none, "expired" is refused like an old code.

What a message makes the agent do, by a word in it: tools, allow, question, options, think, slow, fail,
markdown, pictures, paths. Else it echoes.

Tests steer a world with POST /__test/<world>/<action>, see `control`. The frame shapes follow Kiro Crew 0.17.0.
"""

import argparse
import asyncio
import json
import secrets
import struct
import time
import zlib
from datetime import datetime, timedelta, timezone

import fake_files
from aiohttp import WSMsgType, web

WORLDS = {}
PASSES = {}  # front door cookie -> worlds that used it
VERSION = "0.17.0"


def now(minutes_ago=0):
    return (datetime.now(timezone.utc) - timedelta(minutes=minutes_ago)).isoformat()


class Chat:
    def __init__(self, world, key, title="", minutes_ago=0):
        self.world, self.key, self.title = world, key, title
        self.rows, self.queue, self.options = [], [], []
        self.running = self.stopping = self.failed = False
        self.seq, self.stream, self.task = 0, "", None
        self.approval = self.question = None  # (id, future)
        self.at = now(minutes_ago)
        self.agent, self.unread, self.project = "", 0, ""
        self.marks = {}  # whose chat it is: crew_root, mate_root

    def row(self, role, content, cls="", **meta):
        meta.setdefault("mid", "m-" + secrets.token_hex(8))
        row = {"role": role, "content": content, "cls": cls, "ts": now(), "meta": meta}
        self.rows.append(row)
        self.at = row["ts"]
        return row

    def say(self, role, content, cls="", **meta):
        row = self.row(role, content, cls, **meta)
        self.world.send("chat_message", {"slot": self.key, **row})
        return row

    def summary(self):
        last = next((r["content"] for r in reversed(self.rows) if r["role"] in ("user", "assistant")), "")
        return {
            "key": self.key, "title": self.title, "agent": self.agent, "effective_agent": self.agent or "kirocrew", "unread_ts": self.unread, "running": self.running, "stopping": self.stopping,
            "pending_approval": bool(self.approval), "needs_input": bool(self.question), "needs_full_chat": False,
            "unread_failed": self.failed, "last_turn_ts": self.at, "last_activity_ts": self.at, "created": self.at,
            "last_message": last, "project": self.project, "options": self.options, "has_options": bool(self.options), "a_new_field": {"any": 1}, **self.marks,
        }

    def detail(self, limit, before):
        end = len(self.rows) if before is None else max(0, min(before, len(self.rows)))
        start = max(0, end - limit)
        rows = list(self.rows[start:end])
        if before is None and self.stream:
            rows.append({"role": "streaming", "content": self.stream, "cls": "msg msg-a", "seq": self.seq, "gen": "g1"})
        return {
            "key": self.key, "title": self.title, "running": self.running, "stopping": self.stopping, "messages": rows,
            "queue": self.queue, "total": len(self.rows), "has_more": start > 0, "next_before": start,
        }

    # The agent -----------------------------------------------------------

    async def stream_text(self, text, pause=0.03, size=6):
        for i in range(0, len(text), size):
            piece = text[i:i + size]
            self.stream += piece
            self.seq += 1
            self.world.send("chat_chunk", {"slot": self.key, "content": piece, "seq": self.seq, "gen": "g1"})
            await asyncio.sleep(pause)

    def finish_text(self, **meta):
        text, self.stream = self.stream, ""
        if text:
            self.world.send("chat_segment", {"slot": self.key})
            self.say("assistant", text, **meta)
            self.unread = time.time()

    async def step(self, title, purpose, command, output, call=None):
        call = call or "call-" + secrets.token_hex(4)
        row = self.row("tool", "Tool: " + title, "msg msg-tool", tool_call_id=call, purpose=purpose, input=json.dumps({"command": command}))
        self.world.send("tool_call", {"slot": self.key, "tool": title, "tool_call_id": call, "purpose": purpose, "input_preview": command})
        await asyncio.sleep(0.15)
        row["meta"]["output"] = output
        self.world.send("tool_result", {"slot": self.key, "tool_call_id": call, "output": output, "final": True})

    async def ask_permission(self, command, purpose):
        request = "req-" + secrets.token_hex(4)
        future = asyncio.get_running_loop().create_future()
        self.approval = (request, future)
        card = {"request_id": request, "tool_call_id": "call-" + request, "tool_title": command, "tool_purpose": purpose,
                "tool_input": json.dumps({"command": command}), "is_shell": "1", "full_command": command}
        # As on the real server, the row itself is not announced; only the chat list changes.
        row = self.row("permission", command, json.dumps(card))
        self.world.push_chats()
        answer = await future
        self.approval = None
        row["cls"] = json.dumps({**card, "resolved": answer})
        self.world.send("approval_resolved", {"id": request, "approved": answer == "approved", "slot": self.key, "origin": "native"})
        self.world.push_chats()
        return answer, card["tool_call_id"]

    async def ask_question(self):
        ask = "ask-" + secrets.token_hex(4)
        future = asyncio.get_running_loop().create_future()
        card = {"ask_id": ask, "slot": self.key, "ts": time.time(), "questions": [
            {"question": "Which colour should the page have?", "header": "Colour", "multiSelect": False,
             "options": [{"label": "Blue", "description": "Calm"}, {"label": "Green", "description": "Fresh"}]},
            {"question": "Which parts should I update?", "header": "Parts", "multiSelect": True,
             "options": [{"label": "Header", "description": ""}, {"label": "Footer", "description": ""}]}]}
        self.question = (ask, future, card)
        self.world.send("question_card", card)
        self.world.push_chats()
        answer = await future
        self.question = None
        self.world.send("question_card_resolved", {"ask_id": ask, "slot": self.key, "reason": "answered"})
        self.world.push_chats()
        return answer

    async def turn(self, text):
        self.running, self.failed, self.options = True, False, []
        self.world.push_chats()
        self.world.send("chat_status", {"slot": self.key, "status": "Thinking"})
        try:
            await asyncio.sleep(0.3)
            word = text.lower()
            if "tools" in word:
                await self.stream_text("I will look at the files first.")
                self.finish_text()
                await self.step("ls", "List the files", "ls", "index.html\nstyle.css")
                await self.step("cat index.html", "Read the page", "cat index.html", "<h1>Recipes</h1>")
                await self.step("npm test", "Run the tests", "npm test", "12 passed")
                await self.stream_text("Done. The page is **ready** and all 12 tests pass.\n\n```html\n<h1>Recipes</h1>\n```")
                self.finish_text(file_changes=[{"path": "/Users/alex/site/recipes.css", "after_read": True,
                    "before": ".page {\n}\n.card {\n  padding: 8px;\n}\n", "after": ".page {\n}\n.card {\n  padding: 24px;\n  border-radius: 16px;\n}\n"}])
            elif "allow" in word:
                answer, call = await self.ask_permission("npm install --save-dev prettier", "Install the formatter")
                if answer == "approved":
                    await self.step("npm install", "Install the formatter", "npm install --save-dev prettier", "added 1 package", call)
                    await self.stream_text("The formatter is installed.")
                else:
                    self.say("tool", "Refused: npm install (rejected)", "msg msg-tool", tool_call_id=call)
                    await self.stream_text("Fine, I left everything as it was.")
            elif "question" in word:
                answer = await self.ask_question()
                await self.stream_text("You chose: " + "; ".join(answer[q] for q in sorted(answer)) + "." if answer else "No answer, so I stop here.")
            elif "options" in word:
                await self.stream_text("Shall I continue?\n\n[OPTIONS: Yes, continue | No, stop here]")
                self.options = ["Yes, continue", "No, stop here"]
            elif "markdown" in word:
                await self.stream_text(fake_files.FORMATTED, size=24)
            elif "pictures" in word:
                await self.stream_text(fake_files.PICTURES, size=24)
            elif "paths" in word:
                await self.stream_text(fake_files.PATHS, size=24)
            elif "think" in word:
                await asyncio.sleep(8)
                await self.stream_text("I thought about it.")
            elif "slow" in word:
                await self.stream_text("This is a long answer that takes its time. " * 40, pause=0.25)
            elif "fail" in word:
                self.failed = True
                self.say("error", "The model is not available right now.")
            else:
                await self.stream_text("You said: " + text)
            self.finish_text()
        except asyncio.CancelledError:
            self.finish_text()
            self.say("system", "Stopped", "msg msg-info")
        self.running = self.stopping = False
        self.world.send("chat_done", {"slot": self.key, "turn": 1, "turn_gen": "g1", "continuing": bool(self.queue)})
        if self.queue:
            entry = self.queue.pop(0)
            self.world.send("queue_pop", {"slot": self.key, "id": entry["id"]})
            self.start(entry["content"], entry["meta"])
        self.world.push_chats()

    def start(self, text, meta):
        self.title = self.title or text[:40]
        row = self.say("user", text, "msg msg-u", **{k: meta[k] for k in ("sendId", "files", "quote") if k in meta})
        self.running = True
        self.task = asyncio.create_task(self.turn(text))
        return row


class World:
    def __init__(self, name):
        self.name = name
        self.chats, self.sockets, self.devices, self.uploads = {}, {}, {}, {}
        self.bots = []
        self.down_until = 0
        self.theme = {}
        self.flags = {}
        self.counts = {"refresh": 0, "sends": 0, "logout": 0, "connects": 0, "ws_origin": ""}
        if name.startswith("demo"):
            self.seed()

    def seed(self):
        page = self.new_chat("Update the recipe page", 5)
        page.say("user", "Please make the recipe page easier to read.")
        page.say("assistant", "I made the text larger and gave the ingredients their own list.\n\n- Larger text\n- Clear list\n- Dark mode")
        old = self.new_chat("Plan the garden", 60 * 26)
        for i in range(130):
            old.row("user" if i % 2 == 0 else "assistant", f"Garden note {i + 1}")
        old.at = now(60 * 26)
        broken = self.new_chat("Sort the photos", 60 * 24 * 4)
        broken.say("user", "Sort the photos by year.")
        broken.say("error", "The folder was not found.")
        broken.failed, broken.at = True, now(60 * 24 * 4)
        page.agent, old.agent, broken.agent = "theo", "ben", "nora"
        page.unread = time.time()
        page.project = fake_files.HOME
        self.bots = [{"name": "lena", "display_name": "Lena", "description": "Plans the week"},
                     {"name": "tom", "display_name": "Tom", "description": "Looks after the website"},
                     {"name": "nora", "display_name": "Nora", "description": "Sorts the photos", "avatar": {"kind": "icon", "pose": "pose-3", "bg": "#21a5de"}},
                     {"name": "ben", "display_name": "Ben", "description": "Has a picture of his own", "avatar": {"kind": "image", "v": 1}}]
        for bot in self.bots:
            bot["chat"] = self.new_chat(bot["display_name"], 30, key="member-" + bot["name"]).key

        self.seed_workers()

    def seed_workers(self):
        """A conductor with its workers in every state, one worker whose conductor is closed, and a session a bot opened."""
        boss = self.new_chat("Plan the party", 60 * 30)
        boss.say("user", "Plan the party with your crew.")
        boss.say("assistant", "Two workers are on it.")
        self.chats["member-lena"].marks = {"mode": "member", "bot_sessions_listed": False}
        for title, agent, marks in (
                ("Write the invitations", "worker", {"crew_root": boss.key}), ("Order the cake", "nora", {"crew_root": boss.key}),
                ("Choose the music", "tom", {"crew_root": boss.key, "interrupted": True}),
                ("Left over worker", "worker", {"crew_root": "chat-closed"}), ("Shopping list for Lena", "worker", {"mate_root": "member-lena"})):
            chat = self.new_chat(title, 60 * 28)
            chat.agent, chat.marks = agent, marks
            chat.say("user", title)
            chat.say("assistant", "I am on it.")
            chat.at = now(60 * 28)
        boss.agent, boss.marks, boss.at = "conductor", {"crew_mode_root": True}, now(60 * 30)

    def new_chat(self, title="", minutes_ago=0, key=None):
        key = key or f"chat-{len(self.chats) + 1}-{secrets.token_hex(3)}"
        chat = self.chats[key] = Chat(self, key, title, minutes_ago)
        return chat

    def send(self, kind, data):
        for ws in list(self.sockets):
            if not ws.closed:
                asyncio.ensure_future(quiet(ws.send_str(json.dumps({"type": kind, "data": data}))))

    def push_chats(self):
        self.send("slots", self.list())

    def list(self):
        return [c.summary() for c in self.chats.values()]


async def quiet(awaitable):
    try:
        await awaitable
    except Exception:  # noqa: BLE001 - a socket that just closed
        pass


# Sign-in -----------------------------------------------------------------


def set_pair(response, world, device):
    port = response_port(response)
    pair = world.devices[device]
    response.headers.add("Set-Cookie", f"mc_token_{port}={world.name}.{device}.{pair['access']}; HttpOnly; Max-Age={world.flags.get('access_age', 72000)}; Path=/; SameSite=Lax")
    response.headers.add("Set-Cookie", "mc_token=; Max-Age=0; Path=/")
    response.headers.add("Set-Cookie", f"mc_refresh_{port}={world.name}.{device}.{pair['refresh']}; HttpOnly; Max-Age=2592000; Path=/api/auth; SameSite=Lax")
    return response


def response_port(_):
    return PORT


def cookie(request, prefix):
    for name, value in request.cookies.items():
        if name.startswith(prefix) and value.count(".") == 2:
            name, device, secret = value.split(".")
            world = WORLDS.get(name)
            if world and device in world.devices:
                return world, device, secret
    return None, None, None


def error(status, code, message=None):
    return web.json_response({"error": message or code, "code": code}, status=status)


def door(request):
    """The pretend Cloudflare Access: everything on `localhost` needs its cookie."""
    if not request.host.startswith("localhost") or request.path.startswith("/cdn-cgi/"):
        return None
    ticket = request.cookies.get("CF_Authorization")
    if ticket in PASSES:
        world, _, _ = cookie(request, "mc_token")
        PASSES[ticket].add(world.name if world else request.query.get("token", ""))
        return None
    login = f"http://127.0.0.1:{PORT}/cdn-cgi/access/login/localhost?redirect_url={request.path}"
    return web.Response(status=302, text="<html>302 Found</html>", content_type="text/html", headers={
        "Location": login, "Set-Cookie": "CF_AppSession=x; Path=/; HttpOnly",
        "WWW-Authenticate": f'Cloudflare-Access resource_metadata="http://localhost:{PORT}/.well-known/cloudflare-access-protected-resource{request.path}"'})


async def login_page(request):
    target = request.query.get("redirect_url", "/")
    return web.Response(content_type="text/html", text=f"""<!doctype html><meta name=viewport content="width=device-width">
<title>Sign in</title><body style="font:18px -apple-system;padding:32px"><h2>Example domain</h2>
<p>Test page that stands in for the domain's own sign-in.</p>
<p><a id=go style="font-size:22px" href="http://localhost:{PORT}/cdn-cgi/access/authorized?to={target}">Let me in</a></p>
<p><a href="/cdn-cgi/access/denied">Use a wrong account</a></p>""")


async def denied_page(_):
    return web.Response(status=403, content_type="text/html", text="<h2>That account does not have access.</h2>")


async def authorized(request):
    ticket = "pass-" + secrets.token_hex(8)
    PASSES[ticket] = set()
    raise web.HTTPFound(request.query.get("to", "/"), headers={"Set-Cookie": f"CF_Authorization={ticket}; Path=/; HttpOnly"})


async def index(request):
    token = request.query.get("token", "")
    page = web.Response(text="<!doctype html><title>Pretend dashboard</title>", content_type="text/html")
    if not token or token.startswith("expired"):
        return page
    world = WORLDS.setdefault(token, World(token)) if token not in WORLDS else WORLDS[token]
    device = secrets.token_hex(4)
    world.devices[device] = {"access": secrets.token_hex(8), "refresh": secrets.token_hex(8), "old": None}
    return set_pair(page, world, device)


async def refresh(request):
    world, device, secret = cookie(request, "mc_refresh")
    if not world:
        return error(401, "invalid_refresh")
    world.counts["refresh"] += 1
    pair = world.devices[device]
    if secret != pair["refresh"]:
        # A lost answer may be asked for again for a minute; later the old cookie ends the sign-in.
        if not (pair["old"] and pair["old"][0] == secret and time.time() - pair["old"][1] < 60):
            del world.devices[device]
            return error(401, "refresh_chain_revoked")
    else:
        pair.update(old=(secret, time.time()), access=secrets.token_hex(8), refresh=secrets.token_hex(8))
        world.flags.pop("access_age", None)
    if world.flags.pop("lose_refresh", None):
        request.transport.close()
        return web.Response()
    return set_pair(web.json_response({"session_exp": time.time() + 72000, "refresh_exp": time.time() + 2592000}), world, device)


async def logout(request):
    world, device, _ = cookie(request, "mc_token")
    world.counts["logout"] += 1
    del world.devices[device]
    return web.json_response({"logged_out": True})


@web.middleware
async def gate(request, handler):
    if request.path.startswith("/__test/"):
        return await handler(request)
    blocked = door(request)
    if blocked is not None:
        return blocked
    if request.path.startswith("/cdn-cgi/") or request.path == "/":
        return await handler(request)
    world, device, secret = cookie(request, "mc_token")
    known = world or cookie(request, "mc_refresh")[0]
    if known and time.time() < known.down_until:
        return web.Response(status=502, text="<html>502 Bad gateway</html>", content_type="text/html")
    if request.path == "/api/auth/refresh":
        return await handler(request)
    if not world or secret != world.devices[device]["access"]:
        return error(403, "forbidden", "Token required")
    request["world"], request["device"] = world, device
    if world.flags.get("incompatible") and request.path == "/api/chat/slots":
        return web.json_response({"conversations": []})
    return await handler(request)


# Chats ------------------------------------------------------------------


def chat_of(request):
    chat = request["world"].chats.get(request.match_info["slot"])
    if chat is None:
        raise web.HTTPNotFound(text=json.dumps({"error": "not found", "code": "slot_not_found"}), content_type="application/json")
    return chat


async def version(request):
    return web.json_response({"version": request["world"].flags.get("version", VERSION), "pane_relay_protocol": 1})


async def me(request):
    return web.json_response({"user_id": "test", "owner_ok": True, "session_exp": time.time() + 72000, "refresh_exp": time.time() + 2592000})


async def chats(request):
    rows = request["world"].list()
    # As on the real server: without `crew=all` the workers are left out.
    return web.json_response(rows if request.query.get("crew") == "all" else [r for r in rows if not r.get("crew_root")])


async def create(request):
    chat = request["world"].new_chat()
    request["world"].push_chats()
    return web.json_response(chat.summary())


async def detail(request):
    before = request.query.get("before")
    return web.json_response(chat_of(request).detail(int(request.query.get("limit", 100)), int(before) if before else None))


async def send(request):
    world, body = request["world"], await request.json()
    chat = world.chats.get(body.get("slot"))
    if chat is None:
        return error(404, "slot_not_found")
    world.counts["sends"] += 1
    text, meta = body.get("message", ""), body.get("meta") or {}
    if chat.approval and not chat.approval[1].done():
        chat.approval[1].set_result("rejected")
    if chat.running:
        entry = {"id": "q-" + secrets.token_hex(3), "content": text, "meta": meta}
        chat.queue.append(entry)
        world.send("queue_push", {"slot": chat.key, "id": entry["id"]})
        answer = {"ok": True, "queued": True, "queue_id": entry["id"]}
    else:
        answer = {"ok": True, "slot": chat.key, "mid": chat.start(text, meta)["meta"]["mid"]}
    if world.flags.pop("lose_send", None):
        request.transport.close()
    return web.json_response(answer)


async def stop(request):
    chat = chat_of(request)
    if chat.running and chat.task:
        chat.stopping = True
        chat.world.push_chats()
        await asyncio.sleep(0.4)
        chat.approval = chat.question = None
        chat.task.cancel()
    return web.json_response({"ok": True})


async def crew(request):
    """Who works for a conductor or a bot: `dashboard/handlers/crew_workers.py`. One is finished, one works on another computer."""
    root = chat_of(request)
    if not root.marks.get("crew_mode_root") and root.marks.get("mode") != "member":
        return error(404, "not_crew_mode_root", "this session is not a conductor mode root or a Bot")
    if request["world"].flags.get("no_crew"):
        return error(404, "not_found")
    request["world"].counts["crew"] = request["world"].counts.get("crew", 0) + 1

    def row(key, title, group, summary, **more):
        return {"key": key, "title": title, "agent": "", "status": "idle", "group": group, "last_activity": "", "created_at": 0, "ledger_item": "",
                "summary": summary, "created_by": root.key, "dispatched_by": root.key, "approval": None, **more}
    rows = []
    for chat in request["world"].chats.values():
        if root.key not in (chat.marks.get("crew_root"), chat.marks.get("mate_root")):
            continue
        group = "approval" if chat.approval else "working" if chat.running else "interrupted" if chat.marks.get("interrupted") else "with_conductor"
        said = {"approval": "Wants to install the formatter", "interrupted": "The last turn got no reply"}.get(group) or chat.summary()["last_message"]
        rows.append(row(chat.key, chat.title, group, said, agent=chat.agent, last_activity=chat.at))
    if root.marks.get("crew_mode_root"):
        rows += [row("chat-done", "Find a date", "done", "Saturday", status="closed"),
                 row("remote-1", "Print the menu", "waiting", "Starts when the cake is ordered", remote_crew="Alex-Mini")]
    return web.json_response({"root": root.key, "workers": rows, "closed_omitted": 1 if root.marks.get("crew_mode_root") else 0})


async def approve(request):
    chat, body = chat_of(request), await request.json()
    row = next((r for r in chat.rows if r["meta"]["mid"] == body.get("request_mid")), None)
    if not chat.approval or chat.approval[0] != body.get("request_id") or row is None or chat.approval[1].done():
        return error(404, "approval_not_pending", "no pending approval")
    if body.get("action") not in ("approved", "rejected_once") or body.get("origin") != "native":
        return error(400, "invalid_approval_target")
    chat.approval[1].set_result(body["action"])
    return web.json_response({"ok": True})


async def questions(request):
    cards = [c.question[2] for c in request["world"].chats.values() if c.question]
    return web.json_response({"pending": cards, "resolved": {}})


async def answer(request):
    body = await request.json()
    for chat in request["world"].chats.values():
        if chat.question and chat.question[0] == request.match_info["ask_id"]:
            if not body.get("dismissed") and not body.get("answers"):
                return error(400, "invalid_answers")
            chat.question[1].set_result(body.get("answers") or {})
            return web.json_response({"ok": True})
    return error(404, "question_not_found")


async def upload(request):
    field = await (await request.multipart()).next()
    path = f"/fake/uploads/{secrets.token_hex(16)}_{field.filename}"
    request["world"].uploads[path] = bytes(await field.read())
    return web.json_response({"paths": [path]})


async def members(request):
    world = request["world"]
    rows = []
    for bot in world.bots:
        chat = world.chats[bot["chat"]]
        summary = chat.summary()
        rows.append({"avatar": {"kind": "ghost"}, **bot, "slug": bot["name"], "running": chat.running, "slot_key": chat.key, "last_message": summary["last_message"],
                     "last_active_ts": datetime.fromisoformat(chat.at).timestamp()})
    return web.json_response({"members": rows})


async def bot_picture(request):
    if request.match_info["name"] != "ben":
        return error(404, "avatar_not_found")
    side = 48
    rows = b"".join(b"\0" + b"".join(bytes((255, 120 + 2 * x, 40 + 3 * y)) for x in range(side)) for y in range(side))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    head = struct.pack(">IIBBBBB", side, side, 8, 2, 0, 0, 0)
    return web.Response(body=b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""), content_type="image/png")


async def thread(request):
    for bot in request["world"].bots:
        if bot["name"] == request.match_info["slug"]:
            return web.json_response({"slot_key": bot["chat"], "slug": bot["name"], "member": bot["name"]})
    return error(404, "member_not_found")


async def theme(request):
    return web.json_response({"mode": "", "schedule_light": "", "schedule_dark": "", "color": "dracula", "language": "", "onboarded": True, **request["world"].theme})


OWN_THEME = {"slug": "beach", "name": "Beach", "dark": {"--bg": "#102a33", "--accent": "#ffb347", "--muted": "#2f5d6b"},
             "light": {"--bg": "#fff8ec", "--accent": "#ffb347"}}


async def search(request):
    word = request.query.get("q", "").lower()
    keys = [c.key for c in request["world"].chats.values() if any(word in r["content"].lower() for r in c.rows if r["role"] in ("user", "assistant"))]
    return web.json_response({"results": [{"key": "dashboard:" + k, "title": "", "hits": []} for k in keys], "agents": []})


async def system(_):
    return web.json_response({"hostname": "Alex-Mac.local", "cpu_count": 8})


async def themes(_):
    return web.json_response({"themes": [{"slug": "beach", "name": "Beach", "emoji": "🏖️", "source": "local", "official": False}]})


async def own_theme(request):
    return web.json_response(OWN_THEME) if request.match_info["slug"] == "beach" else error(404, "not_found")


async def live(request):
    world = request["world"]
    origin = request.headers.get("Origin", "")
    # Only compared, never called.
    if origin != f"http://{request.host}":  # nosemgrep: python.django.security.injection.tainted-url-host.tainted-url-host
        return error(403, "bad_origin")
    ws = web.WebSocketResponse()
    await ws.prepare(request)
    world.counts["connects"] += 1
    world.counts["ws_origin"] = origin
    world.sockets[ws] = request["device"]
    await ws.send_str(json.dumps({"type": "slots", "data": world.list(), "yolo": False, "slotsPartial": False}))
    await ws.send_str(json.dumps({"type": "an_event_from_the_future", "data": {"slot": 7}}))

    async def beat():
        while not ws.closed:
            await asyncio.sleep(5)
            await quiet(ws.send_str(json.dumps({"type": "dashboard", "data": {}})))

    task = asyncio.create_task(beat())
    try:
        async for message in ws:
            if message.type == WSMsgType.ERROR:
                break
    finally:
        task.cancel()
        world.sockets.pop(ws, None)
    return ws


# Test controls ------------------------------------------------------------


async def control(request):
    """drop, down?seconds=, expire-door, expire-access, revoke, lose-send, lose-refresh, incompatible, no-crew, no-tree, set-version?to=, set-theme?color=&mode=, worker-asks?title=, worker-works?title=,
    allow, deny, age-access, state."""
    name, action = request.match_info["world"], request.match_info["action"]
    world = WORLDS.get(name)
    if world is None:
        return error(404, "no such world")
    if action == "down":
        world.down_until = time.time() + float(request.query.get("seconds", 5))
    if action == "expire-door":
        for ticket in [t for t, used in PASSES.items() if name in used]:
            del PASSES[ticket]
    if action == "expire-access":
        for pair in world.devices.values():
            pair["access"] = secrets.token_hex(8)
    if action == "revoke":
        world.devices.clear()
    if action == "age-access":
        world.flags["access_age"] = 30
    if action in ("lose-send", "lose-refresh", "incompatible", "no-crew", "no-tree"):
        world.flags[action.replace("-", "_")] = request.query.get("on", "1") == "1"
    if action == "set-version":
        world.flags["version"] = request.query["to"]
    if action == "worker-asks":
        # Not from the start, so the other tests see a list that waits for nothing.
        for chat in world.chats.values():
            if chat.title == request.query.get("title", "Order the cake"):
                chat.start("please allow", {})
    if action == "worker-works":
        for chat in world.chats.values():
            if chat.title == request.query.get("title", "Write the invitations"):
                chat.start("slow", {})
    if action == "set-theme":
        world.theme = dict(request.query)
    if action in ("allow", "deny"):
        for chat in world.chats.values():
            if chat.approval:
                chat.approval[1].set_result("approved" if action == "allow" else "rejected_once")
    if action in ("drop", "down", "expire-door", "expire-access", "revoke"):
        for ws in list(world.sockets):
            await quiet(ws.close())
    texts = [r["content"] for c in world.chats.values() for r in c.rows if r["role"] == "user"]
    return web.json_response({**world.counts, "devices": len(world.devices), "user_messages": texts[-20:], "uploads": len(world.uploads)})


def app():
    app = web.Application(middlewares=[gate], client_max_size=200 << 20)
    route = app.router
    route.add_get("/", index)
    route.add_get("/cdn-cgi/access/login/{host}", login_page)
    route.add_get("/cdn-cgi/access/denied", denied_page)
    route.add_get("/cdn-cgi/access/authorized", authorized)
    route.add_get("/api/version", version)
    route.add_get("/api/config/theme", theme)
    route.add_get("/api/themes", themes)
    route.add_get("/api/sessions/search/messages", search)
    route.add_get("/api/system", system)
    route.add_get("/api/themes/{slug}", own_theme)
    route.add_get("/api/auth/me", me)
    route.add_post("/api/auth/refresh", refresh)
    route.add_post("/api/auth/logout", logout)
    route.add_get("/api/ws", live)
    route.add_get("/api/chat/slots", chats)
    route.add_post("/api/chat/slots", create)
    route.add_get("/api/chat/slots/{slot}", detail)
    route.add_post("/api/chat/slots/{slot}/stop", stop)
    route.add_get("/api/chat/slots/{slot}/crew-workers", crew)
    route.add_post("/api/chat/slots/{slot}/approve", approve)
    route.add_post("/api/chat", send)
    route.add_post("/api/upload/file", upload)
    route.add_get("/api/file-raw", fake_files.raw)
    route.add_get("/api/file-read", fake_files.read)
    route.add_get("/api/file-download", fake_files.download)
    route.add_post("/api/file-kinds", fake_files.kinds)
    route.add_get("/api/project/session-files", fake_files.session_files)
    route.add_get("/api/project/session-file-diff", fake_files.session_file_diff)
    route.add_get("/api/project/tree", fake_files.tree)
    route.add_get("/api/ask-question/pending", questions)
    route.add_post("/api/ask-question/{ask_id}/answer", answer)
    route.add_get("/api/members", members)
    route.add_get("/api/agents/{name}/avatar", bot_picture)
    route.add_post("/api/members/{slug}/thread", thread)
    route.add_route("*", "/__test/{world}/{action}", control)
    return app


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=5610)
    PORT = parser.parse_args().port
    web.run_app(app(), host="127.0.0.1", port=PORT, print=None)
