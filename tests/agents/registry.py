"""Exercise the registry CLI without changing either harness."""

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "agents/tools/skill-registry.py"


class RegistryTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.output = self.root / "registry"
        self.base = self.skill("skills/base", "base")

    def skill(self, path, name):
        directory = self.root / path
        directory.mkdir(parents=True)
        (directory / "SKILL.md").write_text(f"---\nname: {name}\n---\nRead resource.txt")
        (directory / "resource.txt").write_text("pilot")
        return directory

    def refresh(self, *, root=None, reject=False):
        result = subprocess.run(
            [sys.executable, SCRIPT, root or self.root, self.output],
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode != 0, reject, result.stderr)

    def test_refresh(self):
        self.refresh()
        first = self.output.resolve()
        self.refresh()
        self.assertEqual(first, self.output.resolve())
        trial = self.skill("experimental/trial", "trial")
        self.refresh()
        self.assertFalse(first.parent.exists())
        self.assertTrue(self.output.is_symlink())
        self.assertEqual((self.output / "trial/resource.txt").read_text(), "pilot")
        self.assertEqual((self.output / "trial").resolve(), trial)
        shutil.rmtree(trial)
        self.refresh()
        self.assertEqual(list(self.output.iterdir()), [self.output / "base"])

    def test_invalid_trials_preserve_view(self):
        self.refresh()
        original = self.output.readlink()
        for directory, name in (("base", "different"), ("other", "'BASE'"),
                                ("other", "[]"), ("other", "[invalid")):
            with self.subTest(directory=directory, name=name):
                trial = self.skill(f"experimental/{directory}", name)
                self.refresh(reject=True)
                self.assertEqual(self.output.readlink(), original)
                self.assertEqual((self.output / "base").resolve(), self.base)
                shutil.rmtree(trial)

    def test_unmanaged_output(self):
        self.output.mkdir()
        self.refresh(reject=True)
        self.output.rmdir()
        for target in (self.base, self.root / "missing"):
            self.output.symlink_to(target)
            self.refresh(reject=True)
            self.assertEqual(self.output.readlink(), target)
            self.output.unlink()

    def test_user_addition(self):
        self.refresh()
        extra = self.output / "manual"
        extra.write_text("keep")
        self.skill("experimental/trial", "trial")
        self.refresh(reject=True)
        self.assertEqual(extra.read_text(), "keep")

    def test_reserved_plugin_name(self):
        self.skill("experimental/other", "bolt")
        result = subprocess.run([sys.executable, SCRIPT, self.root, self.output, "--reserve", "bolt"],
                                capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("collision", result.stderr)
        self.assertFalse(self.output.exists())

    def test_activation_preflight(self):
        output = self.root / "absent" / "current"
        command = [sys.executable, SCRIPT, self.root, output, "--check"]
        subprocess.run(command, check=True)
        self.assertFalse(output.parent.exists())
        self.skill("experimental/trial", "base")
        result = subprocess.run(command, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("collision", result.stderr)
        self.assertFalse(output.parent.exists())

    def test_repository_inventory(self):
        root = REPO / "agents"
        self.refresh(root=root)
        expected = {
            p.parent.resolve()
            for collection in ("skills", "experimental")
            for p in (root / collection).glob("*/SKILL.md")
            if not p.parent.name.startswith(".")
        }
        self.assertTrue(expected)
        self.assertEqual({p.resolve() for p in self.output.iterdir()}, expected)


if __name__ == "__main__":
    unittest.main()
