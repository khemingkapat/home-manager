"""Approval, recovery and closure through the installed scripts' public interfaces."""
import json
import subprocess
import sys
import unittest

import test_cli


class Lifecycle(unittest.TestCase):
    def setUp(self):
        self.repo = test_cli.Workflow()
        self.addCleanup(self.repo.doCleanups)
        self.repo.setUp()
        self.cli = self.repo.cli

    def gate(self, step, actor, revision=None, evidence="decision recorded", reject=False):
        before = self.cli("status")
        self.assertEqual(before["phase"], step)
        args = [step, "--actor", actor, "--revision", revision or before["revision"],
                "--evidence", evidence]
        if reject:
            result = subprocess.run([sys.executable, test_cli.CLI, *args], cwd=self.repo.cwd,
                                    capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn("Traceback", result.stderr)
            self.assertEqual(self.cli("status"), before)
            return
        state = self.cli(*args)
        self.assertEqual(state["history"][-1]["actor"], actor)

    def test_strict_rejects_invalid_decisions(self):
        self.repo.plan()
        self.gate("ab", "agent", reject=True)
        self.gate("ab", "chat", revision="0" * 64, reject=True)
        self.gate("ab", "chat", evidence=" ", reject=True)
        self.gate("ab", "chat")

    def test_delegation_requires_scope(self):
        for mode in ("milestone", "autonomous"):
            self.cli("start", "demo", "--mode", mode, fail="authorization")
        self.cli("start", "demo", "--mode", "autonomous", "--authorization", "human scope",
                 "--intermediate", fail="milestone")

    def cycle(self, mode, intermediate=False):
        options = ["--mode", mode]
        if mode != "strict":
            options.extend(["--authorization", "human scope"])
        if intermediate:
            options.append("--intermediate")
        main = self.repo.cwd / "main.py"
        main.write_text("result = 0\n")
        self.repo.git("add", "src/main.py")
        self.repo.git("commit", "--no-gpg-sign", "-qm", "existing behavior")
        self.repo.plan(*options)
        actor = "chat" if mode == "strict" else "agent"
        self.gate("ab", actor)
        test = self.repo.cwd / "test.py"
        original = "from main import result\nassert result == 42\n"
        test.write_text(original)
        red = subprocess.run([sys.executable, "-B", test], capture_output=True, text=True)
        self.assertIn("AssertionError", red.stderr)
        self.cli("tests", "--test", "src/test.py", "--evidence", red.stderr)
        self.cli("audit-tests", "--evidence", "Reviewed assertion and failure")
        if mode == "strict":
            self.gate("c", "agent", reject=True)
            self.check_resume()
        if mode == "strict":
            test.write_text("assert True\n")
            self.repo.git("add", "src/test.py")
            test.write_text(original)
            self.gate("c", actor, reject=True)
            self.repo.git("add", "src/test.py")
        self.gate("c", actor)
        main.write_text("result = 42\n")
        self.cli("implement", "--evidence", "Implemented result")
        subprocess.run([sys.executable, "-B", test], check=True)
        # Verification must not require a writable Git index (Codex workspace sandbox).
        lock = self.repo.root / ".git/index.lock"
        lock.write_text("fixture")
        self.cli("green", "--evidence", "python test.py passed")
        self.cli("verify", "--evidence", "Independent rerun passed")
        if mode == "strict":
            test.write_text("assert True\n")
            self.gate("d", "chat", reject=True)
            test.write_text(original)
        if mode == "strict":
            permissions = main.stat().st_mode
            main.chmod(permissions ^ 0o100)
            self.gate("d", "chat", reject=True)
            main.chmod(permissions)
        if not intermediate:
            self.gate("d", "agent", reject=True)
        self.gate("d", "agent" if intermediate else "chat")
        manifest = self.repo.root / ".aidlc/gate_c_demo.manifest"
        saved = manifest.read_bytes()
        closed = self.cli("close", "--evidence", "Recorded outcome")
        self.assertEqual(lock.read_text(), "fixture")
        lock.unlink()
        self.assertEqual(closed["phase"], "done")
        self.assertEqual(closed["locked"], {})
        directory = self.repo.root / ".aidlc"
        self.assertFalse((directory / "gate_c_demo.manifest").exists())
        archive = json.loads((directory / "demo.closed.json").read_text())
        self.assertEqual(archive["history"], closed["history"])
        self.assertEqual(archive["phase"], "done")
        manifest.write_bytes(saved)  # interrupted after recording done
        self.assertEqual(self.cli("close"), closed)
        self.assertFalse(manifest.exists())
        self.cli("start", "next")

    def check_resume(self):
        for harness, payload in (("codex", {"cwd": str(self.repo.cwd)}),
                                 ("agy", {"workspacePaths": [str(self.repo.root)]})):
            output = subprocess.check_output(
                [sys.executable, test_cli.CLI.with_name("hooks.py"), harness, "start"],
                input=json.dumps(payload), text=True, cwd=self.repo.root.parent)
            self.assertIn("Unit demo, phase c, mode strict", output)

    def test_strict(self):
        self.cycle("strict")

    def test_milestone(self):
        self.cycle("milestone")

    def test_intermediate_milestone(self):
        self.cycle("milestone", intermediate=True)

    def test_autonomous(self):
        self.cycle("autonomous")

    def test_concurrent_start_has_one_winner(self):
        workers = [subprocess.Popen([sys.executable, test_cli.CLI, "start", unit],
                                    cwd=self.repo.cwd, stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, text=True)
                   for unit in ("first", "second")]
        outputs = [worker.communicate() for worker in workers]
        winners = [json.loads(out) for worker, (out, _) in zip(workers, outputs)
                   if worker.returncode == 0]
        self.assertEqual(winners, [self.cli("status")])
