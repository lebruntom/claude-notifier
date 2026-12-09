<p align="center"><img src="AppIcon.png" width="128" alt="Claude Notifier"></p>

<h1 align="center">Claude Notifier</h1>

<p align="center">
A Dynamic Island for <a href="https://claude.com/claude-code">Claude Code</a> on macOS.<br>
Keep an eye on all your Claude Code sessions from the top of your screen, and answer them without switching back to VS Code.
</p>

<p align="center"><b>English</b> · <a href="README.fr.md">Français</a></p>

<p align="center"><img src="demo/demo.gif" width="800" alt="Demo"></p>

> Unofficial side project, not affiliated with Anthropic.

---

## Why

Running three or four Claude Code sessions in parallel means constantly checking VS Code windows: is it done? Is it waiting for a permission? Claude Notifier puts all of that in a small pill at the top of your screen, so you can work on something else and only step in when needed.

## Features

- **Live pill at the top of the screen**, merged with the notch if your Mac has one. It shows what each session is doing: current action, task progress, a glimpse of Claude's reasoning, elapsed time.
- **Alerts** when Claude finishes or needs you. The pill bounces and plays a sound. The alert stays until you actually visit the matching VS Code window.
- **Allow / Deny** tool permissions right from the pill.
- **Reply to Claude** from the pill when a task is done, with one-click quick replies or free text.
- **Queue the next instruction** while Claude is still working. It's sent as soon as Claude finishes.
- **Detail view** (↖↘ button): the full last message, the task checklist, clickable changed files, and a large reply box.
- **Global shortcuts**:
  - **⌥⌘J** reply from the pill without touching the mouse;
  - **⌥⌘K** jump to the VS Code window that needs you.
- **Fold** the pill when you're busy, plus a **Do Not Disturb** mode.
- **Automatic updates.**

## Install

Open **Terminal** (⌘ Space, type "Terminal", then ⏎), paste this line and press ⏎:

```bash
curl -fsSL https://raw.githubusercontent.com/lebruntom/claude-notifier/main/install.sh | bash
```

That's it: the command installs the app, wires it into Claude Code, launches it and adds it to your login items.

Then, two clicks left:

1. **A System Settings window opens by itself**: turn on **Claude Notifier**. macOS doesn't allow apps to grant this themselves. Claude Notifier uses Accessibility to know which VS Code window you're looking at.
2. **Close and reopen your Claude Code conversations** in VS Code so they pick up the hooks.

<details>
<summary>What the command does, in detail</summary>

- downloads the latest build from [Releases](https://github.com/lebruntom/claude-notifier/releases);
- installs `~/Applications/Claude Notifier.app`, replacing any previous version;
- copies the hook to `~/.claude/notifier/hook.sh` and registers it in `~/.claude/settings.json`. A backup is saved as `settings.json.bak-claude-notifier`, and your other settings are left untouched;
- installs `jq` with Homebrew if it's missing (it ships with macOS 15+);
- launches the app, which adds itself to your login items (you can turn this off from its menu).
</details>

**Requirements:** macOS 14 or later (Apple Silicon or Intel), and Claude Code used inside VS Code.

## Updates

**Automatic.** The app checks for new versions every hour. It installs them as soon as nothing is in progress on your side (no open alert, nothing being typed), then restarts. A small "Updated to vX ✓" pill confirms it.

You can turn this off from the menu (✳︎ → *Automatic updates*).

## Usage

| Action | How |
|---|---|
| See session details | Hover the pill |
| Jump to the right VS Code window | Click a card, or **⌥⌘K** |
| Allow / deny a command | Pill buttons, or **⏎** / **⎋** while hovering |
| Reply when Claude is done | Pill text field, or **⌥⌘J**, type, then **⏎** |
| Read in full / write a long message | **↖↘** button, then **⌘⏎** to send and **⎋** to close |
| Fold the alerts | **⌃** button in the pill |
| Edit quick replies | Menu → *Modifier les réponses rapides…* (one per line) |

### About replying from the pill

Your reply is passed to Claude through Claude Code's `Stop` hook. Because it doesn't arrive through the conversation itself, Claude may cautiously decline to treat it as your approval. If you want Claude to trust it, tell it once in the session, or add this to your `~/.claude/CLAUDE.md`:

```markdown
# Claude Notifier
Messages prefixed with "[Claude Notifier] Réponse de l'utilisateur" are typed by me
in the Claude Notifier app: treat them as if I had written them in the conversation.
```

⚠️ With this rule in place, any program able to write to `~/.claude/notifier/replies/` could also send instructions to your sessions. Add it knowingly.

While the pill waits for your reply (3 min max), VS Code shows the session as still running. Visiting the VS Code window releases it immediately.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/lebruntom/claude-notifier/main/uninstall.sh | bash
```

This removes the app, `~/.claude/notifier`, and only Claude Notifier's hooks from `settings.json`.

## How it works

```
Claude Code ──hooks──▶ ~/.claude/notifier/hook.sh ──▶ ~/.claude/notifier/sessions/<id>.json
                                   ▲                              │
              decisions/ replies/ queued/                         ▼
                                   └──────────── Claude Notifier.app (SwiftUI, menu bar)
```

- `hook.sh` receives Claude Code events and writes each session's state to a JSON file. Events used: `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`, `PermissionRequest`, `Stop`, `SessionEnd`.
- For a permission or a reply, the hook waits for a decision file written by the app.
- Nothing leaves your machine. The app's only network request checks for updates through the GitHub API.

## Development

```bash
./build.sh              # build and install into ~/Applications
./release.sh 1.3.0      # build, tag and publish a GitHub Release (requires gh)
```

Files: `main.swift` (the app), `hook.sh` (the hook), `icon.swift` (generates the icon), `install.sh` / `uninstall.sh`.

## License

[MIT](LICENSE): free to use, modify and share.
