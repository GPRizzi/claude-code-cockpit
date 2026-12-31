#!/usr/bin/env python3
"""Claude Code hook: keep the facts of a session in a file, so compaction cannot lose them.

PreCompact                  writes <project>/.claude/state/<session>.md: the last things
                            you typed and the git state.
SessionStart (compact)      prints that file, which puts it back into the context.

The files are private (0600, folder 0700) and ignored by git. They quote your messages:
a secret typed in the chat ends up there.
It never blocks Claude Code: any error is reported on stderr and the exit code stays 0.
"""
import hashlib, json, os, re, subprocess, sys, tempfile, time
from pathlib import Path


def last_prompts(transcript, count=6):
    """Last messages typed by the user. The transcript format is internal to Claude Code."""
    out, f = [], Path(transcript or "")
    if not f.is_file():
        return out
    with f.open("rb") as h:
        h.seek(max(0, f.stat().st_size - 20_000_000))
        for line in h:
            try:
                d = json.loads(line)
                if d.get("type") != "user" or d.get("isMeta") or d.get("isSidechain") or d.get("isCompactSummary"):
                    continue
                if (d.get("origin") or {}).get("kind", "human") != "human":
                    continue
                x = d["message"]["content"]
                t = x if isinstance(x, str) else "\n".join(p.get("text", "") for p in x if p.get("type") == "text")
            except (ValueError, KeyError, TypeError, AttributeError):
                continue
            t = " ".join(t.split())
            if t and not t.startswith(("<", "[Request interrupted")):
                out.append(t[:500])
    return out[-count:]


def git(cwd, *args):
    try:
        return subprocess.run(["git", "-C", cwd, *args], capture_output=True, encoding="utf-8", errors="replace", timeout=10).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


def main():
    event = json.load(sys.stdin)
    cwd = str(event.get("cwd") or ".")
    raw = str(event.get("session_id") or "")
    # the fingerprint keeps apart ids that clean up to the same name (a.b and ab, ab and AB)
    sid = (re.sub(r"[^A-Za-z0-9-]", "", raw)[:60] or "session") + "-" + hashlib.sha256(raw.encode("utf-8", "replace")).hexdigest()[:8]
    cwd = git(cwd, "rev-parse", "--show-toplevel") or cwd
    folder = Path(cwd) / ".claude" / "state"
    state = folder / f"{sid}.md"
    if any(p.is_symlink() for p in (folder.parent, folder, folder / ".gitignore", state)):
        raise OSError(f"{folder} goes through a symbolic link: nothing saved or read")
    name = event.get("hook_event_name")
    if name == "SessionStart":
        if event.get("source") == "compact" and state.is_file():
            print(state.read_text())
        return
    if name != "PreCompact":
        return
    lines = [f"## Saved before compaction, {time.strftime('%Y-%m-%d %H:%M')}"]
    prompts = last_prompts(event.get("transcript_path"))
    if prompts:
        lines += ["", "Last messages from the user:"] + [f"- {p}" for p in prompts]
    branch = git(cwd, "branch", "--show-current")
    if branch:
        dirty = len(git(cwd, "status", "--porcelain").splitlines())
        lines += ["", f"Git: branch `{branch}`, {dirty} uncommitted paths. Last commits:", git(cwd, "log", "--oneline", "-5")]
    folder.mkdir(parents=True, exist_ok=True)
    folder.chmod(0o700)
    keep_ignored(folder / ".gitignore")
    write_private(state, "\n".join(lines) + "\n")


def keep_ignored(ignore):
    """Makes sure the state files stay out of git, keeping what the file already says."""
    old = ignore.read_text() if ignore.exists() else ""
    rules = [r for r in old.splitlines() if r.strip() and not r.startswith("#")]
    if not rules:
        ignore.write_text("*\n")
    elif rules[-1] not in ("*", "*.md"):               # the last matching rule wins
        ignore.write_text(old.rstrip("\n") + "\n*.md\n")


def write_private(path, text):
    """Temporary file (mode 0600) then rename: a failure never leaves a half-written state."""
    fd, tmp = tempfile.mkstemp(dir=path.parent, suffix=".md")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(text.encode("utf-8", "replace"))
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print(f"save-state: {type(e).__name__}: {e}", file=sys.stderr)
