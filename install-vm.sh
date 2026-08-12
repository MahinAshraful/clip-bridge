#!/usr/bin/env bash
# Run this ON THE DEV VM -- the machine you SSH into. Installs `clipimg` and
# wires it into whichever coding agents you have. Pair it with install-mac.sh
# on your Mac.
#
#   git clone https://github.com/MahinAshraful/clip-bridge ~/clip-bridge \
#     && bash ~/clip-bridge/install-vm.sh
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
BIN="$HOME/.local/bin"
PORT="${CLIPIMG_PORT:-18765}"

if [ "$(uname -s)" = "Darwin" ]; then
    echo "Heads up: this is the remote-machine half. If this Mac is where your" >&2
    echo "clipboard lives, you want install-mac.sh instead." >&2
fi

if ! command -v curl >/dev/null; then
    echo "No curl found. Install it first (apt install curl / yum install curl)." >&2
    exit 1
fi

echo "==> Installing clipimg and codex-clip to $BIN"
mkdir -p "$BIN"
install -m 755 "$SRC/clipimg" "$SRC/codex-clip" "$BIN/"

case ":$PATH:" in
    *":$BIN:"*) ;;
    *) echo "    NOTE: $BIN isn't on your PATH. Add this to your shell rc:"
       echo "          export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
esac

# The agent hooks are optional -- clipimg is useful on its own -- so only wire
# up the agents that are actually installed here.
wired=""

if [ -d "$HOME/.claude" ]; then
    echo "==> Wiring up Claude Code (/clip slash command)"
    mkdir -p "$HOME/.claude/commands"
    cp "$SRC/agents/claude-code/clip.md" "$HOME/.claude/commands/clip.md"
    wired="yes"
fi

if [ -d "$HOME/.codex" ]; then
    echo "==> Wiring up Codex (clip skill)"
    mkdir -p "$HOME/.codex/skills/clip"
    cp "$SRC/agents/codex/clip/SKILL.md" "$HOME/.codex/skills/clip/SKILL.md"
    wired="yes"
fi

if [ -z "$wired" ]; then
    echo "==> No ~/.claude or ~/.codex here, so nothing to wire up."
    echo "    clipimg still works on its own: it prints the path it saved."
fi

echo "==> Checking whether the tunnel is up"
if [ "$(curl -s --noproxy '*' --max-time 3 "127.0.0.1:$PORT/health" || true)" = "ok" ]; then
    echo "    ok -- the Mac side is already reachable"
else
    echo "    not yet. That's expected until you've run install-mac.sh on the"
    echo "    Mac and reconnected this SSH session."
fi

cat <<DONE

Done. On your Mac, if you haven't already:
  git clone https://github.com/MahinAshraful/clip-bridge ~/clip-bridge
  bash ~/clip-bridge/install-mac.sh <the host you type after ssh>

Then reconnect your SSH session, copy a screenshot (Cmd+Ctrl+Shift+4), and run
clipimg -- or ask your agent to look at your clipboard.
DONE
