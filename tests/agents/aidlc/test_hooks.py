import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


HOOK = Path(__file__).resolve().parents[3] / "agents/plugins/aidlc/hooks.py"


class HookTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        subprocess.run(["git", "init", "-q", self.root], check=True)
        self.cwd = self.root / "src"
        self.cwd.mkdir()
        folder = self.root / ".aidlc"
        folder.mkdir()
        self.state = folder / "state.json"
        self.manifest = folder / "gate_c_calc.manifest"
        (self.root / "test file").write_bytes(b"checked")
        sha = hashlib.sha256(b"checked").hexdigest()
        self.state.write_text(json.dumps(dict(unit="calc", phase="implement", mode="strict",
                                              locked={"test file": sha})))
        self.manifest.write_text(f"{sha}  test file\n")

    def run_hook(self, harness, event="guard", **payload):
        payload.setdefault("cwd", str(self.cwd))
        result = subprocess.run([sys.executable, HOOK, harness, event], cwd=self.root,
                                input=json.dumps(payload), capture_output=True, text=True,
                                check=True, timeout=10)
        return json.loads(result.stdout)

    def codex(self, name, command):
        result = self.run_hook("codex", tool_name=name, tool_input={"command": command})
        if result:
            self.assertEqual(result["hookSpecificOutput"]["permissionDecision"], "deny")
        return bool(result)

    def agy(self, name, **args):
        result = self.run_hook("agy", toolCall={"name": name, "args": args})
        if result:
            self.assertEqual(result["decision"], "deny")
        return bool(result)

    def test_recovery(self):
        out = self.run_hook("codex", "start")
        self.assertIn("calc", out["hookSpecificOutput"]["additionalContext"])
        out = self.run_hook("agy", "start", cwd=None, workspacePaths=[str(self.cwd)])
        self.assertIn("implement", out["injectSteps"][0]["systemMessage"]["systemMessage"])

    def test_patch(self):
        for op in ["Add File", "Update File", "Delete File", "Move to"]:
            patch = f"*** Begin Patch\n*** Update File: safe\n*** {op}: ../test file\n*** End Patch"
            self.assertTrue(self.codex("apply_patch", patch))
        self.assertFalse(self.codex("apply_patch", "*** Begin Patch\n*** Add File: safe\n+x\n*** End Patch"))

    def test_edit(self):
        (self.cwd / "alias").symlink_to("../test file")
        self.assertTrue(self.agy("edit_file", Path="alias"))
        self.assertTrue(self.agy("write_file", TargetFile=str(self.root / "test file")))
        self.assertFalse(self.agy("write_file", path="safe"))
        self.assertTrue(self.agy("edit_file", unknown="file"))

    def test_shell(self):
        for command in ["echo x>>'../test file'", "cd .. && rm 'test file'",
                        "cat x | tee '../test file'", "sed -i s/a/b/ '../test file'",
                        "mv safe '../test file'", "rm -rf ../.aidlc", ">../.aidlc/state.json"]:
            self.assertTrue(self.codex("Bash", command), command)
            self.assertTrue(self.agy("run_command", CommandLine=command), command)
        for command in ["git diff -- '../test file'", "cat '../test file' > safe",
                        "python3 /path/aidlc.py status", "cp '../test file' safe"]:
            self.assertFalse(self.codex("Bash", command), command)

    def test_invalid_lock(self):
        for data in ["", "bad", "a" * 64 + "  wrong\n"]:
            self.manifest.write_text(data)
            self.assertTrue(self.agy("edit_file", Path="safe"))
        self.manifest.unlink()
        self.assertTrue(self.codex("Bash", "touch safe"))
        self.state.write_text("{")
        self.assertTrue(self.agy("edit_file", Path="safe"))

    def test_legacy_and_inactive(self):
        self.state.unlink()
        self.assertTrue(self.agy("edit_file", Path="../test file"))
        self.assertIn("Legacy", str(self.run_hook("codex", "start")))
        self.manifest.unlink()
        for harness in ["agy", "codex"]:
            self.assertEqual(self.run_hook(harness, "start"), {})
            self.assertEqual(self.run_hook(harness), {})


if __name__ == "__main__":
    unittest.main()
