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
