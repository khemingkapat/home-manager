"""Exercise launcher selection without access to a live Rex session."""

import json
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[3] / "agents/skills/worktree/scripts/spawn-worktree.py"
AGY = ["agy", "--model", "gemini-4-hydrogen-medium", "--dangerously-skip-permissions"]


class LauncherTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "git").symlink_to(shutil.which("git"))
        self.env = {"HOME": temp.name, "PATH": temp.name}
        self.git("init", "-q", "-b", "main")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.org",
                 "commit", "-qm", "initial", "--allow-empty")

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, env=self.env)

    def launch(self, *args):
        return subprocess.run(
            [sys.executable, SCRIPT, "--branch", "feat/sample", *args],
            cwd=self.root, env=self.env, capture_output=True, text=True,
        )

    def check_plan(self, harness, expected, *args):
        result = self.launch("--dry-run", *args)
        self.assertEqual(result.returncode, 0, result.stderr)
        plan = json.loads(result.stdout)
        self.assertEqual(plan.get("harness"), harness)
        command = plan["mux_cmd"][-1]
        self.assertEqual(shlex.split(command.split("exec direnv exec . ")[-1]), expected)

    def test_default(self):
        self.check_plan("agy", AGY + ["-i", "/bolt sample"])

    def test_no_bolt(self):
        self.check_plan("agy", AGY, "--no-bolt")
        self.check_plan("codex", ["codex"], "--harness", "codex", "--no-bolt")

    def test_discussion_prompt(self):
        context = "Discuss scope only. What's open? $HOME"
        for harness, command in (("agy", AGY + ["-i"]), ("codex", ["codex", "--"])):
            with self.subTest(harness=harness):
                self.check_plan(harness, command + [context], "--harness", harness,
                                "--no-bolt", "--context", context)

    def fake_rex(self):
        rex = self.root / "rex"
        rex.write_text("""#!/bin/sh
case "$1" in
 ls) echo '{"sessions":[]}' ;;
 new) echo '{"session_id":"fixture"}' ;;
 *) exit 1 ;;
esac
""")
        rex.chmod(0o755)
        return rex

    def test_no_worker(self):
        self.fake_rex()
        result = self.launch()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("missing executable: agy", result.stderr)
        self.assertFalse((self.root / ".worktrees").exists())

    def test_only_agy(self):
        self.check_single_worker("codex", "agy")

    def test_only_codex(self):
        self.check_single_worker("agy", "codex")

    def check_single_worker(self, missing, available):
        self.env["AGENT_WORKTREE_HARNESS"] = missing
        for name in ("direnv", available):
            (self.root / name).symlink_to("/bin/true")
        self.fake_rex()
        model = self.launch("--model", "specific")
        self.assertNotEqual(model.returncode, 0)
        self.assertIn("--harness", model.stderr)
        rejected = self.launch("--harness", missing)
        self.assertNotEqual(rejected.returncode, 0)
        self.assertIn(missing, rejected.stderr)
        self.assertFalse((self.root / ".worktrees").exists())
        for flags in (("--dry-run",), ()):
            result = self.launch("--no-bolt", "--context", "Discuss sample", *flags)
            self.assertEqual(result.returncode, 0, result.stderr)
            plan = json.loads(result.stdout)
            self.assertEqual(plan["harness"], available)
            self.assertEqual(plan["handoff"], "startup")
            self.assertIn(missing, result.stderr)
        (self.root / available).unlink()
        (self.root / missing).symlink_to("/bin/true")
        resume = self.launch("--resume")
        self.assertNotEqual(resume.returncode, 0)
        self.assertIn(available, resume.stderr)

    def test_codex_plain(self):
        self.check_plan("codex", ["codex"], "--harness", "codex")

    def test_resume(self):
        self.check_plan("agy", ["agy", "-c", *AGY[1:]], "--resume")
        self.check_plan("codex", ["codex", "resume", "--last"], "--harness", "codex", "--resume")

    def test_model(self):
        self.check_plan("codex", ["codex", "--model", "custom model"],
                        "--harness", "codex", "--model", "custom model")
        self.check_plan("agy", ["agy", "--model", "custom", AGY[-1]],
                        "--model", "custom", "--no-bolt")

    def test_literal_codex_prompt(self):
        context = "--help; echo $HOME 'quoted'"
        self.check_plan("codex", ["codex", "--", context],
                        "--harness", "codex", "--context", context)

    def test_remembered_worker_and_existing_session(self):
        # Real Git worktree via the launcher, disposable stand-ins for terminal tools.
        for name in ("direnv", "agy", "codex"):
            (self.root / name).symlink_to("/bin/true")
        rex = self.fake_rex()
        launch = self.launch("--harness", "codex")
        self.assertEqual(launch.returncode, 0, launch.stderr)
        result = json.loads(launch.stdout)
        self.assertEqual(result["status"], "launched")
        self.assertEqual(result["handoff"], "none")
        self.check_plan("codex", ["codex", "resume", "--last"], "--resume")
        self.check_plan("agy", ["agy", "-c", *AGY[1:]], "--resume", "--harness", "agy")
        resume = self.launch("--resume", "--context", "Discuss sample")
        self.assertEqual(json.loads(resume.stdout)["handoff"], "send_required")
        existing = {"sessions": [{"label": result["session_name"], "session_id": "fixture"}]}
        rex.write_text("#!/bin/sh\necho '" + json.dumps(existing) + "'\n")
        (self.root / "codex").unlink()
        again = self.launch("--resume")
        self.assertEqual(json.loads(again.stdout)["status"], "already_running")

        reuse = self.launch("--context", "Discuss sample")
        self.assertEqual(json.loads(reuse.stdout)["handoff"], "send_required")
        self.assertEqual(json.loads(reuse.stdout)["harness"], "codex")
        mismatch = self.launch("--harness", "agy")
        self.assertNotEqual(mismatch.returncode, 0)
        self.assertIn("codex", mismatch.stderr)
        renamed = self.launch("--name", "another-session")
        self.assertEqual(json.loads(renamed.stdout)["status"], "already_running")
        unrelated = subprocess.run(
            [sys.executable, SCRIPT, "--branch", "fix/sample"],
            cwd=self.root, env=self.env, capture_output=True, text=True,
        )
        self.assertNotEqual(unrelated.returncode, 0)
        self.assertIn("session label", unrelated.stderr)
        self.assertNotIn(b"refs/heads/fix/sample", self.git("show-ref"))

    def test_precedence(self):
        self.env["AGENT_WORKTREE_HARNESS"] = "codex"
        self.check_plan("codex", ["codex"])
        self.check_plan("agy", AGY, "--harness", "agy", "--no-bolt")

    def test_invalid_before_mutation(self):
        before = self.git("show-ref")
        for args in [("--harness", "invalid"), ()]:
            with self.subTest(args=args):
                if not args:
                    self.env["AGENT_WORKTREE_HARNESS"] = "invalid"
                result = self.launch(*args)
                self.assertEqual(self.git("show-ref"), before)
                self.assertFalse((self.root / ".worktrees").exists())
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("invalid", result.stderr)


if __name__ == "__main__":
    unittest.main()
