# Changelog

## Unreleased
- Added `tools/apfs-truth`, `tools/save-state`, `tools/budget-ration`.
- Added `method/`: working method, chapters and templates.
- Added tests and a GitHub Actions workflow.
- `install.sh` now keeps the original user file before replacing it, never overwrites an earlier backup, recognises its own files by fingerprint, replaces a linked file without touching the file it points to, and keeps the bilingual `osascript` notification fallback.
- `uninstall.sh` restores `fetch-usage.sh` and leaves non-Cockpit files alone.
- Reminders are per session, the click selects the right iTerm2 tab, and all text is in English or Italian.

## Initial release
- Notification hooks, status line, plan usage reader and installer.
