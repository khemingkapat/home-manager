import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "agents/plugins/aidlc"))
import integrity


class IntegrityTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.test = self.root / "test one"
        self.test.write_bytes(b"abc")
        self.digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    def test_snapshot_requires_unique_regular_files_inside_root(self):
        name = self.test.name
        self.assertEqual(integrity.snapshot(self.root, [name]), {name: self.digest})
        (self.root / "link").symlink_to(self.root)
        self.test.with_name("alias").symlink_to(self.test)
        for paths in ([], [""], ["."], ["missing"], [name, name], [str(self.test)],
                      ["../outside"], ["alias"], ["link/test one"], ["./test one"]):
            with self.subTest(paths=paths), self.assertRaises(ValueError):
                integrity.snapshot(self.root, paths)

    def test_manifest_and_disk_must_match_approved_tests(self):
        manifest = self.root / "manifest"
        expected = {self.test.name: self.digest}
        line = f"{self.digest}  test one\n".encode()
        with self.assertRaises(ValueError):
            integrity.verify(self.root, manifest, expected)
        for data in (b"", b"\xff", line[:-1], line + line, line.replace(b"  ", b" "),
                     line + line.replace(b"one", b"two"), line.replace(b"one", b"two"),
                     line.replace(b"\n", b"\r\n"), b"0" * 64 + b"  test one\n"):
            manifest.write_bytes(data)
            with self.subTest(data=data), self.assertRaises(ValueError):
                integrity.verify(self.root, manifest, expected)
        manifest.write_bytes(line)
        integrity.verify(self.root, manifest, expected)
        self.test.write_bytes(b"edited")
        with self.assertRaises(ValueError):
            integrity.verify(self.root, manifest, expected)
        manifest.write_text(f"{integrity.snapshot(self.root, [self.test.name])[self.test.name]}  test one\n")
        with self.assertRaises(ValueError):
            integrity.verify(self.root, manifest, expected)
        self.test.unlink()
        manifest.write_bytes(line)
        with self.assertRaises(ValueError):
            integrity.verify(self.root, manifest, expected)

    def test_scope_keeps_each_git_layer_and_both_rename_paths(self):
        def git(*args):
            return subprocess.check_output(
                ["git", "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
                 "-c", "commit.gpgsign=false", *args], cwd=self.root, text=True
            ).strip()

        git("init", "-q")
        for name in ("deleted", "staged", "committed", "unstaged"):
            (self.root / name).write_text(name)
        git("add", ".")
        git("commit", "-qm", "base")
        base = git("rev-parse", "HEAD")
        self.assertEqual(integrity.changed(self.root, base), set())
        git("mv", "test one", "test two")
        (self.root / "committed").write_text("new")
        git("commit", "-qam", "change")
        (self.root / "committed").write_text("committed")
        (self.root / "staged").write_text("new")
        git("add", ".")
        (self.root / "staged").write_text("staged")
        (self.root / "deleted").unlink()
        (self.root / "unstaged").write_text("new")
        (self.root / ".hidden\nfile").touch()
        self.assertEqual(integrity.changed(self.root, base), {
            "test one", "test two", "deleted", "staged", "committed", "unstaged", ".hidden\nfile"
        })
