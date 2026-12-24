# Claude Usage

A small macOS menu bar app that shows how much of your Claude usage limits you've used.

<img src="docs/panel.png" width="280" alt="Panel with bars for the 5-hour and weekly limits and their reset times">

*Shown with sample data.*

- Your 5-hour usage in the menu bar, with weekly usage as an option
- Bars for both limits with their reset times, orange from 70% and red from 90%
- Optional launch at login
- Covers your whole account, including the Claude desktop app and claude.ai
- Never reads your login token: it asks Claude Code, which uses its own login

## Requirements

- macOS 14 or later (only tested on macOS 27 with Apple silicon)
- Claude Code installed and logged in with a Claude Pro, Max or Ultra subscription. It doesn't need to be open.
- Xcode or its command line tools, to build the app (`xcode-select --install`)

## Install

From a copy of this repository, run:

```sh
./build.sh --install
open "/Applications/Claude Usage.app"
```

Your usage appears in the menu bar within a few seconds.

## How it works

Every 5 minutes, and when you open the panel, the app runs `claude` in the background and asks for your current limits. This sends no prompt and uses no tokens. The numbers are saved to `~/Library/Application Support/ClaudeUsage/usage.json`.

### Optional status line

**More > Add status line to Claude Code** shows a short line such as `5h 24% · 7d 74%` below the prompt in Claude Code, and updates the menu bar after each reply. It sets this app as the [status line](https://code.claude.com/docs/en/statusline) command in `~/.claude/settings.json`, after saving a backup next to it as `settings.json.claudeusage.bak`.

## Limitations

- The background request isn't a documented Claude Code interface, so an update to Claude Code could break it. The status line would keep working.
- When Claude Code can't reach the server, it repeats its last numbers. The panel shows how old they are.
- The app looks for `claude` in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` and `~/.claude/local`.
- Claude Code supports one status line. If you already have one, the app won't replace it.
- The status line stores the app's location. If you move the app, choose **More > Reconnect status line**.

## Uninstall

1. Turn off **Launch at login** and choose **More > Remove status line from Claude Code** if you added it.
2. Quit the app and delete it from `/Applications`.
3. Delete `~/Library/Application Support/ClaudeUsage`.

## Development

The code is in `Sources/`. `./build.sh` builds to `build/` without installing. Quit the running app before you install a new version.

The icon is drawn by `Icon/make-icon.swift`, and the build redraws it when that file changes.

## License

[MIT](LICENSE)

This is an unofficial project, not affiliated with or endorsed by Anthropic.
