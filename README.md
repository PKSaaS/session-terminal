# Session Terminal

A Mac terminal app with a sidebar of every Claude Code chat you have ever had.

If you work in Claude Code all day, you end up with a pile of terminal tabs and
no idea which one holds which conversation. Session Terminal lists all your past
chats on the left, with the title Claude gave each one. Click a chat and it
reopens on the right, in its own folder. Close the window and your running
chats keep going. Open it again and they are all still there.

## Features

- **Every chat in one list.** Reads the chats Claude Code already saves in
  `~/.claude/projects`, newest first, grouped by day.
- **Click to reopen.** Runs `claude --resume <id>` in the chat's own folder,
  in a real terminal tab. A chat that is already open is never started twice.
- **Find anything.** Type to filter by title. Press Enter to search inside the
  text of every chat.
- **See what is still open.** A green dot marks chats open in the app. An amber
  ring marks chats that changed in the last 10 minutes, so you can spot the one
  you left running in another terminal.
- **Pin and rename** chats. This never touches Claude's own files.
- **New chat or plain shell** in any folder, from the `+ New` button.
- **Sessions outlive the window.** Close it and your chats keep running.
  Click the Dock icon to bring it back.
- Shift+Enter adds a new line in Claude's prompt. ⌘K jumps to search.

## Install

1. Download `Session-Terminal-<version>-macOS.zip` from
   [Releases](../../releases/latest) and unzip it.
2. Drag **Session Terminal.app** to your Applications folder.
3. Open it. The first time, macOS shows a warning. See the next section.

### "Session Terminal" Not Opened: what to do

The first time you open the app, macOS says **"Session Terminal" Not Opened.
Apple could not verify "Session Terminal" is free of malware**. This is
expected. macOS shows it for every app that is not signed with a paid Apple
developer certificate. You only have to do this once:

1. In the warning, click **Done**. Do not click "Move to Trash".
2. Open **System Settings** and go to **Privacy & Security**.
3. Scroll down to the Security section. You will see
   *"Session Terminal" was blocked to protect your Mac*. Click **Open Anyway**.
4. Confirm with your password or Touch ID, then click **Open Anyway** again
   if macOS asks.

After that the app opens normally every time.

Prefer the terminal? This one line does the same thing:

```sh
xattr -dr com.apple.quarantine "/Applications/Session Terminal.app"
```

You can also avoid the warning completely by building the app yourself, see
[Build from source](#build-from-source). The code is short and open, so you
can read exactly what it does first.

### Requirements

- macOS 12 or newer, Apple Silicon or Intel
- [Claude Code](https://docs.claude.com/en/docs/claude-code) installed, so that `claude` works in your shell
- Python 3.9 or newer. Most Macs with developer tools have it. If not:
  `xcode-select --install` or `brew install python`

## Build from source

```sh
git clone https://github.com/PKSaaS/session-terminal.git
cd session-terminal
./build-app.sh          # needs the Xcode Command Line Tools
open "dist/Session Terminal.app"
```

You can also skip the app and run it in a browser window: `./start.sh`
(stop it with `./start.sh stop`).

## How it works

- `server.py` is a small Python server (standard library only). It keeps a real
  terminal (a pty) for every open tab and lists your saved chats.
- `static/index.html` is the window: the sidebar plus
  [xterm.js](https://xtermjs.org) for the terminals. xterm.js is bundled, so
  the app works offline.
- `macos/main.swift` is the native app: it starts the server and shows the page
  in a normal Mac window with its own Dock icon and menus.

## Privacy and security

- Everything stays on your Mac. The server only listens on `127.0.0.1`, and
  every request must carry a random key stored in `~/.session-terminal/token`.
- It only reads your chat files. Pins, names and a small title cache live in
  `~/.session-terminal/`.
- Quitting the app asks before it ends running sessions, then stops the server.

## License

MIT, see [LICENSE](LICENSE). xterm.js is MIT licensed, see
`static/vendor/XTERM-LICENSE`.

Session Terminal is an independent project and is not made by or affiliated
with Anthropic.
