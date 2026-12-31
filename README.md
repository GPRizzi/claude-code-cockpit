# Claude Code Cockpit

A small toolkit for people who run coding agents on a Mac, especially several Claude Code sessions at once.

- **Notifications** that say which project is waiting and take you back to its terminal tab.
- **A status line** with your plan's 5-hour and weekly usage, context size, cost and service status.
- **Tools** for problems that show up once agents work for hours: disk full of APFS clones, state lost at compaction, a weekly limit gone in two days.
- **A working method** in [`method/`](method/METHOD.md), usable with any coding agent.

[Italiano](README.it.md)

Requirements: macOS; `python3`; `jq` for the hooks and status line; the Xcode Command Line Tools for `apfs-truth`. The Python tools use only the standard library.

## Install

```bash
git clone https://github.com/GPRizzi/claude-code-cockpit.git
cd claude-code-cockpit
./install.sh
```

`brew install terminal-notifier` is recommended: without it, notifications go through `osascript` and clicking them cannot take you to the terminal tab.

`install.sh` installs the **notifications and status line only**. It backs up `settings.json`, saves any file of yours that it replaces as `.prima-del-cockpit`, `.prima-del-cockpit.2` and so on without overwriting a backup, replaces symlinks without following them, and keeps existing hooks and settings. It does not install dependencies. Restart open sessions afterwards.

Set `COCKPIT_LANG=it` or `COCKPIT_LANG=en` to choose the language; otherwise the system locale decides.

The tools in `tools/` are run from the clone and need no installation.

## Notifications

| Hook | What it does |
|---|---|
| `notify-question.sh` | sound and notification when a session asks for permission or an answer; two reminders, a minute apart, separate for each session |
| `notify-stop.sh` | sound and notification when a session finishes |
| `notify-subagent.sh` | sound when a subagent finishes |
| `dismiss-notify.sh` | cancels the reminders once work resumes |
| `focus-terminal.sh` | on click, brings forward the session's tab in iTerm2 or Terminal.app, found by its `tty` |

To show your own image in the notifications, put a square PNG at `~/.claude/assets/claude-icon.png`.

## Status line

Output of `statusline.sh` with colours removed, run against sample usage data:

```
🤖 Opus 5 │ 📁 my-project │ ⏱  2h22m │ $5.18
▰▱▱▱▱▱▱▱▱▱ 12% ctx (25k/200k)
🕐 ▰▰▰▰▱▱▱▱▱▱ 41% 5h reset 19m │ 📅 ▰▰▰▰▰▰▰▰▱▱ 83% 7d reset 1d17h · API
✅ Anthropic operational — any errors are on your side
```

### What it reads, and what can break

`bin/fetch-usage.sh` reads the OAuth token that Claude Code keeps in your macOS Keychain (item `Claude Code-credentials`) and sends it to `https://api.anthropic.com/api/oauth/usage`. **That endpoint is not documented** and may change or disappear without notice. Read the script before installing it; it is about a hundred lines. It caches the answer for 30 seconds, lets one session query at a time, waits 5 minutes after a rate-limit error and, on errors, keeps showing the last good value for up to an hour after the last successful read, still tagged `· API` and **with no warning**, so it can be stale.

The status line also asks `status.claude.com` for the service status.

## apfs-truth: what do these folders really occupy?

`du` counts an APFS clone (`cp -c`, Finder duplicate, many git worktree and build setups) as if it were a full copy. So deleting a "2 GB" folder may free nothing.

Here `main` holds a 200 MB file, `worktree` a clone of it plus 30 MB of its own, `archive` 50 MB:

```
$ du -sh main worktree archive
191M	main
219M	worktree
 48M	archive

$ tools/apfs-truth/apfs-truth main worktree archive
  apparent   physical      freed     shared  folder
  200.0 MB   200.0 MB        0 B   200.0 MB  main
  230.0 MB   230.0 MB    30.0 MB   200.0 MB  worktree
   50.0 MB    50.0 MB    50.0 MB        0 B  archive
  480.0 MB   280.0 MB                        all together
```

- **apparent**: what the files claim to occupy.
- **physical**: distinct blocks used by the folder.
- **freed**: what deleting *only this folder* gives back.
- **shared**: the rest, also held elsewhere.

Scanning a folder alone still sees that something outside it holds its clones:

```
$ tools/apfs-truth/apfs-truth worktree
  apparent   physical      freed     shared  folder
  230.0 MB   230.0 MB    30.0 MB   200.0 MB  worktree
```

`--json` prints bytes; `--skip NAME` (repeatable) leaves out files and folders with that name inside the folders you pass (it does not exclude a folder passed as an argument):

```
$ tools/apfs-truth/apfs-truth --json --skip build.bin worktree
{
 "folders": [
  {
   "path": "worktree",
   "apparent": 200003584,
   "physical": 200003584,
   "freed": 0,
   "shared": 200003584,
   "compressed": 0
  }
 ],
 "total": {
  "apparent": 200003584,
  "physical": 200003584,
  "compressed": 0
 },
 "unreadable": 0
}
```

It does not modify the folders it scans. It writes only the C reader, compiled on first use into `~/.cache/apfs-truth/`, and a temporary file while it runs.

Limits:
- "Shared" includes blocks kept by local Time Machine snapshots.
- Files written a moment ago may not have disk blocks yet; run `sync` first.
- Symlinks, folder metadata and extended attributes are not counted.
- Compressed and cloud-only files have no block addresses and the system gives no clone count for them. When present they appear in a separate `compressed` column (and `compressed` field in JSON), every copy counted, and are **not** part of physical, freed or shared.
- A file or folder that cannot be read, or whose blocks cannot be queried, gives a warning and exit code 2: the numbers are incomplete.
- "Freed" is computed per folder. Deleting two folders that share blocks only with each other frees more than the sum of the two numbers.
- Speed: about 18 seconds for 185,000 files and 10 GB on the machine it was written on. All extents are held in memory.

## save-state: keep the facts across compaction

A hook that, before Claude Code compacts the conversation, writes your last messages and the git state to `.claude/state/` in the git root (or the current folder outside git), and puts them back into the context afterwards. Add to `~/.claude/settings.json`, with the real path of your clone:

```json
{
  "hooks": {
    "PreCompact": [
      {"hooks": [{"type": "command", "command": "python3 /path/to/claude-code-cockpit/tools/save-state/save-state.py"}]}
    ],
    "SessionStart": [
      {"matcher": "compact", "hooks": [{"type": "command", "command": "python3 /path/to/claude-code-cockpit/tools/save-state/save-state.py"}]}
    ]
  }
}
```

If you already have a `hooks` section, merge these two entries into it. What comes back after compaction looks like this:

```
## Saved before compaction, 2026-12-31 13:02

Last messages from the user:
- make the parser handle quoted fields

Git: branch `main`, 1 uncommitted paths. Last commits:
f49d0d2 add parser
```

**The file quotes your messages: a secret typed in the chat ends up in it.** It is readable only by you (0600, folder 0700) and ignored through the folder's own `.gitignore`. If `.claude`, `.claude/state` or a file it uses there is a symbolic link, it saves nothing and says so. Limits: it reads Claude Code's transcript file, whose format is internal and may change; it saves facts, not reasoning. For that, keep a [state file](method/templates/STATE.md).

## budget-ration: weekly limit per day

"83% used" means little without the days left. This divides what remains by the days to reset:

```
$ tools/budget-ration/budget-ration --usage usage.json
40% of the week left, 4.0 days to reset: ration 10.0 points a day

$ tools/budget-ration/budget-ration --usage usage.json --json
{"used_pct": 60.0, "left_pct": 40.0, "days_to_reset": 4.0, "per_day_pct": 10.0}
```

`usage.json` needs `{"seven_day": {"utilization": 60, "resets_at": "<ISO time>"}}`. Without `--usage` it calls `bin/fetch-usage.sh`, with the Keychain access and the undocumented endpoint described above. It does not track what you spent today.

## Known limits

- macOS only.
- Without `terminal-notifier`, the `osascript` fallback cannot select the terminal tab after a click.
- The question hook recognises English keywords in Claude Code's notification text.
- The plan usage relies on an undocumented endpoint.

## Uninstall

```bash
./uninstall.sh
```

It removes the files it installed, puts back the ones it had set aside and backs up `settings.json` again. A cockpit file you have edited is kept: in place, or as `.edited` if your original comes back. If you first installed the September 2026 version over scripts of your own, check `settings.json` afterwards: that version did not record which entries it added.

## Tests

```bash
./tests/run.sh
python3 -m unittest discover -s tests
```

`tests/run.sh` uses a temporary home and stub commands, so it sends no real notifications. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT
