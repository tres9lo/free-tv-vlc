# Free TV — VLC Lua Services Discovery extension

A small VLC Lua SD extension that loads the full live TV channel list from
[iptv-org](https://iptv-org.github.io/iptv/) inside VLC's **Internet** panel.

- Assigns a node tree with one top-level node per channel category.
- Lists every parsed channel under its category.
- Fetches the list fresh each time (nothing cached by the extension).

## Install

There are three ways to install this. Pick whichever is easiest for you —
they all end up with the same thing inside VLC.

### Option 1 — one command (recommended)

```bash
git clone https://github.com/tres9lo/free-tv-vlc
cd free-tv-vlc
./install.sh
```

The same `install.sh` works on **Linux, macOS and Windows**. It detects your
platform and sets up the matching things:

| Platform | What the script does for you |
| --- | --- |
| Linux | Installs the extension + icon, a **“Free TV” app-menu entry**, a **VLC right-click “Open Free TV channel browser” action**, the local web page + background service, and the PotPlayer playlist. No root needed. |
| macOS | Installs the extension + icon and creates **Free TV.app** in `~/Applications` (Spotlight/Launchpad launchable). |
| Windows | Installs the extension + icon, a **Start-menu “Free TV” shortcut**, and a launcher for the local page. |

Then restart VLC and open **Playlist → Internet → Free TV**.

On Windows, run it from Git Bash (MSYS2) — under WSL the script sees Linux and
installs the Linux setup instead. On macOS, run it from Terminal.

To undo everything on Linux: `./install.sh --uninstall`.

### Option 2 — copy two files (no script at all)

The extension is self-contained. If you would rather not run a script, copy
`freetv.lua` and `free-tv-icon.png` into VLC's Lua SD directory:

| OS | Folder |
| --- | --- |
| Linux | `~/.local/share/vlc/lua/sd/` |
| Windows | `%APPDATA%\vlc\lua\sd\` |
| macOS | `~/Library/Application Support/org.videolan.vlc/lua/sd/` |

Then restart VLC and open **Playlist → Internet** (or the Services Discovery
panel). "Free TV" should appear as a service node; open it to browse the
channel list.

One-file option: copying only `freetv.lua` still works — you just lose the
node artwork. A single `curl` is enough too:

```bash
mkdir -p "${XDG_DATA_HOME:-$HOME/.local/share}/vlc/lua/sd"
curl -fsSL -o "${XDG_DATA_HOME:-$HOME/.local/share}/vlc/lua/sd/freetv.lua" \
  https://raw.githubusercontent.com/tres9lo/free-tv-vlc/main/freetv.lua
```

### Option 3 — PotPlayer / another player (no VLC needed)

You do not have to use VLC. `free-tv-potplayer-playlist.py` builds one `.m3u8`
playlist file that any player can open:

```bash
python3 free-tv-potplayer-playlist.py
# writes ~/.local/share/free-tv/free-tv-potplayer.m3u8
```

Open that file in **PotPlayer** (Media → Open playlist), or in VLC, mpv, Kodi,
MPC-HC, or a TV player that accepts M3U/M3U8. Details in the
[PotPlayer](#potplayer) section below.

## Icon

`free-tv-icon.png` is the artwork referenced by the extension descriptor. VLC
uses the `artwork` field from `descriptor()` as the node icon in the Internet
panel. Drop the same image into the same folder as `freetv.lua`.

Additional sizes are provided for other uses:
- `free-tv-icon-32.png`
- `free-tv-icon-48.png`
- `free-tv-icon-64.png`
- `free-tv-icon-clean.png` (1024×1024 source)

## Source list

Channel list: https://iptv-org.github.io/iptv/index.m3u (external, provided
by the iptv-org project). The extension downloads it at runtime.

## PotPlayer

If you use PotPlayer instead of (or in addition to) VLC, there is a helper
script that turns the same iptv-org list into a PotPlayer-friendly M3U8
playlist with the same dead/dup filtering:

    python3 free-tv-potplayer-playlist.py [output.m3u8]

Default output: `~/.local/share/free-tv/free-tv-potplayer.m3u8`

In PotPlayer:
1. Media → Open playlist (or drag the `.m3u8` onto the PotPlayer window).
2. Browse the list by category; click a channel to play.

The script downloads the list fresh each run, keeps tvg-logo and group-title,
and drops empty/localhost/example/pathologically-heavy/SRT/RTMP entries so the
playlist is usable.

Note: the playlist file is a static snapshot — refresh it when channels stop
working (links rot). The Free TV web page and the VLC extension always fetch
fresh, so they are usually more up to date.

The playlist includes channels like **Misterios sin resolver**, **Pluto TV
Misterios**, **Pluto TV Misterios LatAm**, **Pluto TV Misterios Medicos**, and
the thousands of channels around them — it is the full iptv-org list, not a
small curated set.

## Redirect probe

`mdm_redirect_probe.py` is a small diagnostic that came out of debugging a
download-manager bug (see
[issue #2840](https://github.com/anefzaoui/misterdownloadmanager/issues/2840)).
It follows a redirect chain twice — once forwarding `User-Agent`/`Accept` and
once resetting them — and prints the identity the final endpoint received:

```bash
python3 mdm_redirect_probe.py

# or against any redirecting URL you control:
python3 mdm_redirect_probe.py --url "https://example.com/go/123"
```

Nothing here is needed to watch TV; it is a reference tool.

## Author

By **tres9lo** — https://github.com/tres9lo

## License

The extension code (`freetv.lua`, this README) is released under the MIT
License. The icon artwork (`free-tv-icon*.png`) is released under the Creative
Commons Attribution 4.0 International (CC BY 4.0) license.

The channel list is not part of this project; see iptv-org's own license at
https://github.com/iptv-org/iptv
