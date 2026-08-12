---
name: "clip"
description: "Fetch and view the image currently on the user's Mac clipboard. Use when the user says they copied or took a screenshot, asks you to look at their clipboard, says 'see this' or 'look at this' about something visual, or refers to an image they just copied without giving a file path. Do not use when the user supplies an explicit image path — view that path directly."
---

# Clipboard image

The user runs Codex over SSH on a dev VM. Their clipboard lives on their Mac,
so this machine cannot read it directly. A small bridge closes that gap: a
server on the Mac serves the clipboard image, an SSH reverse tunnel exposes it
on this VM's loopback, and the `clipimg` command fetches it.

## Steps

1. Run `clipimg` in the shell, asking to run it outside the sandbox. The
   tunnel's listener sits on the host's loopback, and a sandboxed command gets
   its own network namespace where that listener does not exist, so a sandboxed
   `clipimg` can never reach the bridge. Expect the user to be prompted to
   approve; that is normal for this one command.
2. On success `clipimg` prints one line: the path of the PNG it saved under
   `/tmp/clipimg/`. Call the `view_image` tool on that exact path.

## When it fails

`clipimg` exits non-zero and explains itself on stderr. Relay its message and
stop — never guess at the image contents.

- **"no image on the Mac's clipboard"** — the bridge worked, but the clipboard
  holds text or nothing. Ask the user to copy a screenshot
  (`Cmd+Ctrl+Shift+4` copies instead of saving to the Desktop), then retry.
- **"can't reach the clipboard bridge"** — first check whether the command
  actually ran outside the sandbox, per step 1; that is the usual cause and no
  amount of reconnecting fixes it. Otherwise no SSH session is currently
  carrying the tunnel: tell the user to open a new terminal and SSH into the
  VM; the tunnel is shared VM-wide, so this session will work afterwards
  without restarting anything.

Full documentation, including the Mac-side setup, is in
`~/clip-bridge/README.md`.
