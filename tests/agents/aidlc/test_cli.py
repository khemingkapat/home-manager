"""Exercise the public CLI in real disposable repositories."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

CLI = Path(__file__).resolve().parents[3] / "agents/plugins/aidlc/cli.py"


class Workflow(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.cwd = self.root / "src"
        self.cwd.mkdir()
        self.git("init", "-q", "-b", "main")
        self.git("commit", "--no-gpg-sign", "-qm", "base", "--allow-empty")

    def git(self, *args):
        subprocess.run(["git", "-c", "user.email=test@example.org", "-c", "user.name=Fixture",
                        *args], cwd=self.root, check=True)

    def cli(self, *args, fail=None):
        result = subprocess.run([sys.executable, CLI, *args], cwd=self.cwd,
                                text=True, capture_output=True)
        if fail:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(fail, result.stderr)
            return
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def plan(self, *args):
        state = self.cli("start", "demo", *args)
        spec = self.root / state["spec"]
        spec.parent.mkdir(parents=True, exist_ok=True)
        spec.write_text("Return 42. Reject empty requests.")
        self.cli("gap", "--evidence", "Caller to service to response")
        self.cli("spec", "--allow", "src/main.py", "src/test.py")
        return self.cli("audit-spec", "--evidence", "Independent review passed")

    def test_strict(self):
        state = self.plan()
        self.assertEqual(state["phase"], "ab")
        self.assertEqual(state["mode"], "strict")
        self.assertEqual(self.cli("status")["unit"], "demo")
        self.cli("start", "other", fail="active")
        self.cli("tests", "--evidence", "failed", "--test", "src/test.py", fail="expected ab")
        self.cli("audit-tests", fail="expected ab")
        self.assertEqual(self.cli("status")["phase"], "ab")

    def test_missing_evidence(self):
        self.cli("start", "demo")
        self.cli("gap", "--evidence", " ", fail="evidence")
        self.cli("gap", "--evidence", "reviewed")
        self.cli("spec", "--allow", "../escape", fail="path")
        self.cli("spec", "--allow", "src/main.py", fail="spec")

    def test_stale_spec_review(self):
        self.plan()
        self.git("commit", "--no-gpg-sign", "-qm", "new head", "--allow-empty")
        self.cli("check", fail="revision")

    def test_existing_spec(self):
        spec = self.root / "docs/aidlc/units/demo.md"
        spec.parent.mkdir(parents=True)
        spec.write_text("Archived spec")
        self.cli("start", "demo", fail="existing spec")
        self.assertEqual(spec.read_text(), "Archived spec")

    def test_legacy(self):
        directory = self.root / ".aidlc"
        directory.mkdir()
        (directory / "gate_c_old.manifest").write_text("old lock")
        self.cli("start", "demo", fail="legacy")

    def test_tracked_layout(self):
        (self.root / "docs/aidlc").mkdir(parents=True)
        state = self.plan()
        self.assertEqual(state["spec"], "docs/aidlc/units/demo.md")
        (self.root / state["spec"]).write_text("different spec")
        self.cli("check", fail="spec")

if __name__ == "__main__":
    unittest.main()
