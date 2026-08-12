#!/usr/bin/env bash
# Run this ON THE MAC. Installs the clipboard server, starts it at login, and
# makes sure SSH forwards the port to the dev VM.
#
#   git clone https://github.com/MahinAshraful/clip-bridge ~/clip-bridge \
#     && bash ~/clip-bridge/install-mac.sh my-vm.example.com
#
# The host argument must match how you SSH in -- it keys the ~/.ssh/config
# stanza, so an alias that skips it means no port forward.
set -euo pipefail

VM_HOST="${1:-}"
PORT="${CLIP_BRIDGE_PORT:-18765}"
LABEL="com.clip-bridge"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SERVER="$HOME/bin/mac-clipboard-server.py"

if [ "$(uname -s)" != "Darwin" ]; then
    echo "This runs on the Mac, not the dev VM. You're on $(uname -s)." >&2
    echo "The remote half is install-vm.sh." >&2
    exit 1
fi

if [ -z "$VM_HOST" ]; then
    echo "Usage: bash install-mac.sh <vm-hostname>" >&2
    echo "  e.g. bash install-mac.sh my-vm.example.com" >&2
    echo "Use exactly the host you pass to ssh." >&2
    exit 1
fi

PYTHON="$(command -v python3 || true)"
if [ -z "$PYTHON" ]; then
    echo "No python3 found. Install the Xcode command line tools first:" >&2
    echo "    xcode-select --install" >&2
    exit 1
fi

echo "==> Installing server to $SERVER"
mkdir -p "$HOME/bin" "$HOME/Library/LaunchAgents"
cp "$(dirname "$0")/mac-clipboard-server.py" "$SERVER"
chmod +x "$SERVER"

echo "==> Writing launch agent"
cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$PYTHON</string>
        <string>$SERVER</string>
    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
        <key>CLIP_BRIDGE_PORT</key>
        <string>$PORT</string>
    </dict>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardOutPath</key><string>/tmp/clip-bridge.log</string>
    <key>StandardErrorPath</key><string>/tmp/clip-bridge.log</string>
</dict>
</plist>
PLIST_EOF

echo "==> Starting it (now and at every login)"
# Retire agents from earlier installs; the label used to include a username,
# and a leftover one would still be holding the port.
for stale in "$HOME"/Library/LaunchAgents/*clip-bridge*.plist; do
    [ -e "$stale" ] && [ "$stale" != "$PLIST" ] || continue
    launchctl bootout "gui/$(id -u)/$(basename "$stale" .plist)" 2>/dev/null || true
    rm -f "$stale"
done
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null \
    || launchctl load -w "$PLIST"

echo "==> Pointing SSH at port $PORT for $VM_HOST"
SSH_CONFIG="$HOME/.ssh/config"
touch "$SSH_CONFIG"
cp "$SSH_CONFIG" "$SSH_CONFIG.clip-bridge-backup"
"$PYTHON" - "$SSH_CONFIG" "$VM_HOST" "$PORT" <<'PY'
import re
import sys

path, host, port = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path) as handle:
    text = handle.read()

# Drop any block a previous run left behind, so changing the port replaces the
# old stanza instead of stacking a second one.
text = re.sub(r"\n?# BEGIN clip-bridge\n.*?# END clip-bridge\n", "\n", text, flags=re.S)
text = re.sub(r"\n?Host " + re.escape(host) + r"\n[ \t]+RemoteForward \d+ 127\.0\.0\.1:\d+\n",
              "\n", text)

block = (f"# BEGIN clip-bridge\nHost {host}\n"
         f"    RemoteForward {port} 127.0.0.1:{port}\n# END clip-bridge\n")
with open(path, "w") as handle:
    handle.write(text.rstrip("\n") + "\n\n" + block)
PY
echo "    set (backup at $SSH_CONFIG.clip-bridge-backup)"

echo "==> Verifying the server responds"
healthy=""
for _ in 1 2 3 4 5; do
    sleep 1
    if [ "$(curl -s --noproxy '*' --max-time 3 "127.0.0.1:$PORT/health" || true)" = "ok" ]; then
        healthy="yes"
        break
    fi
done
if [ -n "$healthy" ]; then
    echo "    ok"
else
    echo "    NOT responding. Diagnostics:" >&2
    echo "--- /tmp/clip-bridge.log ---" >&2
    tail -20 /tmp/clip-bridge.log 2>&1 >&2 || true
    echo "--- launchd state ---" >&2
    launchctl print "gui/$(id -u)/$LABEL" 2>&1 | grep -E '^\s*(state|pid|last exit)' >&2 || true
    echo "--- who holds port $PORT ---" >&2
    lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >&2 || echo "    nobody" >&2
    exit 1
fi

cat <<DONE

Done. Now:
  1. Reconnect your SSH session to $VM_HOST (picks up the port forward).
  2. Run install-vm.sh on $VM_HOST if you haven't yet.
  3. Copy a screenshot: Cmd+Ctrl+Shift+4
  4. On the VM: run clipimg, or in Claude Code type /clip, or ask Codex to
     look at your clipboard.

Optional, handles more clipboard formats: brew install pngpaste
DONE
