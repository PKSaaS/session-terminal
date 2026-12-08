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
   [Releases](../../releases) and unzip it.
2. Drag **Session Terminal.app** to your Applications folder.
3. Open it. The app is not signed with an Apple developer certificate, so the
   first time macOS blocks it. Go to **System Settings, Privacy & Security**,
   scroll down and click **Open Anyway**. You only need to do this once.

If you prefer the terminal: `xattr -dr com.apple.quarantine "/Applications/Session Terminal.app"`.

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
