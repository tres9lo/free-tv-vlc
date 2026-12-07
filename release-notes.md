# Free TV — what's in this release

A VLC Lua Services Discovery extension that loads the full live TV channel
list from [iptv-org](https://iptv-org.github.io/iptv/) inside VLC's
**Internet** panel, plus a local web page + server and a cross-platform
installer.

## Quick start

Linux:
```bash
git clone https://github.com/tres9lo/free-tv-vlc
cd free-tv-vlc
./install.sh
```
Then restart VLC and open **Playlist → Internet → Free TV**.

macOS/Windows:
- Run the same `install.sh` from Git Bash / MSYS2 (Windows) or Terminal
  (macOS). The script detects the platform and installs the matching
  integration.

## What was added in this batch

- `install.sh`: single cross-platform installer. Detects Linux / macOS /
  Windows and branches into the matching install path. Linux: extension +
  menu entry + VLC right-click action + systemd user service + PotPlayer
  helper + generated `.m3u8`. macOS: extension + icon + Finder/Spotlight
  app bundle. Windows: extension + icon + Start-menu `.url` + batch launcher.
- `free-tv-potplayer-playlist.py`: downloads the iptv-org list, keeps
  `tvg-logo` + `group-title`, drops dead/dup/SRT/RTMP URLs, writes a local
  M3U8 PotPlayer can open as a playlist.
- `mdm_redirect_probe.py`: tiny HTTP probe that follows a redirect chain two
  ways — once preserving request identity, once resetting it — and prints the
  headers the final hop received. Useful for reproducing the MDM redirect-
  identity-loss bug with a public httpbin target.
- README updated with a PotPlayer section and cross-platform notes.
- Attribution is **tres9lo** (`https://github.com/tres9lo`) — no AI
  co-author attribution anywhere in the repo.

## Files end users touch

- `~/.local/share/vlc/lua/sd/freetv.lua` + `free-tv-icon.png` (VLC extension)
- `~/.local/share/free-tv/app.html`, `server.py`, `free-tv-icon.png`,
  `free-tv-potplayer-playlist.py`, `free-tv-potplayer.m3u8` (Linux)
- `~/.local/share/applications/free-tv.desktop` (Linux menu entry)
- `~/.local/share/applications/vlc.desktop` (Linux/VLC right-click override)
- `~/.config/systemd/user/free-tv.service` (Linux background service)
- `~/Applications/Free TV.app` (macOS launcher)
- `%APPDATA%/Microsoft/Windows/Start Menu/Programs/Free TV.url` + batch file
  (Windows)

## VLC extension internals

`freetv.lua` declares `artwork = "free-tv-icon.png"` and attribution
"By tres9lo - https://github.com/tres9lo". It parses the iptv-org M3U,
deduplicates by URL, skips SRT/RTMP and dead entries, fetches the list via
`curl` through `io.popen` (VLC Lua SD cannot read HTTPS directly), and tears
the channel tree into one group node per category.

## Attribution / license

Extension code (`freetv.lua`, `install.sh`, `free-tv-potplayer-playlist.py`,
`mdm_redirect_probe.py`, README): MIT. Icon artwork: CC BY 4.0.
Author: **tres9lo** — https://github.com/tres9lo.
