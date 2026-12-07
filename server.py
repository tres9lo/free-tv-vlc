#!/usr/bin/env python3
"""Free TV: local channel browser for VLC.

Serves a single-page UI on 127.0.0.1, downloads the complete iptv-org
channel list on every page load (with a short coalescing window so a
reload storm does not hammer GitHub), and opens channels in VLC.
"""

import json
import os
import re
import subprocess
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

INDEX_URL = "https://iptv-org.github.io/iptv/index.m3u"
HOST = "127.0.0.1"
PORT = int(os.environ.get("FREE_TV_PORT", "8765"))
BASE = os.path.dirname(os.path.abspath(__file__))
PAGE = os.path.join(BASE, "app.html")
STATE_FILE = os.path.join(BASE, "last-list.json")

ATTR = re.compile(r'([A-Za-z0-9_-]+)="([^"]*)"')
CACHE_TTL = 15  # seconds

# Channels whose stream URLs match these patterns are treated as dead
# (empty, localhost placeholders, SRT, RTMP relays) and are dropped from the
# loaded list. These are low-signal/unplayable entry types; live HLS on real
# hostnames is NOT dropped.
DEAD_URL_PATTERNS = (
    r"^$|^#|^\s*$",                                  # empty / comment
    r"^https?://(?:localhost|127\.0\.0\.1)(?:/|:|$)",  # localhost placeholder
    r"^https?://(?:example\.com|example\.org)/(?:$|comment)",  # example placeholders
    r"^https?://(.+[/\\]){3,}",                       # overly path-heavy junk
    r"^srt://",                                       # SRT — not opened through VLC's normal open
    r"^rtmp://",                                      # RTMP — almost always a dead/temporary relay in iptv-org
)
_DEAD_URL_RE = [re.compile(p, re.IGNORECASE) for p in DEAD_URL_PATTERNS]


def _dead_url(url: str) -> bool:
    if not url or not url.strip():
        return True
    return any(r.match(url) for r in _DEAD_URL_RE)

_lock = threading.Lock()
_state = {"data": None, "ts": 0.0, "stale": False, "urls": set()}


class ChannelError(Exception):
    pass


def parse_playlist(text):
    channels, pending = [], None
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("#EXTINF"):
            attrs = dict(ATTR.findall(line))
            name = line.rsplit(",", 1)[-1].strip()
            tvg_id = attrs.get("tvg-id", "")
            country = ""
            if "." in tvg_id:
                country = tvg_id.split(".", 1)[1].split("@", 1)[0].lower()
            pending = {
                "n": name,
                "g": attrs.get("group-title") or "Undefined",
                "l": attrs.get("tvg-logo") or "",
                "c": country,
            }
        elif line.startswith("#"):
            continue
        elif pending is not None:
            pending["u"] = line
            channels.append(pending)
            pending = None

    # De-duplicate by URL, then drop dead/placeholder entries.
    # NOTE: only drop URLs that are unambiguously unusable (empty, localhost
    # placeholders, SRT, RTMP relays, root paths on bare domains).  Do NOT
    # blanket-drop every http/https URL with a root path — most of the iptv-org
    # list is live HLS on CDN hostnames and must stay playable.
    seen, unique = set(), []
    for ch in channels:
        if ch["u"] in seen:
            continue
        seen.add(ch["u"])
        if _dead_url(ch["u"]):
            continue
        unique.append(ch)
    return unique


def fetch_channels():
    with _lock:
        if _state["data"] and time.time() - _state["ts"] < CACHE_TTL:
            return _state["data"]

    try:
        req = urllib.request.Request(
            INDEX_URL, headers={"User-Agent": "FreeTV/1.0 (VLC)"}
        )
        with urllib.request.urlopen(req, timeout=90) as resp:
            text = resp.read().decode("utf-8", "replace")
        channels = parse_playlist(text)
        if len(channels) < 500:
            raise ChannelError(f"only {len(channels)} channels returned")
        data = {"fetched_at": int(time.time()), "count": len(channels), "channels": channels}
        with open(STATE_FILE, "w", encoding="utf-8") as fh:
            json.dump(data, fh, separators=(",", ":"))
        with _lock:
            _state.update(
                data=data,
                ts=time.time(),
                stale=False,
                urls={ch["u"] for ch in channels},
            )
        return data
    except Exception as exc:  # network down: fall back to the last good copy
        with _lock:
            if _state["data"]:
                _state["stale"] = True
                return _state["data"]
        if os.path.exists(STATE_FILE):
            with open(STATE_FILE, encoding="utf-8") as fh:
                data = json.load(fh)
            with _lock:
                _state.update(
                    data=data,
                    ts=time.time(),
                    stale=True,
                    urls={ch["u"] for ch in data["channels"]},
                )
            return data
        raise ChannelError(str(exc)) from exc


def session_env():
    """VLC needs the graphical session variables (X cookie, Wayland, dbus).

    This service starts at login, before those are imported, so pull them
    from the running systemd --user manager instead.
    """
    env = dict(os.environ)
    try:
        out = subprocess.run(
            ["systemctl", "--user", "show-environment"],
            capture_output=True, text=True, timeout=5,
        ).stdout
    except Exception:
        return env
    for line in out.splitlines():
        key, sep, value = line.partition("=")
        if sep and key and key.isupper():
            env.setdefault(key, value)
    return env


def spawn_vlc(args):
    log_dir = os.path.join(os.path.expanduser("~/.cache"), "free-tv")
    os.makedirs(log_dir, exist_ok=True)
    with open(os.path.join(log_dir, "vlc.log"), "wb") as log:
        subprocess.Popen(
            ["vlc", "--started-from-file", *args],
            stdout=log,
            stderr=log,
            env=session_env(),
            start_new_session=True,
        )


class Handler(BaseHTTPRequestHandler):
    server_version = "FreeTV/1.0"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):  # keep the journal quiet
        pass

    def _send(self, status, body, ctype="application/json; charset=utf-8"):
        if isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path in ("/", "/index.html"):
            try:
                with open(PAGE, "rb") as fh:
                    self._send(200, fh.read(), "text/html; charset=utf-8")
            except FileNotFoundError:
                self._send(500, '{"error":"page missing"}')
            return
        if path.endswith(".png"):
            img = os.path.join(BASE, path.lstrip("/"))
            if os.path.isfile(img):
                try:
                    with open(img, "rb") as fh:
                        data = fh.read()
                    self._send(200, data, "image/png")
                except Exception as exc:
                    self._send(500, json.dumps({"error": str(exc)}).encode("utf-8"))
                return
            return
        if path == "/api/channels":
            try:
                data = fetch_channels()
            except ChannelError as exc:
                self._send(502, json.dumps({"error": str(exc)}))
                return
            data = dict(data, stale=_state["stale"])
            self._send(200, json.dumps(data, separators=(",", ":")))
            return
        if path == "/api/health":
            urls_count = len(_state["urls"]) if _state["data"] else 0
            channels_count = len(_state["data"]["channels"]) if _state["data"] and "channels" in _state["data"] else 0
            self._send(200, json.dumps({"ok": True, "count": urls_count, "channels": channels_count}))
            return
        self._send(404, '{"error":"not found"}')

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        length = int(self.headers.get("Content-Length") or 0)
        try:
            payload = json.loads(self.rfile.read(length) or b"{}")
        except ValueError:
            self._send(400, '{"ok":false,"error":"bad json"}')
            return

        if path == "/api/play":
            url = str(payload.get("url", ""))
            if not url.startswith(("http://", "https://")):
                self._send(400, '{"ok":false,"error":"invalid url"}')
                return
            fetch_channels()
            if url not in _state["urls"]:
                self._send(404, '{"ok":false,"error":"channel not in current list"}')
                return
            spawn_vlc([url])
            self._send(200, '{"ok":true}')
            return

        if path == "/api/play-all":
            try:
                data = fetch_channels()
            except ChannelError as exc:
                self._send(502, json.dumps({"ok": False, "error": str(exc)}))
                return
            cache_dir = os.path.join(os.path.expanduser("~/.cache"), "free-tv")
            os.makedirs(cache_dir, exist_ok=True)
            playlist = os.path.join(cache_dir, "all-channels.m3u")
            with open(playlist, "w", encoding="utf-8") as fh:
                fh.write("#EXTM3U\n")
                for ch in data["channels"]:
                    fh.write(f'#EXTINF:-1 group-title="{ch["g"]}",{ch["n"]}\n{ch["u"]}\n')
            spawn_vlc([playlist])
            self._send(200, '{"ok":true}')
            return

        self._send(404, '{"ok":false,"error":"not found"}')


def main():
    fetch_channels()  # warm the list so the first page load is instant
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    print(f"Free TV listening on http://{HOST}:{PORT}/", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
