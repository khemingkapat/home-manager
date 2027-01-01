import json
import subprocess
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
FLAKE_REF = f"path:{REPO_ROOT}"


def _run_backward(binary: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [str(binary), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        check=False,
    )


class TestBackwardCLI(unittest.TestCase):
    binary: Path

    @classmethod
    def setUpClass(cls) -> None:
        flake_lit = json.dumps(FLAKE_REF)
        expr = (
            f"let flake = builtins.getFlake {flake_lit}; "
            "matches = builtins.filter "
            '(p: (p.pname or p.name or "") == "backward") '
            "flake.homeConfigurations.khemi.config.home.packages; "
            "in if matches == [] "
            'then throw "backward not found in homeConfigurations.khemi.config.home.packages" '
            "else builtins.head matches"
        )
        result = subprocess.run(
            [
                "nix",
                "build",
                "--offline",
                "--no-link",
                "--print-out-paths",
                "--impure",
                "--expr",
                expr,
            ],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        if result.returncode != 0:
            raise AssertionError(
                "Failed to build 'backward' from homeConfigurations.khemi.config.home.packages.\n"
                f"stdout: {result.stdout}\n"
                f"stderr: {result.stderr}"
            )
        out_path = result.stdout.strip().splitlines()[0]
        binary = Path(out_path) / "bin" / "backward"
        if not binary.is_file():
            raise AssertionError(f"Expected built binary at {binary}, but it does not exist.")
        cls.binary = binary

    def test_ac1_basic_text(self) -> None:
        res = _run_backward(self.binary, "hello world")
        self.assertEqual(res.returncode, 0)
        self.assertEqual(res.stdout, "dlrow olleh\n")
        self.assertEqual(res.stderr, "")

    def test_ac2_empty_string(self) -> None:
        res = _run_backward(self.binary, "")
        self.assertEqual(res.returncode, 0)
        self.assertEqual(res.stdout, "\n")
        self.assertEqual(res.stderr, "")

    def test_ac3_leading_dashes_not_interpreted_as_flags(self) -> None:
        for arg, expected in [("-n", "n-\n"), ("--help", "pleh--\n")]:
            with self.subTest(arg=arg):
                res = _run_backward(self.binary, arg)
                self.assertEqual(res.returncode, 0)
                self.assertEqual(res.stdout, expected)
                self.assertEqual(res.stderr, "")

    def test_ac4_utf8_and_embedded_newline(self) -> None:
        for arg, expected in [("สวัสดี", "ีดสัวส\n"), ("ab\ncd", "dc\nba\n")]:
            with self.subTest(arg=arg):
                res = _run_backward(self.binary, arg)
                self.assertEqual(res.returncode, 0)
                self.assertEqual(res.stdout, expected)
                self.assertEqual(res.stderr, "")

    def test_ac5_zero_arguments_rejected(self) -> None:
        res = _run_backward(self.binary)
        self.assertEqual(res.returncode, 2)
        self.assertEqual(res.stdout, "")
        self.assertIn("usage", res.stderr.lower())

    def test_ac6_two_or_more_arguments_rejected(self) -> None:
        for args in [("a", "b"), ("a", "b", "c")]:
            with self.subTest(args=args):
                res = _run_backward(self.binary, *args)
                self.assertEqual(res.returncode, 2)
                self.assertEqual(res.stdout, "")
                self.assertIn("usage", res.stderr.lower())


class TestBackwardFlakeIntegration(unittest.TestCase):
    def test_ac7_khemi_wsl_includes_backward(self) -> None:
        flake_lit = json.dumps(FLAKE_REF)
        expr = (
            "builtins.any "
            '(p: (p.pname or p.name or "") == "backward") '
            f"(builtins.getFlake {flake_lit}).homeConfigurations.khemi-wsl.config.home.packages"
        )
        result = subprocess.run(
            ["nix", "eval", "--offline", "--impure", "--expr", expr],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(
            result.returncode,
            0,
            msg=f"nix eval failed:\nstdout: {result.stdout}\nstderr: {result.stderr}",
        )
        self.assertEqual(result.stdout.strip(), "true")

    def test_ac7_nixpkgs_fmt_check(self) -> None:
        module_path = REPO_ROOT / "modules" / "common" / "backward.nix"
        self.assertTrue(module_path.is_file(), f"Missing {module_path}")
        result = subprocess.run(
            ["nixpkgs-fmt", "--check", str(module_path)],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(
            result.returncode,
            0,
            msg=f"nixpkgs-fmt --check failed:\nstdout: {result.stdout}\nstderr: {result.stderr}",
        )


if __name__ == "__main__":
    unittest.main()
