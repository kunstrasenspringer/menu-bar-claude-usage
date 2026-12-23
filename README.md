# Claude Usage

A small macOS menu bar app that shows how much of your Claude Code usage limits you've used.

<img src="docs/panel.png" width="280" alt="Panel with bars for the 5-hour and weekly limits and their reset times">

*Shown with sample data.*

- Your 5-hour usage in the menu bar, with weekly usage as an option
- Bars for both limits with their reset times, orange from 70% and red from 90%
- Optional launch at login
- No login token needed, and the app makes no network requests

## Requirements

- macOS 14 or later (only tested on macOS 27 with Apple silicon)
- Claude Code with a Claude Pro, Max or Ultra subscription
- Xcode or its command line tools, to build the app (`xcode-select --install`)

## Install

From a copy of this repository, run:

```sh
./build.sh --install
open ~/Applications/"Claude Usage.app"
```

Then click the gauge in the menu bar and choose **Connect to Claude Code**. Your usage appears after Claude's next reply in Claude Code.

## How it works

Claude Code passes your current limits to its [status line](https://code.claude.com/docs/en/statusline) command. Connecting sets this app as that command in `~/.claude/settings.json`, after saving a backup next to it as `settings.json.claudeusage.bak`. The app saves the numbers to `~/Library/Application Support/ClaudeUsage/usage.json` and displays them.

It also prints a short line such as `5h 24% · 7d 74%` below the prompt in Claude Code.

## Limitations

- Numbers only update when Claude Code replies. Usage from claude.ai or the desktop app shows up after your next Claude Code reply.
- Claude Code supports one status line. If you already have one, the app won't replace it and can't connect.
- The connection stores the app's location. Before moving the app, disconnect, then connect again from the new place.
- After switching Claude accounts, choose **More > Clear saved data**.

## Uninstall

1. Turn off **Launch at login** and choose **More > Disconnect from Claude Code**.
2. Quit the app and delete it from `~/Applications`.
3. Delete `~/Library/Application Support/ClaudeUsage`.

## Development

The code is in `Sources/`. `./build.sh` builds to `build/` without installing. Quit the running app before you install a new version.

The icon is drawn by `Icon/make-icon.swift`, and the build redraws it when that file changes.

## License

[MIT](LICENSE)

This is an unofficial project, not affiliated with or endorsed by Anthropic.
