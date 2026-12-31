# Changelog

## Unreleased
- Added `tools/apfs-truth`, `tools/save-state`, `tools/budget-ration`.
- Added `method/`: working method, chapters and templates.
- Added tests and a GitHub Actions workflow.
- `install.sh` now keeps a copy of your `fetch-usage.sh` before replacing it, never overwrites an earlier backup, replaces a linked hook without touching the file it points to, and says that without `terminal-notifier` you only get sounds.
- README in English; the Italian text moved to `README.it.md`.

## Initial release
- Notification hooks, status line, plan usage reader and installer.
