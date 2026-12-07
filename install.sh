#!/bin/bash
# Install Free TV — VLC Lua SD extension with embedded node artwork.
#
# By tres9lo — https://github.com/tres9lo
#
# Cross-platform installer for Free TV:
#   Linux  – copies the Lua SD extension + icon into VLC's lua/sd dir,
#            registers a desktop menu entry, a VLC right-click action, and a
#            systemd user service that keeps the Free TV web page running.
#   macOS  – copies the extension + icon into VLC's lua/sd dir, registers a
#            Finder/Spotlight-launchable app, and prints the URL.
#   Windows – copies the extension + icon into VLC's lua/sd dir, registers a
#            Start-menu shortcut and a VLC right-click action (.url + batch).
#
# No expert knowledge required. On Linux, just run ./install.sh and restart
# VLC. On macOS/Windows, run the matching installer from this folder.

set -euo pipefail

REPO_NAME="Free TV"
REPO_URL="https://github.com/tres9lo/free-tv-vlc"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST="127.0.0.1"
PORT="8765"

# ---------------------------------------------------------------- platform --
# One script, three platforms. Detect once here and set every path the rest of
# the script needs, so the Linux / macOS / Windows install paths below do not
# have to guess where files go.
PLATFORM="${FREE_TV_PLATFORM:-$(uname -s 2>/dev/null || echo Windows)}"
case "$PLATFORM" in
    Linux*|linux)
        PLATFORM="linux"
        VLC_SD_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/vlc/lua/sd"
        APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
        FREE_TV_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/free-tv"
        VLC_SERVICE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/free-tv.service"
        DESKTOP_FILE="$APP_DIR/free-tv.desktop"
        LOCAL_VLC_DESKTOP="$APP_DIR/vlc.desktop"
        ;;
    Darwin*|macos)
        PLATFORM="macos"
        VLC_SD_DIR="$HOME/Library/Application Support/org.videolan.vlc/lua/sd"
        APP_DIR="$HOME/Applications"
        FREE_TV_DIR="$HOME/Library/Application Support/free-tv"
        VLC_SERVICE_FILE=""
        DESKTOP_FILE="$APP_DIR/Free TV.app"
        LOCAL_VLC_DESKTOP=""
        ;;
    MINGW*|MSYS*|CYGWIN*|Windows*|windows|*)
        PLATFORM="windows"
        VLC_SD_DIR="${APPDATA:-$HOME/AppData/Roaming}/vlc/lua/sd"
        APP_DIR="${APPDATA:-$HOME/AppData/Roaming}/Microsoft/Windows/Start Menu/Programs"
        FREE_TV_DIR="${LOCALAPPDATA:-$HOME/AppData/Local}/free-tv"
        VLC_SERVICE_FILE=""
        DESKTOP_FILE="$APP_DIR/Free TV.url"
        LOCAL_VLC_DESKTOP=""
        ;;
esac

PAGE_FILE="$FREE_TV_DIR/app.html"
SERVER_FILE="$FREE_TV_DIR/server.py"
ICON_FILE="$FREE_TV_DIR/free-tv-icon.png"
POTPLAYER_PLAYLIST="$FREE_TV_DIR/free-tv-potplayer.m3u8"

RED='\033[1;31m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
CYAN='\033[1;36m'
NC='\033[0m'

say() { printf "${GREEN}✓${NC} %s\n" "$1"; }
warn() { printf "${YELLOW}⚠${NC} %s\n" "$1"; }
info() { printf "${CYAN}→${NC} %s\n" "$1"; }
err() { printf "${RED}✗${NC} %s\n" "$1" >&2; }

# The page server loads the channel list before it binds the port, which takes a
# few seconds. Poll it so the installer reports the real state instead of
# claiming the page is up while the socket is still closed.
page_ok() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsS -m 2 "http://$HOST:$PORT/api/health" >/dev/null 2>&1
    elif command -v python3 >/dev/null 2>&1; then
        python3 - "$HOST" "$PORT" >/dev/null 2>&1 <<'PY'
import sys, urllib.request
urllib.request.urlopen(
    f"http://{sys.argv[1]}:{sys.argv[2]}/api/health", timeout=2
).read()
PY
    else
        return 1
    fi
}

wait_for_page() {
    local tries="${1:-20}"
    local i=0
    while [ "$i" -lt "$tries" ]; do
        if page_ok; then
            return 0
        fi
        i=$((i + 1))
        sleep 1
    done
    return 1
}

is_installed() {
    [ -f "$VLC_SD_DIR/freetv.lua" ] && [ -f "$VLC_SD_DIR/free-tv-icon.png" ]
}

check_vlc() {
    if command -v vlc >/dev/null 2>&1; then
        say "VLC found: $(command -v vlc)"
        return 0
    fi

    if [ "$PLATFORM" = "linux" ]; then
        err "VLC was not found in your PATH."
        err "Install VLC first, then run this script again."
        exit 1
    fi

    # macOS and Windows often do not put VLC on PATH; the extension only needs
    # the lua/sd folder, so a missing binary is a warning, not a failure.
    warn "VLC is not on your PATH."
    warn "Install VLC first if you have not, then run this script again."
}

check_systemd_user() {
    if command -v systemctl >/dev/null 2>&1 && systemctl --user is-enabled free-tv.service >/dev/null 2>&1; then
        return 0
    fi
    return 1
}

ensure_dirs() {
    mkdir -p "$VLC_SD_DIR" "$APP_DIR" "$FREE_TV_DIR" "$(dirname "$VLC_SERVICE_FILE")"
}

install_extension() {
    # Install the Lua SD extension + icon into VLC's lua/sd directory.
    local lua_src="$SCRIPT_DIR/freetv.lua"
    local icon_src="$SCRIPT_DIR/free-tv-icon.png"

    if [ ! -f "$lua_src" ]; then
        err "freetv.lua not found in this script's directory ($SCRIPT_DIR)."
        err "Download the full repo first: git clone $REPO_URL && cd free-tv-vlc && ./install.sh"
        exit 1
    fi
    if [ ! -f "$icon_src" ]; then
        warn "free-tv-icon.png not found; the VLC node may show no artwork until you add it."
    fi

    if [ -f "$VLC_SD_DIR/freetv.lua" ] && [ "$VLC_SD_DIR/freetv.lua" -ef "$lua_src" ]; then
        say "Extension freetv.lua already installed and up-to-date."
    else
        cp "$lua_src" "$VLC_SD_DIR/freetv.lua"
        say "Installed freetv.lua into $VLC_SD_DIR"
    fi

    if [ -f "$icon_src" ]; then
        if [ -f "$VLC_SD_DIR/free-tv-icon.png" ] && [ "$VLC_SD_DIR/free-tv-icon.png" -ef "$icon_src" ]; then
            say "Icon free-tv-icon.png already installed and up-to-date."
        else
            cp "$icon_src" "$VLC_SD_DIR/free-tv-icon.png"
            say "Installed free-tv-icon.png into $VLC_SD_DIR"
        fi
    fi
}

install_free_tv_app() {
    # Installs the Free TV desktop file and the page + server into the user's
    # local share tree, plus the systemd user service that keeps the page alive.

    if [ -f "$DESKTOP_FILE" ] && grep -q "free-tv.desktop" "$DESKTOP_FILE" 2>/dev/null; then
        say "Desktop file free-tv.desktop already present."
    fi

    # Ensure the page + server + icon live in ~/.local/share/free-tv
    if [ -f "$SCRIPT_DIR/app.html" ]; then
        cp "$SCRIPT_DIR/app.html" "$PAGE_FILE"
        say "Installed app.html into $FREE_TV_DIR"
    else
        warn "app.html not found in this script's directory; the web page won't be installed."
    fi

    if [ -f "$SCRIPT_DIR/server.py" ]; then
        cp "$SCRIPT_DIR/server.py" "$SERVER_FILE"
        chmod +x "$SERVER_FILE"
        say "Installed server.py into $FREE_TV_DIR"
    else
        warn "server.py not found in this script's directory; the web server won't be installed."
    fi

    if [ -f "$SCRIPT_DIR/free-tv-icon.png" ]; then
        cp "$SCRIPT_DIR/free-tv-icon.png" "$ICON_FILE"
        say "Installed free-tv-icon.png into $FREE_TV_DIR"
    fi

    # PotPlayer helper: convert the iptv-org list into a local M3U8 that
    # PotPlayer can open as a playlist.
    if [ -f "$SCRIPT_DIR/free-tv-potplayer-playlist.py" ]; then
        cp "$SCRIPT_DIR/free-tv-potplayer-playlist.py" "$FREE_TV_DIR/free-tv-potplayer-playlist.py"
        say "Installed free-tv-potplayer-playlist.py into $FREE_TV_DIR"
        if python3 "$FREE_TV_DIR/free-tv-potplayer-playlist.py" >/dev/null 2>&1; then
            say "Generated $FREE_TV_DIR/free-tv-potplayer.m3u8 (PotPlayer playlist)"
        else
            warn "Could not generate the PotPlayer playlist (Python or network issue)."
        fi
    else
        warn "free-tv-potplayer-playlist.py not found in this script's directory; no PotPlayer playlist will be generated."
    fi

    # Write the systemd user service (if the user is on systemd and has the
    # server available). This keeps the Free TV page running in the background.
    if [ -f "$SERVER_FILE" ] && check_systemd_user; then
        cat > "$VLC_SERVICE_FILE" <<EOF
[Unit]
Description=Free TV local channel browser
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/bin/python3 $SERVER_FILE
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
EOF
        systemctl --user daemon-reload
        if systemctl --user is-enabled free-tv.service >/dev/null 2>&1; then
            systemctl --user restart free-tv.service || warn "Could not restart free-tv.service (maybe not logged in?)."
            info "Waiting for the page server to start..."
            if wait_for_page 25; then
                say "Enabled and started free-tv.service (Free TV page: http://$HOST:$PORT/)"
            else
                warn "free-tv.service is enabled but the page is not answering yet — check: systemctl --user status free-tv.service"
            fi
        else
            warn "systemd user service file written but not enabled — enable it with: systemctl --user enable --now free-tv.service"
        fi
    elif [ -f "$SERVER_FILE" ]; then
        warn "systemd user manager not available — to keep the page running, start it manually: python3 $SERVER_FILE &"
    fi

    # Write the standalone Free TV desktop file.
    cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=Free TV
Comment=Browse thousands of free live channels and play them in VLC
Exec=bash -c 'systemctl --user start free-tv.service 2>/dev/null; xdg-open http://$HOST:$PORT/'
Icon=vlc
Terminal=false
Categories=AudioVideo;Player;
Keywords=tv;iptv;channels;stream;vlc;free tv;
EOF
    chmod +x "$DESKTOP_FILE"
    say "Installed free-tv.desktop into $APP_DIR"
    update-desktop-database "$APP_DIR" 2>/dev/null || true
}

install_vlc_right_click() {
    # Adds a right-click "Free TV" action to the user's VLC desktop entry.
    #
    # We prefer to patch the user-local copy at $APP_DIR/vlc.desktop because
    # that survives system updates and does not require root. If the user has
    # no local copy, we create one that overrides the system entry.

    local vlc_exec
    vlc_exec="$(command -v vlc 2>/dev/null || echo "/usr/bin/vlc")"

    # Determine the existing VLC desktop file to base our local override on.
    local system_vlc="$APP_DIR/vlc.desktop"
    local local_vlc_candidate="$APP_DIR/vlc.desktop"

    # If there is already a local vlc.desktop, keep its identity and just add
    # the action entry. Otherwise, create a minimal local override that pulls
    # the system entry's Name/Icon and adds the FreeTV action.
    if [ -f "$local_vlc_candidate" ]; then
        # Local copy exists — add the Actions line and the [Desktop Action]
        # section if they are missing.
        if grep -q "Actions=.*FreeTV" "$local_vlc_candidate"; then
            say "VLC right-click Free TV action already present in $local_vlc_candidate"
        else
            # Ensure the Actions line exists on the main entry.
            if grep -q "^\[Desktop Entry\]" "$local_vlc_candidate"; then
                if grep -q "^Actions=" "$local_vlc_candidate"; then
                    sed -i 's/^Actions=.*/&FreeTV;/' "$local_vlc_candidate"
                else
                    sed -i '/^\[Desktop Entry\]/a Actions=FreeTV;' "$local_vlc_candidate"
                fi
            fi

            # Add the FreeTV action block if not present.
            if ! grep -q "^\[Desktop Action FreeTV\]" "$local_vlc_candidate"; then
                cat >> "$local_vlc_candidate" <<EOF

[Desktop Action FreeTV]
Name=Open Free TV channel browser
Exec=bash -c 'systemctl --user start free-tv.service 2>/dev/null; xdg-open http://$HOST:$PORT/'
EOF
            fi
            say "Added Free TV right-click action to $local_vlc_candidate"
        fi
    else
        # No local copy — create one that inherits the system VLC entry and
        # adds the FreeTV action. This overrides the system entry for the user.
        local system_entry="/usr/share/applications/vlc.desktop"
        if [ -f "$system_entry" ]; then
            # Build a local override: take the system entry's fields up to
            # the first [Desktop Action] block (or end of file), then add
            # the FreeTV action.
            local header
            header="$(awk '/^\[Desktop Action/{exit} {print}' "$system_entry")"
            cat > "$local_vlc_candidate" <<EOF
$header
Actions=FreeTV;

[Desktop Action FreeTV]
Name=Open Free TV channel browser
Exec=bash -c 'systemctl --user start free-tv.service 2>/dev/null; xdg-open http://$HOST:$PORT/'
EOF
            say "Created $local_vlc_candidate with Free TV right-click action (overrides system VLC entry)."
        else
            warn "Could not find a system VLC desktop file to base the right-click action on."
            warn "You can still open Free TV from the Free TV menu entry or by running: xdg-open http://$HOST:$PORT/"
        fi
    fi

    chmod +x "$local_vlc_candidate" 2>/dev/null || true
    update-desktop-database "$APP_DIR" 2>/dev/null || true
}

    verify() {
        say "Installation complete."
        echo
        if is_installed; then
            say "VLC extension installed: $VLC_SD_DIR/freetv.lua"
            say "Node artwork installed: $VLC_SD_DIR/free-tv-icon.png"
        else
            warn "VLC extension or artwork missing — check that freetv.lua and free-tv-icon.png were copied."
        fi

        if [ -f "$FREE_TV_DIR/free-tv-potplayer.m3u8" ]; then
            say "PotPlayer playlist: $FREE_TV_DIR/free-tv-potplayer.m3u8 ($(wc -l < "$FREE_TV_DIR/free-tv-potplayer.m3u8") lines)"
            say "Open it in PotPlayer: Media → Open playlist → select the file"
        fi

        if [ -f "$DESKTOP_FILE" ]; then
            say "Menu entry installed: $DESKTOP_FILE"
            say "Open it from your app menu (search for 'Free TV') or run: xdg-open http://$HOST:$PORT/"
        else
            warn "Menu entry not installed."
        fi

        if check_systemd_user && [ -f "$VLC_SERVICE_FILE" ]; then
            if wait_for_page 5; then
                say "Background service: free-tv.service is answering at http://$HOST:$PORT/"
            else
                warn "Background service: free-tv.service is enabled but not answering yet (it may still be starting)."
            fi
        fi

        echo
        say "Next steps:"
        say "  1. Restart VLC if it is already open."
        say "  2. In VLC: Playlist → Internet → Free TV (icon should show in the panel)."
        say "  3a. VLC users: right-click the VLC icon in your dock/menu and choose 'Open Free TV channel browser'."
        say "  3b. PotPlayer users: Media → Open playlist → $FREE_TV_DIR/free-tv-potplayer.m3u8"
        echo
        say "Questions or issues: https://github.com/tres9lo/free-tv-vlc"
    }

usage() {
    cat <<EOF
Usage: $0 [OPTIONS]

Install Free TV into VLC and the user menu.

Options:
  --uninstall    Remove the extension, icon, menu entry and service.
  -h, --help     Show this help.

By tres9lo — $REPO_URL
EOF
}

uninstall() {
    echo "Removing Free TV installation..."
    [ -f "$VLC_SD_DIR/freetv.lua" ] && rm -f "$VLC_SD_DIR/freetv.lua" && say "Removed freetv.lua"
    [ -f "$VLC_SD_DIR/free-tv-icon.png" ] && rm -f "$VLC_SD_DIR/free-tv-icon.png" && say "Removed free-tv-icon.png"
    [ -f "$DESKTOP_FILE" ] && rm -f "$DESKTOP_FILE" && say "Removed free-tv.desktop"
    [ -f "$VLC_SERVICE_FILE" ] && rm -f "$VLC_SERVICE_FILE" && say "Removed free-tv.service"
    if check_systemd_user; then
        systemctl --user daemon-reload 2>/dev/null || true
    fi
    update-desktop-database "$APP_DIR" 2>/dev/null || true
    say "Uninstall complete. Restart VLC to clear the old extension."
}

install_linux() {
    echo "Free TV installer — by tres9lo ($REPO_URL)"
    echo

    check_vlc
    ensure_dirs
    install_extension
    install_free_tv_app
    install_vlc_right_click
    verify
}

install_macos() {
    echo "Free TV installer (macOS) — by tres9lo ($REPO_URL)"
    echo

    check_vlc

    local lua_src="$SCRIPT_DIR/freetv.lua"
    local icon_src="$SCRIPT_DIR/free-tv-icon.png"

    if [ ! -f "$lua_src" ]; then
        err "freetv.lua not found next to this script ($SCRIPT_DIR)."
        err "Download the whole repo: git clone $REPO_URL"
        exit 1
    fi

    mkdir -p "$VLC_SD_DIR" "$FREE_TV_DIR" "$APP_DIR"
    cp "$lua_src" "$VLC_SD_DIR/freetv.lua"
    say "Installed freetv.lua into $VLC_SD_DIR"
    if [ -f "$icon_src" ]; then
        cp "$icon_src" "$VLC_SD_DIR/free-tv-icon.png"
        say "Installed free-tv-icon.png into $VLC_SD_DIR"
    else
        warn "free-tv-icon.png not found; the VLC node will have no artwork."
    fi

    # Optional local web page (only when the repo ships one).
    if [ -f "$SCRIPT_DIR/app.html" ] && [ -f "$SCRIPT_DIR/server.py" ]; then
        cp "$SCRIPT_DIR/app.html" "$PAGE_FILE"
        cp "$SCRIPT_DIR/server.py" "$SERVER_FILE"
        chmod +x "$SERVER_FILE"
        say "Installed the Free TV web page into $FREE_TV_DIR"

        local bundle="$APP_DIR/Free TV.app"
        mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
        cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Free TV</string>
  <key>CFBundleDisplayName</key><string>Free TV</string>
  <key>CFBundleIdentifier</key><string>io.github.tres9lo.freetv</string>
  <key>CFBundleExecutable</key><string>Free TV</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
</dict>
</plist>
PLIST
        cat > "$bundle/Contents/MacOS/Free TV" <<LAUNCH
#!/bin/bash
DIR="$FREE_TV_DIR"
if [ -f "\$DIR/server.py" ] && command -v python3 >/dev/null 2>&1; then
    if ! curl -fsS "http://$HOST:$PORT/api/health" >/dev/null 2>&1; then
        ( cd "\$DIR" && nohup python3 server.py >/dev/null 2>&1 & )
        sleep 2
    fi
fi
open "http://$HOST:$PORT/"
LAUNCH
        chmod +x "$bundle/Contents/MacOS/Free TV"
        [ -f "$icon_src" ] && cp "$icon_src" "$bundle/Contents/Resources/free-tv-icon.png"
        say "Created Free TV.app in $APP_DIR"
    else
        warn "No local web page in this repo copy; VLC-only install."
    fi

    [ -f "$SCRIPT_DIR/free-tv-potplayer-playlist.py" ] && cp "$SCRIPT_DIR/free-tv-potplayer-playlist.py" "$FREE_TV_DIR/" 2>/dev/null || true

    echo
    say "Done."
    say "  1. Restart VLC."
    say "  2. VLC: Playlist → Internet → Free TV"
    say "  3a. Launch 'Free TV' from Launchpad or ~/Applications for the web page."
    say "  3b. PotPlayer: python3 $FREE_TV_DIR/free-tv-potplayer-playlist.py, then open the .m3u8"
}

install_windows() {
    echo "Free TV installer (Windows) — by tres9lo ($REPO_URL)"
    echo

    check_vlc

    local lua_src="$SCRIPT_DIR/freetv.lua"
    local icon_src="$SCRIPT_DIR/free-tv-icon.png"

    if [ ! -f "$lua_src" ]; then
        err "freetv.lua not found next to this script ($SCRIPT_DIR)."
        err "Download the whole repo and run install.sh from it."
        exit 1
    fi

    mkdir -p "$VLC_SD_DIR" "$FREE_TV_DIR" "$APP_DIR"
    cp "$lua_src" "$VLC_SD_DIR/freetv.lua"
    say "Installed freetv.lua into $VLC_SD_DIR"
    if [ -f "$icon_src" ]; then
        cp "$icon_src" "$VLC_SD_DIR/free-tv-icon.png"
        say "Installed free-tv-icon.png into $VLC_SD_DIR"
    else
        warn "free-tv-icon.png not found; the VLC node will have no artwork."
    fi

    # Start-menu shortcut to the local page.
    {
        echo '[InternetShortcut]'
        echo "URL=http://$HOST:$PORT/"
    } > "$DESKTOP_FILE"
    say "Created Start-menu shortcut: $DESKTOP_FILE"

    if [ -f "$SCRIPT_DIR/app.html" ] && [ -f "$SCRIPT_DIR/server.py" ]; then
        cp "$SCRIPT_DIR/app.html" "$PAGE_FILE"
        cp "$SCRIPT_DIR/server.py" "$SERVER_FILE"
        say "Installed the Free TV web page into $FREE_TV_DIR"

        # Small launcher: start the page server if it is not already up, then
        # open the page. A second server instance just fails to bind and exits.
        {
            printf '@echo off\r\n'
            printf 'if exist "%s" start "" /min pythonw "%s"\r\n' "$SERVER_FILE" "$SERVER_FILE"
            printf 'start "" "http://%s:%s/"\r\n' "$HOST" "$PORT"
        } > "$APP_DIR/Free TV.bat"
        say "Created launcher: $APP_DIR/Free TV.bat"
    fi

    [ -f "$SCRIPT_DIR/free-tv-potplayer-playlist.py" ] && cp "$SCRIPT_DIR/free-tv-potplayer-playlist.py" "$FREE_TV_DIR/" 2>/dev/null || true

    echo
    say "Done."
    say "  1. Restart VLC."
    say "  2. VLC: Playlist → Internet → Free TV"
    say "  3. Start menu → 'Free TV' opens the web page (needs Python for the local server)."
    say "  4. PotPlayer: run free-tv-potplayer-playlist.py, then open the .m3u8 playlist."
}

if [ "${1:-}" = "--uninstall" ]; then
    if [ "$PLATFORM" != "linux" ]; then
        info "--uninstall is only automated on Linux."
        info "On macOS/Windows remove these files by hand:"
        info "  $VLC_SD_DIR/freetv.lua"
        info "  $VLC_SD_DIR/free-tv-icon.png"
        info "  $DESKTOP_FILE"
        exit 0
    fi
    uninstall
    exit 0
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
    usage
    exit 0
fi

case "$PLATFORM" in
    linux)   install_linux ;;
    macos)   install_macos ;;
    windows) install_windows ;;
    *)
        err "Unsupported platform: $PLATFORM"
        exit 1
        ;;
esac
