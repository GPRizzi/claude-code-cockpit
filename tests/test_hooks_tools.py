import hashlib, json, os, shutil, subprocess, sys, tempfile, unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

TOOLS = Path(__file__).resolve().parent.parent / "tools"


def run(tool, stdin, *args):
    return subprocess.run([sys.executable, str(TOOLS / tool), *args], input=stdin, capture_output=True, text=True)


class SaveState(unittest.TestCase):
    def test_saved_before_compaction_and_restored_after(self):
        with tempfile.TemporaryDirectory() as d:
            t = Path(d) / "t.jsonl"
            rows = [{"type": "user", "message": {"content": "ship the parser"}},
                    {"type": "user", "isMeta": True, "message": {"content": "hidden"}},
                    {"type": "user", "message": {"content": [{"type": "tool_result", "content": "noise"}]}}]
            t.write_text("".join(json.dumps(r) + "\n" for r in rows))
            event = {"cwd": d, "session_id": "abc", "transcript_path": str(t)}
            run("save-state/save-state.py", json.dumps(dict(event, hook_event_name="PreCompact")))
            r = run("save-state/save-state.py", json.dumps(dict(event, hook_event_name="SessionStart", source="compact")))
            self.assertIn("ship the parser", r.stdout)
            self.assertNotIn("hidden", r.stdout)
            self.assertEqual((Path(d) / ".claude/state/.gitignore").read_text(), "*\n")

    def test_bad_input_never_blocks(self):
        self.assertEqual(run("save-state/save-state.py", "not json").returncode, 0)


class SaveStateFiles(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.root = Path(d.name).resolve()

    def git(self, *args):
        return subprocess.run(["git", "-C", str(self.root), "-c", "user.name=t", "-c", "user.email=t@localhost", *args],
                              check=True, capture_output=True, text=True).stdout

    def hook(self, cwd, prompt, sid="abc", **more):
        t = self.root / "t.jsonl"
        t.write_text(json.dumps({"type": "user", "message": {"content": prompt}}) + "\n")
        event = dict(cwd=str(cwd), session_id=sid, transcript_path=str(t), hook_event_name="PreCompact", **more)
        return run("save-state/save-state.py", json.dumps(event))

    def state(self, sid="abc"):
        return self.root / ".claude/state" / f"{sid}-{hashlib.sha256(sid.encode()).hexdigest()[:8]}.md"

    def test_git_state_and_project_root(self):
        self.git("init", "-q", "-b", "trunk")
        self.git("commit", "-q", "--allow-empty", "-m", "first stone")
        (self.root / "sub").mkdir()
        (self.root / "new.txt").write_text("x")
        self.hook(self.root / "sub", "hello")
        text = self.state().read_text()
        for want in ("branch `trunk`", "uncommitted paths", "first stone"):
            self.assertIn(want, text)
        self.assertFalse((self.root / "sub/.claude").exists())
        event = dict(cwd=str(self.root / "sub"), session_id="abc", hook_event_name="SessionStart", source="compact")
        self.assertIn("hello", run("save-state/save-state.py", json.dumps(event)).stdout)

    def test_lone_surrogate_keeps_the_content(self):
        self.hook(self.root, "before")
        r = self.hook(self.root, "broken \ud800 text")
        self.assertIn("broken", self.state().read_text(errors="replace"), r.stderr)
        self.assertEqual(sorted(p.name for p in self.state().parent.iterdir()), [".gitignore", self.state().name])

    def test_a_linked_state_folder_is_refused(self):
        with tempfile.TemporaryDirectory() as outside:
            (self.root / ".claude").mkdir()
            (self.root / ".claude/state").symlink_to(outside)
            r = self.hook(self.root, "private words")
            self.assertEqual(list(Path(outside).iterdir()), [])
            self.assertEqual(r.returncode, 0)
            self.assertIn("link", r.stderr)

    def test_similar_session_ids_do_not_share_a_file(self):
        for sid in ("a.b", "ab", "AB"):
            self.hook(self.root, f"prompt of {sid}!", sid=sid)
        for sid in ("a.b", "ab", "AB"):
            event = dict(cwd=str(self.root), session_id=sid, hook_event_name="SessionStart", source="compact")
            self.assertIn(f"prompt of {sid}!", run("save-state/save-state.py", json.dumps(event)).stdout, sid)

    def test_git_output_that_is_not_utf8(self):
        self.git("init", "-q")
        self.git("config", "i18n.logOutputEncoding", "ISO-8859-1")      # git log now prints latin-1
        self.git("commit", "-q", "--allow-empty", "-m", "caf\u00e9 latin-1 subject")
        r = self.hook(self.root, "hello")
        self.assertTrue(self.state().is_file(), r.stderr)
        self.assertIn("latin-1 subject", self.state().read_text())

    def test_private_permissions(self):
        self.hook(self.root, "secret")
        self.assertEqual(self.state().stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.state().parent.stat().st_mode & 0o777, 0o700)

    def test_state_stays_ignored_with_an_existing_gitignore(self):
        self.git("init", "-q")
        self.state().parent.mkdir(parents=True)
        (self.state().parent / ".gitignore").write_text("*.log\n!*.md")
        self.hook(self.root, "secret")
        self.git("check-ignore", "-q", str(self.state()))
        self.assertTrue((self.state().parent / ".gitignore").read_text().startswith("*.log\n!*.md\n"))


class BudgetRation(unittest.TestCase):
    def test_ration(self):
        reset = (datetime.now(timezone.utc) + timedelta(days=4)).isoformat()
        r = run("budget-ration/budget-ration", json.dumps({"seven_day": {"utilization": 60, "resets_at": reset}}),
                "--usage", "-", "--json")
        self.assertEqual(json.loads(r.stdout)["per_day_pct"], 10.0)

    def test_marker_from_fetch_script_is_reported(self):
        r = run("budget-ration/budget-ration", '{"__needs_setup__":true}', "--usage", "-")
        self.assertEqual(r.returncode, 1)
        self.assertIn("no usable usage data", r.stderr)


class Installer(unittest.TestCase):
    def test_install_in_a_temporary_home(self):
        repo = TOOLS.parent
        with tempfile.TemporaryDirectory() as home:
            r = subprocess.run(["bash", str(repo / "install.sh")], env={"HOME": home, "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"},
                               capture_output=True, text=True)
            if "MANCA" in r.stdout or "MISSING" in r.stdout:
                self.skipTest("jq or python3 missing")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            s = json.loads((Path(home) / ".claude/settings.json").read_text())
            self.assertEqual(sorted(s["hooks"]), ["Notification", "PreToolUse", "Stop", "SubagentStop", "UserPromptSubmit"])

    def test_your_hooks_and_settings_survive(self):
        repo = TOOLS.parent
        with tempfile.TemporaryDirectory() as home:
            settings = Path(home) / ".claude/settings.json"
            settings.parent.mkdir(parents=True)
            mine = {"type": "command", "command": "/opt/mine.sh"}
            before = {"model": "x", "statusLine": {"type": "command", "command": "/opt/bar.sh"},
                      "hooks": {"Stop": [{"matcher": "", "hooks": [mine]}], "PreToolUse": [{"matcher": "Bash", "hooks": [mine]}],
                                "SessionStart": [{"hooks": [mine]}]}}
            settings.write_text(json.dumps(before))
            for _ in range(2):                # a second run must not add duplicates
                r = subprocess.run(["bash", str(repo / "install.sh")], env={"HOME": home, "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"},
                                   capture_output=True, text=True)
                if "MANCA" in r.stdout or "MISSING" in r.stdout:
                    self.skipTest("jq or python3 missing")
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            s = json.loads(settings.read_text())
            self.assertEqual((s["model"], s["statusLine"]), ("x", before["statusLine"]))
            for event, groups in before["hooks"].items():
                for group in groups:
                    same = [g for g in s["hooks"][event] if g.get("matcher") == group.get("matcher")]
                    self.assertIn(mine, [h for g in same for h in g["hooks"]], event)
            stop = [h["command"] for g in s["hooks"]["Stop"] for h in g["hooks"]]
            self.assertEqual(len(stop), 2, stop)

    def test_a_second_version_never_overwrites_a_backup(self):
        names = ["hooks/dismiss-notify.sh", "hooks/focus-terminal.sh", "hooks/notify-question.sh", "hooks/notify-stop.sh",
                 "hooks/notify-subagent.sh", "bin/fetch-usage.sh", "statusline.sh"]
        with tempfile.TemporaryDirectory() as tmp:
            home, newer = Path(tmp) / "home", Path(tmp) / "newer"
            shutil.copytree(TOOLS.parent, newer, ignore=shutil.ignore_patterns(".git", "__pycache__"))
            for n in names:
                (home / ".claude" / n).parent.mkdir(parents=True, exist_ok=True)
                (home / ".claude" / n).write_text(f"# mine {n}\n")
                with (newer / n).open("a") as f:
                    f.write("# second version\n")
            (home / ".claude/settings.json").write_text('{"model": "mine"}')
            for repo in (TOOLS.parent, newer, newer):
                r = subprocess.run(["bash", str(repo / "install.sh")], env={"HOME": str(home), "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"},
                                   capture_output=True, text=True)
                if "MANCA" in r.stdout or "MISSING" in r.stdout:
                    self.skipTest("jq or python3 missing")
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            for n in names:
                kept = home / ".claude" / f"{n}.prima-del-cockpit"
                self.assertEqual(kept.read_text(), f"# mine {n}\n", n)
                self.assertFalse(Path(f"{kept}.2").exists(), n)
                self.assertEqual((home / ".claude" / n).read_text(), (newer / n).read_text(), n)
            backups = [p.read_text() for p in (home / ".claude").glob("settings.json.backup-*")]
            self.assertEqual(len(backups), 3)
            self.assertIn('{"model": "mine"}', backups)

    def test_a_linked_hook_is_replaced_not_followed(self):
        repo = TOOLS.parent
        with tempfile.TemporaryDirectory() as tmp:
            home, mine = Path(tmp) / "home", Path(tmp) / "dotfiles-stop.sh"
            mine.write_text("# mine\n")
            hook = home / ".claude/hooks/notify-stop.sh"
            hook.parent.mkdir(parents=True)
            hook.symlink_to(mine)
            broken = hook.with_name("notify-subagent.sh")
            broken.symlink_to("/nowhere/at-all")
            off = f"{home}/.claude/hooks/notify-question.sh.disabled"
            (home / ".claude/settings.json").write_text(json.dumps(
                {"hooks": {"Notification": [{"matcher": "", "hooks": [{"type": "command", "command": off}]}]}}))
            for _ in range(2):
                r = subprocess.run(["bash", str(repo / "install.sh")], env={"HOME": str(home), "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"},
                                   capture_output=True, text=True)
                if "MANCA" in r.stdout or "MISSING" in r.stdout:
                    self.skipTest("jq or python3 missing")
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertEqual(mine.read_text(), "# mine\n")
            self.assertEqual(hook.read_text(), (repo / "hooks/notify-stop.sh").read_text())
            self.assertFalse(hook.is_symlink())
            s = json.loads((home / ".claude/settings.json").read_text())
            commands = [h["command"] for g in s["hooks"]["Notification"] for h in g["hooks"]]
            self.assertEqual(commands, [off, off.removesuffix(".disabled")])
            r = subprocess.run(["bash", str(repo / "uninstall.sh")], env={"HOME": str(home), "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"},
                               capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertEqual((hook.is_symlink(), hook.read_text()), (True, "# mine\n"))
            self.assertEqual(broken.readlink(), Path("/nowhere/at-all"))

    def test_installing_twice_adds_nothing_twice(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "a home"            # a space in the path
            (home / ".claude").mkdir(parents=True)
            mine = {"type": "command", "command": '"${HOME}/.claude/hooks/notify-subagent.sh"; true'}
            (home / ".claude/settings.json").write_text(json.dumps({"hooks": {"SubagentStop": [{"matcher": "", "hooks": [mine]}]}}))
            for _ in range(2):
                r = subprocess.run(["bash", str(TOOLS.parent / "install.sh")], env={"HOME": str(home), "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"},
                                   capture_output=True, text=True)
                if "MANCA" in r.stdout or "MISSING" in r.stdout:
                    self.skipTest("jq or python3 missing")
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            hooks = json.loads((home / ".claude/settings.json").read_text())["hooks"]
            self.assertEqual({e: sum(len(g["hooks"]) for g in gs) for e, gs in hooks.items()},
                             dict.fromkeys(["Notification", "Stop", "SubagentStop", "PreToolUse", "UserPromptSubmit"], 1))

    def test_files_that_only_look_like_ours_are_kept(self):
        repo = TOOLS.parent
        with tempfile.TemporaryDirectory() as home:
            env = {"HOME": home, "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"}
            line, stop = Path(home) / ".claude/statusline.sh", Path(home) / ".claude/hooks/notify-stop.sh"
            stop.parent.mkdir(parents=True)
            line.write_text("~/.claude/bin/fetch-usage.sh  # my own status line\n")
            stop.write_text("afplay /System/Library/Sounds/Glass.aiff  # my own\n")
            before = line.read_text(), stop.read_text()
            for _ in range(2):
                r = subprocess.run(["bash", str(repo / "install.sh")], env=env, capture_output=True, text=True)
                if "MANCA" in r.stdout or "MISSING" in r.stdout:
                    self.skipTest("jq or python3 missing")
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            stop.write_text(stop.read_text() + "# my edit\n")
            stale = Path(home) / ".claude/cache/cockpit/old.pid"
            stale.write_text("999999\n")
            other = subprocess.Popen(["sleep", "60"])          # a reused process number
            self.addCleanup(other.wait)
            self.addCleanup(other.kill)
            stale.with_name("reused.pid").write_text(f"{other.pid}\n")
            question = stop.with_name("notify-question.sh")
            question.write_text(question.read_text() + "# edited\n")
            r = subprocess.run(["bash", str(repo / "uninstall.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertEqual((line.read_text(), stop.read_text()), before)
            self.assertIn("# edited", question.read_text())
            self.assertEqual(sorted(p.name for p in stop.parent.iterdir()), ["notify-question.sh", "notify-stop.sh", "notify-stop.sh.edited"])
            self.assertIn("# my edit", stop.with_name("notify-stop.sh.edited").read_text())
            self.assertNotIn("hooks", json.loads((Path(home) / ".claude/settings.json").read_text()))
            self.assertFalse(stale.parent.exists())
            self.assertIsNone(other.poll())

    def test_your_fetch_script_is_kept(self):
        repo = TOOLS.parent
        with tempfile.TemporaryDirectory() as home:
            mine = Path(home) / ".claude/bin/fetch-usage.sh"
            mine.parent.mkdir(parents=True)
            mine.write_text("# mine\n")
            r = subprocess.run(["bash", str(repo / "install.sh")], env={"HOME": home, "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"},
                               capture_output=True, text=True)
            if "MANCA" in r.stdout or "MISSING" in r.stdout:
                self.skipTest("jq or python3 missing")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertEqual(Path(f"{mine}.prima-del-cockpit").read_text(), "# mine\n")


if __name__ == "__main__":
    unittest.main()
