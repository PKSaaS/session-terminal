#!/usr/bin/env python3
"""Session Terminal: a terminal with a sidebar of every past Claude Code chat.

Standard library only. Serves a page on 127.0.0.1 that holds real terminals
(xterm.js in the browser, a pty per terminal here) and lists the chats that
Claude Code already saves under ~/.claude/projects.

Terminals live in this server process, not in the window: closing the window
keeps them running, and reopening it shows them again.
"""

import base64
import errno
import fcntl
import hashlib
import json
import os
import pty
import re
import secrets
import signal
import struct
import sys
import termios
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

HOST = "127.0.0.1"
PORT = int(os.environ.get("SESSION_TERMINAL_PORT", "47321"))
HOME = Path.home()
PROJECTS = HOME / ".claude" / "projects"
STATE = HOME / ".session-terminal"
STATIC = Path(__file__).resolve().parent / "static"
PROJECTS = Path(os.environ.get("CLAUDE_PROJECTS_DIR") or PROJECTS)
SHELL = os.environ.get("SHELL") or "/bin/zsh"
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
SCROLLBACK_BYTES = 2 * 1024 * 1024
HEAD_BYTES = 2 * 1024 * 1024
TAIL_CHUNK = 1024 * 1024
TAIL_MAX = 32 * 1024 * 1024
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def log(msg):
    print(time.strftime("%H:%M:%S"), msg, flush=True)


# ---------------------------------------------------------------- state files

def load_token():
    STATE.mkdir(mode=0o700, exist_ok=True)
    os.chmod(STATE, 0o700)  # a launcher may have created it with wider access
    path = STATE / "token"
    if path.exists():
        token = path.read_text().strip()
        if token:
            return token
    token = secrets.token_urlsafe(32)
    path.write_text(token)
    os.chmod(path, 0o600)
    return token


TOKEN = load_token()
META_PATH = STATE / "meta.json"
META_LOCK = threading.Lock()


def load_meta():
    try:
        meta = json.loads(META_PATH.read_text())
    except (OSError, ValueError):
        meta = {}
    meta.setdefault("pins", [])
    meta.setdefault("names", {})
    return meta


def write_private(path, text):
    """Write a state file only this user can read (it can hold chat titles)."""
    tmp = path.with_suffix(".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as fh:
        fh.write(text)
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def save_meta(meta):
    write_private(META_PATH, json.dumps(meta, indent=1))


# ------------------------------------------------------------ session index

INDEX_PATH = STATE / "index.json"
INDEX_LOCK = threading.Lock()


def load_index():
    try:
        return json.loads(INDEX_PATH.read_text())
    except (OSError, ValueError):
        return {}


INDEX = load_index()


def prompt_text(message):
    """The text a person typed, or None for tool results and wrappers."""
    content = message.get("content") if isinstance(message, dict) else None
    if isinstance(content, str):
        text = content
    elif isinstance(content, list):
        parts = [c.get("text", "") for c in content
                 if isinstance(c, dict) and c.get("type") == "text"]
        if not parts:
            return None
        text = "\n".join(parts)
    else:
        return None
    text = text.strip()
    if not text or text.startswith("<") or text.startswith("Caveat:"):
        return None
    return text


def read_head(path):
    """cwd and first typed prompt, from the start of the file."""
    cwd, first = None, None
    with open(path, "rb") as fh:
        data = fh.read(HEAD_BYTES)
    for raw in data.split(b"\n"):
        if cwd and first:
            break
        if b'"cwd"' not in raw and b'"type":"user"' not in raw:
            continue
        try:
            obj = json.loads(raw)
        except ValueError:
            continue
        if not cwd and isinstance(obj.get("cwd"), str):
            cwd = obj["cwd"]
        if (not first and obj.get("type") == "user" and not obj.get("isMeta")
                and not obj.get("isSidechain")):
            first = prompt_text(obj.get("message"))
    return cwd, first


def read_titles(path, size):
    """Latest custom title and latest AI title, reading backwards from the end."""
    custom, ai = None, None
    read = 0
    carry = b""
    with open(path, "rb") as fh:
        pos = size
        while pos > 0 and read < TAIL_MAX and not (custom and ai):
            step = min(TAIL_CHUNK, pos)
            pos -= step
            fh.seek(pos)
            chunk = fh.read(step) + carry
            read += step
            lines = chunk.split(b"\n")
            carry = lines[0] if pos > 0 else b""
            body = lines[1:] if pos > 0 else lines
            for raw in reversed(body):
                if custom and ai:
                    break
                if not custom and b'"custom-title"' in raw:
                    try:
                        custom = json.loads(raw).get("customTitle")
                    except ValueError:
                        pass
                elif not ai and b'"ai-title"' in raw:
                    try:
                        ai = json.loads(raw).get("aiTitle")
                    except ValueError:
                        pass
    return custom, ai


def describe(path, st):
    cwd, first = read_head(path)
    custom, ai = read_titles(path, st.st_size)
    return {
        "id": path.stem,
        "file": str(path),
        "cwd": cwd,
        "first": (first or "")[:300],
        "custom": custom,
        "ai": ai,
        "mtime": st.st_mtime,
        "size": st.st_size,
    }


def scan_sessions():
    """All saved chats, newest first. Unchanged files come from the cache."""
    found = {}
    if PROJECTS.is_dir():
        for project in PROJECTS.iterdir():
            if not project.is_dir():
                continue
            for path in project.glob("*.jsonl"):
                if not UUID_RE.match(path.stem):
                    continue
                try:
                    st = path.stat()
                except OSError:
                    continue
                cached = INDEX.get(str(path))
                if cached and cached["mtime"] == st.st_mtime and cached["size"] == st.st_size:
                    found[str(path)] = cached
                    continue
                try:
                    found[str(path)] = describe(path, st)
                except OSError as exc:
                    log(f"skip {path}: {exc}")
    with INDEX_LOCK:
        INDEX.clear()
        INDEX.update(found)
        try:
            write_private(INDEX_PATH, json.dumps(INDEX))
        except OSError as exc:
            log(f"index not saved: {exc}")
    sessions = [s for s in found.values()
                if (s["first"] or s["ai"] or s["custom"])
                and not (s["cwd"] or "").startswith(("/private/var/folders", "/var/folders"))]
    sessions.sort(key=lambda s: s["mtime"], reverse=True)
    return sessions


def search_sessions(query):
    """Ids of chats whose typed or answered text contains the query."""
    needle = query.lower().encode()
    hits = []
    with INDEX_LOCK:
        items = list(INDEX.values())
    for item in items:
        try:
            with open(item["file"], "rb") as fh:
                for raw in fh:
                    if (b'"type":"user"' in raw or b'"type":"assistant"' in raw) \
                            and needle in raw.lower():
                        hits.append(item["id"])
                        break
        except OSError:
            continue
    return hits


# ----------------------------------------------------------------- terminals

class Term:
    def __init__(self, kind, cwd, session_id=None, label=""):
        self.id = uuid.uuid4().hex[:12]
        self.kind = kind
        self.cwd = cwd
        self.session_id = session_id
        self.label = label
        self.created = time.time()
        self.alive = True
        self.exit_code = None
        self.buf = bytearray()
        self.lock = threading.Lock()
        self.clients = set()

        if kind == "shell":
            argv = [SHELL, "-l", "-i"]
        elif kind == "resume":
            argv = [SHELL, "-l", "-i", "-c",
                    f"command claude --resume {session_id}; exec {SHELL} -l -i"]
        else:  # new chat with a known id, so the sidebar can link it
            argv = [SHELL, "-l", "-i", "-c",
                    f"command claude --session-id {session_id}; exec {SHELL} -l -i"]

        env = {k: v for k, v in os.environ.items()
               if not k.startswith(("CLAUDECODE", "CLAUDE_CODE_"))}
        env.update(TERM="xterm-256color", COLORTERM="truecolor",
                   TERM_PROGRAM="SessionTerminal")
        env.setdefault("LANG", "en_US.UTF-8")

        pid, fd = pty.fork()
        if pid == 0:
            try:
                os.chdir(cwd)
                os.execvpe(argv[0], argv, env)
            finally:
                os._exit(127)
        self.pid, self.fd = pid, fd
        self.resize(120, 32)
        threading.Thread(target=self._pump, daemon=True).start()

    def resize(self, cols, rows):
        try:
            fcntl.ioctl(self.fd, termios.TIOCSWINSZ,
                        struct.pack("HHHH", max(rows, 2), max(cols, 10), 0, 0))
        except OSError:
            pass

    def write(self, data):
        if self.alive:
            try:
                os.write(self.fd, data)
            except OSError:
                pass

    def _pump(self):
        while True:
            try:
                data = os.read(self.fd, 65536)
            except OSError as exc:
                if exc.errno == errno.EINTR:
                    continue
                data = b""
            if not data:
                break
            self._emit(data)
        try:
            _, status = os.waitpid(self.pid, 0)
            self.exit_code = os.waitstatus_to_exitcode(status)
        except ChildProcessError:
            pass
        self.alive = False
        self._emit(b"\r\n\x1b[2m[session ended]\x1b[0m\r\n")
        try:
            os.close(self.fd)
        except OSError:
            pass

    def _emit(self, data):
        with self.lock:
            self.buf += data
            if len(self.buf) > SCROLLBACK_BYTES:
                del self.buf[: len(self.buf) - SCROLLBACK_BYTES]
            clients = list(self.clients)
        for client in clients:
            if not client.send(data, opcode=2):
                with self.lock:
                    self.clients.discard(client)

    def attach(self, client):
        with self.lock:
            snapshot = bytes(self.buf)
            self.clients.add(client)
        if snapshot:
            client.send(snapshot, opcode=2)

    def detach(self, client):
        with self.lock:
            self.clients.discard(client)

    def kill(self):
        if self.alive:
            try:
                os.killpg(self.pid, signal.SIGHUP)
            except OSError:
                pass

    def info(self):
        return {"id": self.id, "kind": self.kind, "cwd": self.cwd,
                "session_id": self.session_id, "label": self.label,
                "alive": self.alive, "created": self.created,
                "exit_code": self.exit_code}


TERMS = {}
TERMS_LOCK = threading.Lock()


def create_term(body):
    kind = body.get("kind")
    cwd = os.path.expanduser(body.get("cwd") or str(HOME))
    if not os.path.isdir(cwd):
        raise ValueError(f"folder not found: {cwd}")
    session_id = body.get("session_id")
    if kind == "resume":
        if not session_id or not UUID_RE.match(session_id):
            raise ValueError("bad session id")
        with TERMS_LOCK:  # never run two Claudes on one chat
            for term in TERMS.values():
                if term.alive and term.session_id == session_id:
                    return term
    elif kind == "new":
        session_id = str(uuid.uuid4())
    elif kind == "shell":
        session_id = None
    else:
        raise ValueError("kind must be resume, new or shell")
    term = Term(kind, cwd, session_id, str(body.get("label") or "")[:200])
    with TERMS_LOCK:
        TERMS[term.id] = term
    log(f"start {kind} {term.id} in {cwd}")
    return term


# ----------------------------------------------------------------- websocket

class WSClient:
    def __init__(self, handler):
        self.sock = handler.connection
        self.rfile = handler.rfile
        self.lock = threading.Lock()
        self.open = True

    def send(self, payload, opcode=1):
        if not self.open:
            return False
        if isinstance(payload, str):
            payload = payload.encode()
        n = len(payload)
        if n < 126:
            header = struct.pack("!BB", 0x80 | opcode, n)
        elif n < 65536:
            header = struct.pack("!BBH", 0x80 | opcode, 126, n)
        else:
            header = struct.pack("!BBQ", 0x80 | opcode, 127, n)
        try:
            with self.lock:
                self.sock.sendall(header + payload)
            return True
        except OSError:
            self.open = False
            return False

    def _read(self, n):
        data = self.rfile.read(n)
        if len(data) < n:
            raise ConnectionError
        return data

    def recv(self):
        """Next complete text or binary message, or None when closed."""
        message, first_op = b"", None
        while True:
            b1, b2 = self._read(2)
            fin, opcode = b1 & 0x80, b1 & 0x0F
            n = b2 & 0x7F
            if n == 126:
                n = struct.unpack("!H", self._read(2))[0]
            elif n == 127:
                n = struct.unpack("!Q", self._read(8))[0]
            mask = self._read(4) if b2 & 0x80 else None
            payload = self._read(n)
            if mask:
                key = (mask * (n // 4 + 1))[:n]
                payload = (int.from_bytes(payload, "big") ^
                           int.from_bytes(key, "big")).to_bytes(n, "big")
            if opcode == 8:
                self.send(b"", opcode=8)
                return None
            if opcode == 9:
                self.send(payload, opcode=10)
                continue
            if opcode == 10:
                continue
            if opcode in (1, 2):
                first_op, message = opcode, payload
            else:
                message += payload
            if fin:
                return message


# ------------------------------------------------------------------- http

class Handler(BaseHTTPRequestHandler):
    server_version = "SessionTerminal/1"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    # -- helpers
    def origin_ok(self):
        origin = self.headers.get("Origin")
        return origin in (None, f"http://{HOST}:{PORT}", f"http://localhost:{PORT}")

    def authed(self, query=None):
        token = self.headers.get("X-Token") or (query or {}).get("token", [""])[0]
        return secrets.compare_digest(token or "", TOKEN) and self.origin_ok()

    def reply(self, status, body, ctype="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.end_headers()
        self.wfile.write(data)

    def body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(n) or b"{}") if n else {}

    # -- routes
    def do_GET(self):
        url = urlparse(self.path)
        query = parse_qs(url.query)
        if url.path == "/health":
            return self.reply(200, {"ok": True})
        if url.path in ("/", "/index.html"):
            return self.reply(200, (STATIC / "index.html").read_bytes(),
                              "text/html; charset=utf-8")
        if url.path.startswith("/vendor/"):
            name = url.path[len("/vendor/"):]
            types = {".js": "text/javascript", ".css": "text/css"}
            ext = os.path.splitext(name)[1]
            path = STATIC / "vendor" / name
            if "/" in name or ext not in types or not path.is_file():
                return self.reply(404, {"error": "not found"})
            return self.reply(200, path.read_bytes(), types[ext] + "; charset=utf-8")
        if not self.authed(query):
            return self.reply(403, {"error": "forbidden"})
        if url.path == "/ws":
            return self.websocket(query)
        if url.path == "/api/sessions":
            meta = load_meta()
            return self.reply(200, {"sessions": scan_sessions(), "meta": meta,
                                    "home": str(HOME)})
        if url.path == "/api/search":
            q = query.get("q", [""])[0].strip()
            return self.reply(200, {"ids": search_sessions(q) if len(q) >= 2 else []})
        if url.path == "/api/terms":
            with TERMS_LOCK:
                terms = [t.info() for t in TERMS.values()]
            return self.reply(200, {"terms": terms})
        return self.reply(404, {"error": "not found"})

    def do_POST(self):
        url = urlparse(self.path)
        if not self.authed():
            return self.reply(403, {"error": "forbidden"})
        try:
            body = self.body()
        except ValueError:
            return self.reply(400, {"error": "bad json"})
        if url.path == "/api/terms":
            try:
                return self.reply(200, create_term(body).info())
            except (ValueError, OSError) as exc:
                return self.reply(400, {"error": str(exc)})
        if url.path == "/api/meta":
            with META_LOCK:
                meta = load_meta()
                sid = body.get("id", "")
                if not UUID_RE.match(sid):
                    return self.reply(400, {"error": "bad id"})
                if "pinned" in body:
                    pins = [p for p in meta["pins"] if p != sid]
                    if body["pinned"]:
                        pins.insert(0, sid)
                    meta["pins"] = pins
                if "name" in body:
                    name = str(body["name"] or "").strip()[:120]
                    if name:
                        meta["names"][sid] = name
                    else:
                        meta["names"].pop(sid, None)
                save_meta(meta)
            return self.reply(200, meta)
        return self.reply(404, {"error": "not found"})

    def do_DELETE(self):
        url = urlparse(self.path)
        if not self.authed():
            return self.reply(403, {"error": "forbidden"})
        m = re.match(r"^/api/terms/([0-9a-f]{12})$", url.path)
        if not m:
            return self.reply(404, {"error": "not found"})
        with TERMS_LOCK:
            term = TERMS.pop(m.group(1), None)
        if term:
            term.kill()
        return self.reply(200, {"ok": True})

    def websocket(self, query):
        term = TERMS.get(query.get("term", [""])[0])
        key = self.headers.get("Sec-WebSocket-Key")
        if not term or not key or self.headers.get("Upgrade", "").lower() != "websocket":
            return self.reply(400, {"error": "bad upgrade"})
        accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode()).digest()).decode()
        self.send_response(101, "Switching Protocols")
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", accept)
        self.end_headers()
        self.wfile.flush()
        client = WSClient(self)
        term.attach(client)
        try:
            while True:
                msg = client.recv()
                if msg is None:
                    break
                try:
                    obj = json.loads(msg)
                except ValueError:
                    continue
                if obj.get("t") == "in":
                    term.write(str(obj.get("d", "")).encode())
                elif obj.get("t") == "resize":
                    term.resize(int(obj.get("cols", 80)), int(obj.get("rows", 24)))
        except (ConnectionError, OSError, ValueError):
            pass
        finally:
            client.open = False
            term.detach(client)
            self.close_connection = True


def main():
    signal.signal(signal.SIGCHLD, signal.SIG_DFL)
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    server.daemon_threads = True
    (STATE / f"server-{PORT}.pid").write_text(str(os.getpid()))
    log(f"Session Terminal on http://{HOST}:{PORT}")
    threading.Thread(target=scan_sessions, daemon=True).start()  # warm the index
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        with TERMS_LOCK:
            for term in TERMS.values():
                term.kill()


if __name__ == "__main__":
    sys.exit(main())
