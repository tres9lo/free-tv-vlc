# Free TV — VLC Lua Services Discovery extension

A small VLC Lua SD extension that loads the full live TV channel list from
[iptv-org](https://iptv-org.github.io/iptv/) inside VLC's **Internet** panel.

- Assigns a node tree with one top-level node per channel category.
- Lists every parsed channel under its category.
- Fetches the list fresh each time (nothing cached by the extension).

## Install

1. Copy `freetv.lua` and `free-tv-icon.png` into VLC's Lua SD directory:

   `~/.local/share/vlc/lua/sd/`   (Linux)
   `%APPDATA%\vlc\lua\sd\`        (Windows)
   `~/Library/Application Support/org.videolan.vlc/lua/sd/` (macOS)

2. Restart VLC.

3. Open **Playlist → Internet** (or the Services Discovery panel). "Free TV"
   should appear as a service node. Open it to browse the channel list.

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

## Author

By **tres9lo** — https://github.com/tres9lo

## License

The extension code (`freetv.lua`, this README) is released under the MIT
License. The icon artwork (`free-tv-icon*.png`) is released under the Creative
Commons Attribution 4.0 International (CC BY 4.0) license.

The channel list is not part of this project; see iptv-org's own license at
https://github.com/iptv-org/iptv
