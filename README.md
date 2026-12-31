# Session Terminal

**The easy way to run AI agents on your Mac. No terminal skills needed.**

![Session Terminal with a list of chats on the left and one chat open](docs/chats.png)

Claude Code and Codex are AI agents that can write, sort files, draft emails
and build pages for you. They normally live in a terminal: a black
window where you type commands and have to remember which tab holds which
conversation. That stops many people before they start.

Session Terminal puts a friendly Mac window around them:

- **All your chats in one list**, with readable titles, newest first. Click
  one and it opens again exactly where you left it.
- **Tabs like in a browser**, with groups and colours for work that belongs
  together.
- **Agents you start with one click**: save a name and standing instructions
  once, then just type what it should do. Or give it a time and it starts by
  itself, for example every weekday at 9:00.
- **Talk instead of typing**, drop in files and screenshots, and see when an
  agent is done or waiting for you.
- **Your chats on your phone.** Read and answer every open chat and start
  agents from anywhere, while the Mac does the work at home.
- **Nothing to remember.** No commands, no folders to navigate, no lost tabs.

### Agents that start by themselves

Give an agent a time and it does its job without you: the morning order
list, replies to customer emails every two hours, the newsletter every
Thursday. You see what is running now, what ran before and what comes next.

![The agents list with their schedules and past runs on the left, and an agent at work that started by itself on the right](docs/scheduled.png)

Setting it up takes a few clicks, no commands. If the laptop was closed at
that time, the agent runs once when you open it.

<img src="docs/schedule.png" width="415" alt="The schedule box of an agent: weekdays, a time, what to do on each run, and a switch to run a missed run when the laptop is opened">

### Use it from your phone

Leave your Mac running, and read and answer every open chat from your phone,
from anywhere, on Wi-Fi or mobile data.

![The phone page: all open sessions, one chat, and the live screen](docs/phone.png)

Set it up once:

**1. Install Tailscale on the Mac and the phone.** [Tailscale](https://tailscale.com/download)
is free for personal use. It joins your own devices in a private network, so
your Mac is never put on the open internet.

- On the Mac: install it, open it, allow the VPN configuration when macOS
  asks, and sign in.
- On the phone: install "Tailscale" from the App Store or Google Play, allow
  the VPN configuration, and sign in with **the same account**.
- Check that both say Connected.

**2. Switch Phone access on.** In Session Terminal, press **Phone** next to
Skills and switch **Phone access** on. It shows an address such as
`http://100.x.y.z:47322`.

**3. Open that address on the phone.** Use Safari on an iPhone and type the
address in full, with `http://` in front.

**4. Pair.** On the Mac press **Pair a phone**. Type the six numbers on the
phone. The code works once and for ten minutes.

**5. Add it to your home screen.** In Safari tap Share, then "Add to Home
Screen". It then opens full screen like an app.

On the phone you get every open chat grouped by Waiting for you, Working and
Open. Tap one to read it and answer. **Screen** shows the live terminal, with
keys such as Enter, Esc, 1, 2 and 3 for questions like "Do you want to
proceed?". Each agent has a Run button.

If the page does not open: check Tailscale is connected on the phone, use
Safari and not Chrome, type `http://` in front, and switch iCloud Private
Relay off for a test. The Mac has to be on and awake with Session Terminal
open. To lock a phone out, press Remove next to it in the Phone window.

### See what the agent is making

Ask for a page, a picture or a document and it shows up next to the chat,
and refreshes by itself as the agent changes it.

![A chat on the left and the page it made on the right](docs/design.png)

### Light, dark or your own colours

![The same window in light colours](docs/light.png)

The pictures show made-up sample chats. Session Terminal is free and open
source. It needs [Claude Code](https://claude.com/claude-code) or Codex
installed on your Mac. Your chats stay on your computer.

[**Download for Mac**](../../releases/latest)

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
- **Tabs that work like a browser's.** ⌘T opens a new chat, ⌘W closes the tab,
  ⌘⇧T reopens the last closed chat, ⌘1 to ⌘9 and Ctrl+Tab move between tabs.
  Drag tabs to reorder them. Right-click a tab for more.
- **Groups.** Give chats that belong together a name and a colour, for example
  Social. A group sits at the top of the sidebar with all its chats, old and
  new. Its tabs stay together in the tab bar under a coloured label: click the
  label to fold them away, or open the whole group in one click. Add a chat by
  dragging it onto the group or by right-clicking it.
  Creating one works as in Chrome: right-click a tab, choose "Add to new
  group", then type the name and pick a colour. Pin a group to keep its label
  in the tab bar even when none of its chats are open.
- **See when Claude is done.** A ✋ appears on the tab and in the sidebar when
  Claude has finished or is asking you something, and the Dock icon shows how
  many chats are waiting. A blinking dot means it is still working.
- **Continue where you left off.** Quit the app and open it again: the chats
  you had open come back in the same order, pinned tabs and groups included.
- **One list at a time.** A switch above the sidebar list shows All chats,
  only the Pinned ones, or only one group.
- **Agents.** Save a way to start a chat: a name, one of your Claude skills,
  standing instructions and a folder. Click the agent, type what it should do
  and it opens a new chat that starts with that skill.
  An agent can also be one of your existing chats: right-click a chat and
  choose "Make it an agent". It then keeps everything that chat already knows.
- **Claude and Codex.** A switch at the top of the sidebar flips between your
  Claude Code chats and your Codex chats. New chats start in whichever one is
  selected, and tabs from both can be open side by side.
- **Pinned tabs.** Right-click a tab and choose "Pin tab" to shrink it to a
  small square at the far left.
- **Design next to the chat.** The Design button (⌘⇧D) opens a panel beside
  the terminal that shows what the chat is making: a page, picture, video or
  PDF on your Mac, a local site such as `localhost:3000`, a preview site or a
  Figma link. It refreshes by itself when the file changes, can show the page
  at tablet or phone width and remembers what each chat was showing. Click a
  file or localhost link in a chat and it opens there, not in your browser.
- **Talk to it.** Click the microphone next to the prompt (⌘⇧M) and speak.
  Pause and your words are typed into the chat, then it keeps listening. It
  never presses Enter for you. Right-click the microphone to change the
  language. Only in the Mac app, not in the browser version.
- **Mark as unread.** Right-click a tab and choose "Mark as unread" to put the
  ✋ back on it, so you remember to come back.
- **Zoom.** ⌘+ and ⌘− make everything bigger or smaller, ⌘0 goes back to
  normal. The app remembers your choice.
- **Light, dark or your own colours.** The ◐ button in the sidebar switches
  between dark and light, or lets you pick a background and a highlight colour
  of your own. Text flips between light and dark so it stays readable.
- **Background picture.** From the same ◐ button, put a picture behind every
  terminal tab and set how strongly it shows. The picture stays on your
  computer.
- **Websites and local sites in Design.** In the Mac app, a website opens in
  the panel's own small browser, so sites that refuse to sit inside another
  page still show and you can sign in to them there. A site running on your
  own computer (localhost) that refuses the same way is passed through the
  app, which only talks to your own computer for this.
- **Files and screenshots into the chat.** Click the paperclip under the
  microphone to pick files in Finder, or drag a file from Finder onto a
  chat. Its location is typed into the prompt, so Claude can open it.
  Paste a screenshot with ⌘V and it is kept in a private folder on your
  computer for a week, and its location is typed in the same way.
- **Files next to the chat.** The Files button in the Design panel lists the
  folder a chat works in. Click a page, picture, video or PDF to show it in
  the panel. Click any other text file, such as `CLAUDE.md` or `.env`, to
  edit it and save with ⌘S. If the chat changed the file in the meantime,
  you are warned before anything is replaced.
- **Desktop view in a narrow panel.** "Full" lays a page out the way a laptop
  screen would and shows it smaller, so a site in the panel does not fall back
  to its phone layout. Tablet and Phone work as before.
- **Claude artifacts in the panel.** A claude.ai artifact link from a chat
  shows up in the panel's list and opens there. Sign in to claude.ai once in
  the panel for private ones.
- **From your phone.** The Phone button gives your phone its own page: every
  open chat with its state, the ones waiting for you on top, the chat to read,
  a box to answer, the live screen with keys such as Enter and Esc, and a Run
  button for each agent. It needs [Tailscale](https://tailscale.com) on the
  Mac and the phone, which joins the two in a private network, so it works
  from anywhere, mobile data included. Switch Phone access on, open the
  address it shows on your phone and type the six-digit code. Add the page to
  your home screen to open it like an app. The Mac has to be on and awake
  with Session Terminal open.
- **Chats that know about each other.** Ask a Claude chat "what is happening
  in my other chat?" and it can list your other chats and read the latest
  messages of one. It reads the chat files already on your Mac, only when you
  ask. Nothing is copied or sent anywhere.
- **Agents on a schedule.** Give an agent a time (every day, weekdays, chosen
  days or every few hours) and it starts by itself while the app is open. It
  waits while the screen is off, and a run missed while the laptop was closed
  runs once when you open it, if you want that. A run that gets no answer from
  Claude is tried again 1, 4 and 10 hours later, and the run list says so. A
  scheduled chat follows your Claude permission settings and waits for you
  when it needs a yes. "Open Session Terminal when I log in" keeps schedules
  alive (macOS 13 or newer).
- **A sound when an agent finishes.** A soft two-note bell plays when a chat
  goes from working to waiting for you. Switch it off under the ◐ button.
- **Skills from GitHub.** The Skills button in the sidebar lets you browse the
  skills people share on GitHub: from people you follow, repositories you
  starred, anyone you add by name, or a search across all of GitHub. Read a
  skill in full, then install it into your Claude skills folder with one
  click, update or remove it later, or make an agent with it. Skills that come
  with program files get a clear warning first. This needs the
  [GitHub CLI](https://cli.github.com) (`gh`), signed in with `gh auth login`.
  GitHub allows about 10 skill searches a minute.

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

- Your chats stay on your Mac. The server only listens on `127.0.0.1`, and
  every request must carry a random key stored in `~/.session-terminal/token`.
- Phone access is off until you switch it on. When on, a second door opens
  only on the Mac's address inside your Tailscale network, never on Wi-Fi or
  the open internet. A phone gets in with a six-digit code the Mac shows for
  ten minutes, which works once and dies after five wrong tries. After that
  the phone holds its own key, which the Mac stores only as a fingerprint and
  which you can remove at any time. That door can list open tabs, read them,
  type into them and start agents. It cannot reach files, skills or settings.
  Typing into a chat is still real power over your Mac, so pair only phones
  you own.
- The Design panel shows files through its own random key. It only serves
  pages, pictures, videos and PDFs from your home and temp folders, and never
  hidden folders or files such as `.env` or `.ssh`.
- Voice uses the speech recognition built into macOS. It runs on your Mac
  when macOS supports that for your language. Otherwise macOS sends the audio
  to Apple, as it does for dictation. The app keeps no recordings and no
  text of what you said.
- The Skills browser only reads from GitHub, through your own `gh` sign-in.
  It never posts or changes anything there. Nothing is installed until you
  press Install, and it never overwrites a skill you already had. A skill is
  instructions, and sometimes programs, that Claude follows with your access
  to your files, so install only from people you trust.
- The Files view opens and saves text files in your home and temp folders,
  up to 1 MB each, and only files that already exist. It refuses folders that
  hold keys, such as `.ssh` and `.aws`. A file you open there, `.env`
  included, is shown on your screen.
- For "chats that know about each other", Claude chats are started with a
  short note about a read-only command, `~/.session-terminal/bin/st-chats`.
  It returns what you and the assistant wrote, never tool output, and only
  to a chat on your own Mac.
- It only reads your chat files. Pins, names, groups and a small title cache live in
  `~/.session-terminal/`.
- Quitting the app asks before it ends running sessions, then stops the server.

## License

MIT, see [LICENSE](LICENSE). xterm.js is MIT licensed, see
`static/vendor/XTERM-LICENSE`.

Session Terminal is an independent project and is not made by or affiliated
with Anthropic.
