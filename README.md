# Claude Code Cockpit

**English** · [Italiano](README.it.md)

**macOS notifications that take you back to the right terminal tab, and a status line that shows how much of your plan is really left.**

If you keep several Claude Code sessions open in different terminals, two things are easy to miss: that one of them is waiting for you, and how much longer you can work before hitting your plan limits. This covers both.

## Notifications

When a session asks a question or finishes, a macOS notification tells you **which project** it is and **what it wants**. **Click it and you land on that session's terminal tab**, found by its `tty`.

- **Reminders**: an unanswered question comes back twice, a minute apart, and stops as soon as you reply or click.
- **Sessions are independent**: answering one never silences another.
- **No noise**: a short cooldown, and the generic "waiting for input" right after a stop is filtered out.
- **iTerm and Terminal.app** both work, even when both are open.

## Status line

```
🤖 Opus 5 (1M) │ 📁 ImRich ⎇ master │ ⏱ 2h22m │ $5.18
▰▱▱▱▱▱▱▱▱▱ 12% ctx (125k/1.00M)
🕐 ▰▰▰▰▱▱▱▱▱▱ 41% 5h reset 19m │ 📅 ▰▰▰▰▰▰▰▰▱▱ 83% 7d reset 1d17h
✅ Anthropic operational — any errors are on your side
```

Usage of the 5-hour and weekly windows is read from your account, not estimated, with the time left until each resets. You also get context, model, project, git branch, duration and cost. The last line checks `status.claude.com`, so you know whether a failure is yours or theirs.

## Install

```bash
git clone https://github.com/GPRizzi/claude-code-cockpit.git
cd claude-code-cockpit
./install.sh
```

Requires macOS, `jq` and `python3`. `brew install terminal-notifier` is recommended: without it, notifications fall back to `osascript` and **clicking them can't take you to the right tab**.

The installer backs up `settings.json`, sets aside any file of yours with the same name, and adds its hooks next to the ones you already have. **Restart open sessions afterwards**: hooks and status line are read at startup.

### Options

- **Language**: English or Italian, following your system locale. Force it with `export COCKPIT_LANG=en` (or `it`).
- **Icon**: put a square PNG at `~/.claude/assets/claude-icon.png` to show it in notifications. None is bundled, because third-party brand images shouldn't be redistributed here.

## How it reads your limits

`bin/fetch-usage.sh` calls `https://api.anthropic.com/api/oauth/usage` with the OAuth token Claude Code already keeps in your Keychain. The token is sent only to Anthropic's API.

⚠️ **That endpoint is not publicly documented** and may change without notice. If it stops working, the status line says the data is missing and keeps showing the rest.

With many sessions open, an atomic lock lets only one query at a time, results are cached for 30 seconds, a 429 triggers a 5-minute backoff, and brief errors keep the last good value for up to an hour.

## What gets installed

| File | Purpose |
|---|---|
| `hooks/notify-question.sh` | notifies when a session needs you, with reminders |
| `hooks/notify-stop.sh` | notifies when a session finishes |
| `hooks/notify-subagent.sh` | plays a sound when a subagent finishes |
| `hooks/dismiss-notify.sh` | cancels a session's reminders once you are back |
| `hooks/focus-terminal.sh` | on click, brings the right tab to the front |
| `hooks/cockpit-common.sh` | functions shared by the hooks |
| `statusline.sh` | the status line |
| `bin/fetch-usage.sh` | reads your plan usage |

## Uninstall

```bash
./uninstall.sh
```

It removes only what the installer added, restores the files it set aside, and backs up `settings.json` again.

## Tests

```bash
./tests/run.sh
```

They run in a temporary home directory, with no real notifications.

## License

MIT
