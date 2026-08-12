# clip-bridge — paste Mac screenshots into a coding agent on a remote dev box

Coding agents read the clipboard of the machine they run on. Over SSH that's
the remote box, not your Mac, so `Ctrl+V` gets you nothing and you end up
`scp`-ing every screenshot. This bridges the gap: a small server on the Mac
hands out whatever image is on the clipboard, an SSH reverse tunnel makes it
reachable from the remote box, and `clipimg` pulls it down.

    Mac clipboard → mac-clipboard-server.py (127.0.0.1:18765)
                  → ssh RemoteForward
                  → VM 127.0.0.1:18765 → clipimg → /tmp/clipimg/clip-*.png

Works with Claude Code (`/clip`), Codex (ask it to look at your clipboard), or
on its own — `clipimg` just prints the path it wrote, so anything can consume
it.

## Requirements

- macOS on the local side, any Unix with `curl` on the remote side.
- `python3` on the Mac (`xcode-select --install` if missing).
- `brew install pngpaste` is optional but recommended — it handles more
  clipboard formats than the AppleScript fallback.

## Setup

Two halves. Clone this repo on both machines.

**On the remote box:**

    git clone https://github.com/MahinAshraful/clip-bridge ~/clip-bridge
    bash ~/clip-bridge/install-vm.sh

Installs `clipimg` and `codex-clip` to `~/.local/bin`, and wires up whichever
of Claude Code / Codex it finds.

**On the Mac:**

    git clone https://github.com/MahinAshraful/clip-bridge ~/clip-bridge
    bash ~/clip-bridge/install-mac.sh my-vm.example.com

Pass the host exactly as you type it to `ssh`. The script copies the server to
`~/bin`, registers a launch agent so it runs at login, adds a `RemoteForward`
line to `~/.ssh/config` (backing the file up first), and checks the server
answers. Re-running it is safe.

Then reconnect your SSH session so the port forward exists.

## Use

Copy a screenshot on the Mac — `Cmd+Ctrl+Shift+4` copies instead of saving to
the Desktop — then on the remote box:

- **Claude Code:** `/clip`
- **Codex:** "look at my clipboard" (the skill handles it), or start a session
  with the image already attached: `codex-clip "why is this off?"`
- **Anything else:** `clipimg` prints the path it saved under `/tmp/clipimg/`

## Troubleshooting

- **"can't reach the clipboard bridge"** — the server isn't running, or this
  SSH session predates the `RemoteForward` line. Check from the remote box with
  `curl -s 127.0.0.1:18765/health`. You don't need to restart your agent: the
  tunnel is a box-wide loopback listener, so opening a *second* SSH session in
  another terminal fixes the first one too.
- **Same error, but `/health` answers fine** — something ran `clipimg` inside a
  sandbox. A sandboxed command gets its own network namespace, and the tunnel's
  listener lives on the host's loopback, so it isn't reachable from in there.
  Codex's `workspace-write` does this on every command; run `clipimg`
  unsandboxed instead.
- **The SSH config stanza is keyed to the hostname you passed.** Connecting via
  a shorter alias skips the `RemoteForward` entirely.
- **"remote port forwarding failed" on connect** — an earlier SSH session
  already holds port 18765 on the remote box. Harmless: the existing tunnel
  still works. It only breaks if that older session was to a different Mac.
- **"no image on clipboard" forever** — the first clipboard read prompts once
  for Automation permission. If you missed it, re-approve under System Settings
  → Privacy & Security → Automation.
- **Two Macs / two remote boxes** — set `CLIP_BRIDGE_PORT` on the Mac and
  `CLIPIMG_PORT` on the remote box to matching values.

## Notes

The server binds to loopback only, and the tunnel lands on the remote box's
loopback only, so nothing is exposed to the network. Anyone with a shell on
that box could fetch your clipboard *image* while the tunnel is up; it never
serves clipboard text.

Port 18765 is the default because 8765 is commonly taken. Changing it means
setting both env vars above and re-running `install-mac.sh` to rewrite the SSH
stanza.

## Managing the launch agent (on the Mac)

`install-mac.sh` writes `~/Library/LaunchAgents/com.clip-bridge.plist`, which
starts the server at login and restarts it if it dies. It pins an explicit
`PATH` because launchd otherwise hands processes a minimal one that omits
Homebrew, which would hide `pngpaste`.

    launchctl print gui/$(id -u)/com.clip-bridge | head
    tail /tmp/clip-bridge.log
    launchctl bootout gui/$(id -u)/com.clip-bridge

On macOS before Ventura, use `launchctl load -w <plist>` and
`launchctl unload <plist>` instead of bootstrap/bootout.

## Layout

    mac-clipboard-server.py   serves the Mac clipboard image on loopback
    install-mac.sh            installs the above + launch agent + ssh config
    clipimg                   fetches the image on the remote box
    codex-clip                starts a Codex session with the image attached
    agents/claude-code/       the /clip slash command
    agents/codex/clip/        the Codex skill
    install-vm.sh             installs the remote half
