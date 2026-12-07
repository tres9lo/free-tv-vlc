#!/usr/bin/env python3
"""
free-tv-potplayer-playlist.py — convert the Free TV (iptv-org) channel list
into a PotPlayer-friendly M3U playlist.

PotPlayer picks up standard M3U/M3U8 files when you add them as a playlist
source (Media → Open playlist → browse to the file, or drag the file onto
PotPlayer). This script downloads the iptv-org list, keeps channel logos and
group title, and writes a local .m3u8 you can point PotPlayer at.

Usage:
    python3 free-tv-potplayer-playlist.py [output.m3u8]

Default output:  ~/.local/share/free-tv/free-tv-potplayer.m3u8
"""

import os
import re
import sys
import urllib.request
from pathlib import Path

INDEX_URL = "https://iptv-org.github.io/iptv/index.m3u"
DEFAULT_OUT = Path.home() / ".local/share/free-tv/free-tv-potplayer.m3u8"

# Channels that are almost always broken (empty, localhost, example,
# pathologically-path-heavy, SRT, RTMP) — skip them so the playlist is
# usable instead of full of dead entries.
DEAD_RE = re.compile(
    r"(?i)"
    r"^(https?://|)$"
    r"|^https?://localhost"
    r"|^https?://example"
    r"|^https?://.*/[a-z0-9_-]{20,}/"
    r"|^.*\.(srt|srt2|rtmp|rtmps?)"
)


def parse_playlist(raw):
    """Parse iptv-org M3U into (extinf, url) pairs, deduped by URL."""
    channels = []
    seen = set()
    current = None
    for line in raw.splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("#EXTINF"):
            current = line
        elif line.startswith("#EXTVLCOPT") and current is not None:
            current = current + " " + line
        elif not line.startswith("#"):
            url = line.split("#", 1)[0].strip()
            if current is not None and url and url not in seen:
                if DEAD_RE.search(url):
                    current = None
                    continue
                seen.add(url)
                channels.append((current, url))
            current = None
    return channels


def fetch_index():
    req = urllib.request.Request(
        INDEX_URL,
        headers={
            "User-Agent": (
                "FreeTV-PotPlayerPlaylist/1.0 "
                "(https://github.com/tres9lo/free-tv-vlc)"
            ),
        },
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        return resp.read().decode("utf-8", "replace")


def write_m3u8(channels, out_path):
    lines = ["#EXTM3U"]
    for extinf, url in channels:
        lines.append(extinf)
        lines.append(url)
    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return out_path


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_OUT
    out.parent.mkdir(parents=True, exist_ok=True)

    print("Downloading iptv-org channel list …")
    raw = fetch_index()
    channels = parse_playlist(raw)
    print(f"Writing {len(channels)} channels → {out}")
    write_m3u8(channels, out)
    print("Done. In PotPlayer: Media → Open playlist → select the file above.")


if __name__ == "__main__":
    main()
