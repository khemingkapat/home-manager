"""Offline unit and Nix evaluation tests for unit `bolt-loop` (AC-1 through AC-6)."""

from __future__ import annotations

import contextlib
from datetime import datetime, timedelta
import fcntl
import importlib.util
import inspect
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "agents" / "tools" / "bolt_loop.py"
NIX_MODULE = ROOT / "modules" / "common" / "bolt-loop.nix"


def load_bolt_loop_module():
    """Lazily load agents/tools/bolt_loop.py so missing implementation fails per test."""
    if not SCRIPT.is_file():
        raise AssertionError(f"Missing implementation file: {SCRIPT}")
    spec = importlib.util.spec_from_file_location("bolt_loop", SCRIPT)
    if spec is None or spec.loader is None:
        raise AssertionError(f"Unable to load module spec for {SCRIPT}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


class BoltLoopTestCase(unittest.TestCase):
    """Shared offline test harness with isolated PATH, fake binaries, and temp git repo."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir()
        self.home_dir = self.root / "home"
        self.home_dir.mkdir()

        git_path = shutil.which("git")
        self.assertIsNotNone(git_path, "git executable required for tests")
        (self.bin_dir / "git").symlink_to(git_path)

        self.env = {
            "HOME": str(self.home_dir),
            "PATH": str(self.bin_dir),
        }
        self.repo = self.make_repo("repo")

    def make_repo(self, name: str, *, with_commit: bool = True) -> Path:
        repo = self.root / name
        repo.mkdir(parents=True, exist_ok=True)
        subprocess.run(
            ["git", "init", "-q", "-b", "main"],
            cwd=repo,
            env=self.env,
            check=True,
        )
        if with_commit:
            subprocess.run(
                [
                    "git",
                    "-c",
                    "user.name=Test",
                    "-c",
                    "user.email=test@example.org",
                    "commit",
                    "--no-gpg-sign",
                    "-qm",
                    "initial",
                    "--allow-empty",
                ],
                cwd=repo,
                env=self.env,
                check=True,
            )
        return repo

    def write_fake_bin(self, name: str, python_source: str) -> Path:
        """Create an executable fake command in self.bin_dir backed by Python."""
        script_py = self.bin_dir / f"_{name}_impl.py"
        script_py.write_text(python_source, encoding="utf-8")
        wrapper = self.bin_dir / name
        wrapper.write_text(
            f'#!/bin/sh\nexec "{sys.executable}" "{script_py}" "$@"\n',
            encoding="utf-8",
        )
        wrapper.chmod(0o755)
        return wrapper

    def run_cli(
        self,
        args: list[str],
        *,
        env: dict[str, str] | None = None,
        cwd: Path | None = None,
    ) -> subprocess.CompletedProcess[str]:
        self.assertTrue(SCRIPT.is_file(), f"Missing implementation file: {SCRIPT}")
        return subprocess.run(
            [sys.executable, str(SCRIPT), *args],
            cwd=cwd or self.repo,
            env=env or self.env,
            capture_output=True,
            text=True,
        )

    def invoke_run_loop(
        self,
        mod,
        argv: list[str],
        *,
        now_fn,
        sleep_fn,
        env: dict[str, str] | None = None,
    ) -> tuple[int, dict, str]:
        """Invoke mod.run_loop with injectable now_fn/sleep_fn across common signatures."""
        self.assertTrue(hasattr(mod, "run_loop"), "bolt_loop must expose run_loop(...)")
        sig = inspect.signature(mod.run_loop)
        self.assertIn("now_fn", sig.parameters, "run_loop must accept now_fn")
        self.assertIn("sleep_fn", sig.parameters, "run_loop must accept sleep_fn")

        run_env = env or self.env
        kwargs: dict[str, object] = {"now_fn": now_fn, "sleep_fn": sleep_fn}
        if "env" in sig.parameters:
            kwargs["env"] = run_env

        def _parse_argv():
            if hasattr(mod, "parse_args"):
                return mod.parse_args(argv)
            if hasattr(mod, "build_parser"):
                return mod.build_parser().parse_args(argv)
            if hasattr(mod, "create_parser"):
                return mod.create_parser().parse_args(argv)
            raise AssertionError(
                "bolt_loop.run_loop requires parsed args, but no parse_args/build_parser found"
            )

        buf = io.StringIO()
        with mock.patch.dict(os.environ, run_env, clear=True), contextlib.redirect_stdout(buf):
            if "argv" in sig.parameters:
                ret = mod.run_loop(argv=argv, **kwargs)
            else:
                positional_required = [
                    p
                    for p in sig.parameters.values()
                    if p.kind
                    in (
                        inspect.Parameter.POSITIONAL_ONLY,
                        inspect.Parameter.POSITIONAL_OR_KEYWORD,
                    )
                    and p.default is inspect.Parameter.empty
                ]
                if len(positional_required) == 1:
                    parsed = _parse_argv()
                    ret = mod.run_loop(parsed, **kwargs)
                else:
                    parsed = _parse_argv()
                    for k, v in vars(parsed).items():
                        if k in sig.parameters and k not in kwargs:
                            kwargs[k] = v
                    ret = mod.run_loop(**kwargs)

        stdout_text = buf.getvalue()
        if isinstance(ret, tuple) and len(ret) == 2:
            exit_code, summary = ret
            return int(exit_code), summary, stdout_text
        if isinstance(ret, dict):
            return 0, ret, stdout_text
        if isinstance(ret, int):
            summary = json.loads(stdout_text) if stdout_text.strip() else {}
            return ret, summary, stdout_text
        raise AssertionError(f"Unexpected return value from run_loop: {ret!r}")


class TestAC1PrefilterAndDryRun(BoltLoopTestCase):
    """AC-1: Pre-filter, digit-boundary PR matching, zero-token empty queue, read-only dry-run."""

    def test_ac1_empty_queue_skips_judge_and_dry_run_is_readonly(self):
        gh_log = self.root / "gh_calls.jsonl"
        wt_marker = self.root / "worktree_called"
        judge_marker = self.root / "judge_called"

        issues = [
            {"number": 1, "title": "Skip no-auto", "body": "", "labels": [{"name": "No-Auto"}]},
            {"number": 2, "title": "Skip active", "body": "", "labels": [{"name": "In-Progress"}]},
            {"number": 3, "title": "Skip review", "body": "", "labels": [{"name": "IN-REVIEW"}]},
            {"number": 4, "title": "Skip human", "body": "", "labels": [{"name": "Needs-Human"}]},
            {"number": 5, "title": "Has branch PR", "body": "", "labels": []},
            {"number": 6, "title": "Has body PR", "body": "", "labels": []},
        ]
        prs = [
            {"number": 101, "title": "Branch match", "headRefName": "feat/issue-5", "body": ""},
            {"number": 102, "title": "Body match", "headRefName": "feat/other", "body": "Fixes #6."},
        ]

        self.write_fake_bin(
            "gh",
            f"""
import json, os, sys
with open({str(gh_log)!r}, "a", encoding="utf-8") as fh:
    fh.write(json.dumps({{"argv": sys.argv[1:], "cwd": os.getcwd()}}) + "\\n")
args = sys.argv[1:]
if args[:2] == ["issue", "list"]:
    print(json.dumps({issues!r}))
elif args[:2] == ["pr", "list"]:
    print(json.dumps({prs!r}))
else:
    sys.exit(1)
""",
        )
        self.write_fake_bin(
            "agent-worktree",
            f"""
from pathlib import Path
Path({str(wt_marker)!r}).write_text("called", encoding="utf-8")
raise SystemExit(1)
""",
        )
        sentinel = self.write_fake_bin(
            "sentinel-judge",
            f"""
from pathlib import Path
Path({str(judge_marker)!r}).write_text("called", encoding="utf-8")
raise SystemExit(99)
""",
        )

        lock_dir = self.root / "no_lock_dir"
        log_dir = self.root / "no_log_dir"
        res = self.run_cli(
            [
                "--dry-run",
                "--repo",
                str(self.repo),
                "--judge",
                "cmd",
                "--judge-cmd",
                str(sentinel),
                "--lock-file",
                str(lock_dir / "runner.lock"),
                "--log-dir",
                str(log_dir),
            ]
        )

        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertFalse(judge_marker.exists(), "Judge must NOT be invoked when 0 candidates remain")
        self.assertFalse(wt_marker.exists(), "agent-worktree must NOT be called in --dry-run")
        self.assertFalse(lock_dir.exists(), "--dry-run must not create lock directory")
        self.assertFalse(log_dir.exists(), "--dry-run must not create log directory")

        gh_calls = [
            json.loads(line)
            for line in gh_log.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]
        self.assertFalse(
            any(c["argv"][:2] == ["issue", "edit"] for c in gh_calls),
            f"Unexpected gh issue edit in --dry-run: {gh_calls}",
        )

        summary = json.loads(res.stdout)
        self.assertTrue(summary["dry_run"])
        self.assertEqual(len(summary["repos"]), 1)
        self.assertEqual(summary["repos"][0]["selected"], [])
        self.assertEqual(summary["repos"][0]["results"], [])

    def test_ac1_digit_boundary_pr_matching_keeps_issue_1_eligible(self):
        issues = [
            {"number": 1, "title": "Eligible issue 1", "body": "Concrete task", "labels": []},
            {"number": 2, "title": "Covered by branch", "body": "", "labels": []},
            {"number": 3, "title": "Covered by body", "body": "", "labels": []},
            {"number": 10, "title": "Covered by title", "body": "", "labels": []},
        ]
        prs = [
            {"number": 201, "title": "PR for 2", "headRefName": "feat/issue-2", "body": ""},
            {"number": 202, "title": "PR for 3", "headRefName": "feat/three", "body": "Closes #3"},
            {
                "number": 203,
                "title": "WIP #10",
                "headRefName": "feat/ten",
                "body": "Relates to #10 and #100",
            },
        ]

        self.write_fake_bin(
            "gh",
            f"""
import json, sys
args = sys.argv[1:]
if args[:2] == ["issue", "list"]:
    print(json.dumps({issues!r}))
elif args[:2] == ["pr", "list"]:
    print(json.dumps({prs!r}))
else:
    sys.exit(1)
""",
        )
        # Judge intentionally selects 1, 2, 3, 10; pre-filtering + unknown-issue dropping
        # must leave ONLY #1 because #2, #3, #10 are excluded by open PRs while #1 is not
        # falsely matched by #10 or #100.
        judge_bin = self.write_fake_bin(
            "echo-judge",
            """
import json, sys
_ = sys.stdin.read()
print(json.dumps({
    "selected": [
        {"issue": 1, "reason": "eligible"},
        {"issue": 2, "reason": "excluded branch"},
        {"issue": 3, "reason": "excluded body"},
        {"issue": 10, "reason": "excluded title"},
    ],
    "skipped": []
}))
""",
        )

        res = self.run_cli(
            [
                "--dry-run",
                "--repo",
                str(self.repo),
                "--judge",
                "cmd",
                "--judge-cmd",
                str(judge_bin),
                "--max-issues",
                "5",
            ]
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        summary = json.loads(res.stdout)
        selected_nums = [item["issue"] for item in summary["repos"][0]["selected"]]
        self.assertEqual(selected_nums, [1])


class TestAC2SwappableJudgeBackends(BoltLoopTestCase):
    """AC-2: Swappable LLM-as-a-Judge backends (agy, codex, cmd) + dedup/unknown/cap."""

    def _sample_candidates(self):
        return [
            {"number": 10, "title": "Fix parser", "body": "Details", "labels": []},
            {"number": 11, "title": "Add docs", "body": "Details", "labels": []},
            {"number": 12, "title": "Refactor CLI", "body": "Details", "labels": []},
        ]

    def test_ac2_agy_backend_default_and_with_model(self):
        mod = load_bolt_loop_module()
        capture = self.root / "agy_capture.json"
        self.write_fake_bin(
            "agy",
            f"""
import json, sys
from pathlib import Path
argv = sys.argv[1:]
schema_path = argv[argv.index("--json-schema") + 1]
schema_obj = json.loads(Path(schema_path).read_text(encoding="utf-8"))
Path({str(capture)!r}).write_text(json.dumps({{
    "argv": argv,
    "schema_path": schema_path,
    "schema_valid": isinstance(schema_obj, dict),
}}), encoding="utf-8")
print(json.dumps({{
    "selected": [{{"issue": 10, "reason": "independent"}}],
    "skipped": [{{"issue": 11, "reason": "later"}}]
}}))
""",
        )

        # Default backend ("agy") without model
        result = mod.judge_issues(
            self._sample_candidates(),
            [],
            ["abc1234 initial"],
            max_select=2,
            env=self.env,
            cwd=self.repo,
        )
        rec = json.loads(capture.read_text(encoding="utf-8"))
        argv = rec["argv"]
        self.assertTrue(rec["schema_valid"])
        self.assertFalse(Path(rec["schema_path"]).exists(), "Temp schema file should be cleaned up")
        self.assertIn("-p", argv)
        self.assertIn("--json-schema", argv)
        self.assertIn("--disable-slash-commands", argv)
        self.assertIn("--sandbox", argv)
        self.assertIn("--print-timeout", argv)
        self.assertEqual(argv[argv.index("--print-timeout") + 1], "120s")
        self.assertNotIn("--model", argv)
        self.assertEqual(result["selected"], [{"issue": 10, "reason": "independent"}])

        # With model set
        mod.judge_issues(
            self._sample_candidates(),
            [],
            ["abc1234 initial"],
            max_select=2,
            backend="agy",
            model="gemini-pro",
            env=self.env,
            cwd=self.repo,
        )
        rec_model = json.loads(capture.read_text(encoding="utf-8"))
        argv_m = rec_model["argv"]
        self.assertIn("--model", argv_m)
        self.assertEqual(argv_m[argv_m.index("--model") + 1], "gemini-pro")

    def test_ac2_codex_backend_default_and_with_model(self):
        mod = load_bolt_loop_module()
        capture = self.root / "codex_capture.json"
        self.write_fake_bin(
            "codex",
            f"""
import json, sys
from pathlib import Path
argv = sys.argv[1:]
prompt = sys.stdin.read()
schema_path = argv[argv.index("--output-schema") + 1]
out_path = argv[argv.index("-o") + 1]
schema_obj = json.loads(Path(schema_path).read_text(encoding="utf-8"))
Path({str(capture)!r}).write_text(json.dumps({{
    "argv": argv,
    "prompt": prompt,
    "schema_path": schema_path,
    "out_path": out_path,
    "schema_valid": isinstance(schema_obj, dict),
}}), encoding="utf-8")
Path(out_path).write_text(json.dumps({{
    "selected": [{{"issue": 11, "reason": "clear scope"}}],
    "skipped": []
}}), encoding="utf-8")
""",
        )

        result = mod.judge_issues(
            self._sample_candidates(),
            [],
            ["abc1234 initial"],
            max_select=2,
            backend="codex",
            env=self.env,
            cwd=self.repo,
        )
        rec = json.loads(capture.read_text(encoding="utf-8"))
        argv = rec["argv"]
        self.assertEqual(argv[0], "exec")
        self.assertIn("--sandbox", argv)
        self.assertEqual(argv[argv.index("--sandbox") + 1], "read-only")
        self.assertIn("--ephemeral", argv)
        self.assertIn("--output-schema", argv)
        self.assertIn("-o", argv)
        self.assertNotIn("-m", argv)
        self.assertTrue(rec["prompt"].strip(), "Prompt must be passed on stdin to codex")
        self.assertTrue(rec["schema_valid"])
        self.assertFalse(Path(rec["schema_path"]).exists())
        self.assertFalse(Path(rec["out_path"]).exists())
        self.assertEqual(result["selected"], [{"issue": 11, "reason": "clear scope"}])

        # With model set
        mod.judge_issues(
            self._sample_candidates(),
            [],
            ["abc1234 initial"],
            max_select=2,
            backend="codex",
            model="o3-mini",
            env=self.env,
            cwd=self.repo,
        )
        rec_m = json.loads(capture.read_text(encoding="utf-8"))
        self.assertIn("-m", rec_m["argv"])
        self.assertEqual(rec_m["argv"][rec_m["argv"].index("-m") + 1], "o3-mini")

    def test_ac2_cmd_backend_filters_unknown_deduplicates_and_caps(self):
        mod = load_bolt_loop_module()
        prompt_capture = self.root / "cmd_prompt.txt"
        judge_bin = self.write_fake_bin(
            "custom-judge",
            f"""
import json, sys
from pathlib import Path
Path({str(prompt_capture)!r}).write_text(sys.stdin.read(), encoding="utf-8")
print(json.dumps({{
    "selected": [
        {{"issue": 999, "reason": "hallucinated"}},
        {{"issue": 12, "reason": "first valid"}},
        {{"issue": 12, "reason": "duplicate"}},
        {{"issue": 10, "reason": "second valid"}},
        {{"issue": 11, "reason": "exceeds cap"}},
    ],
    "skipped": [
        {{"issue": 888, "reason": "unknown skip"}},
        {{"issue": 11, "reason": "valid skip"}},
    ]
}}))
""",
        )

        result = mod.judge_issues(
            self._sample_candidates(),
            [],
            ["abc1234 initial"],
            max_select=2,
            backend="cmd",
            custom_cmd=str(judge_bin),
            env=self.env,
            cwd=self.repo,
        )
        self.assertTrue(prompt_capture.read_text(encoding="utf-8").strip())
        self.assertEqual(
            result["selected"],
            [
                {"issue": 12, "reason": "first valid"},
                {"issue": 10, "reason": "second valid"},
            ],
        )
        skipped_nums = [item["issue"] for item in result["skipped"]]
        self.assertNotIn(888, skipped_nums)


class TestAC3ErrorHandling(BoltLoopTestCase):
    """AC-3: CLI validation and judge error handling (exit 2, stderr diagnostic, 0 launches)."""

    def test_ac3_invalid_cli_args_exit_2_without_spawning(self):
        wt_marker = self.root / "wt_called"
        self.write_fake_bin(
            "agent-worktree",
            f"""
from pathlib import Path
Path({str(wt_marker)!r}).write_text("called", encoding="utf-8")
""",
        )
        non_git_dir = self.root / "not_a_repo"
        non_git_dir.mkdir()

        cases = [
            ("cmd_without_judge_cmd", ["--repo", str(self.repo), "--judge", "cmd"]),
            (
                "agy_with_judge_cmd",
                ["--repo", str(self.repo), "--judge", "agy", "--judge-cmd", "foo"],
            ),
            (
                "codex_with_judge_cmd",
                ["--repo", str(self.repo), "--judge", "codex", "--judge-cmd", "foo"],
            ),
            ("max_issues_zero", ["--repo", str(self.repo), "--max-issues", "0"]),
            ("invalid_cutoff", ["--repo", str(self.repo), "--cutoff", "25:99"]),
            ("missing_repo", ["--repo", str(self.root / "does_not_exist")]),
            ("non_git_repo", ["--repo", str(non_git_dir)]),
        ]

        for label, argv in cases:
            with self.subTest(case=label):
                res = self.run_cli(argv)
                self.assertEqual(res.returncode, 2, f"{label}: stderr={res.stderr!r}")
                self.assertTrue(res.stderr.strip(), f"{label}: expected diagnostic on stderr")
                self.assertFalse(wt_marker.exists(), f"{label}: agent-worktree must not be called")

    def test_ac3_malformed_json_and_nonzero_judge_exit_2(self):
        mod = load_bolt_loop_module()
        wt_marker = self.root / "wt_called"
        self.write_fake_bin(
            "agent-worktree",
            f"""
from pathlib import Path
Path({str(wt_marker)!r}).write_text("called", encoding="utf-8")
""",
        )
        issues = [{"number": 1, "title": "Task", "body": "", "labels": []}]
        self.write_fake_bin(
            "gh",
            f"""
import json, sys
if sys.argv[1:3] == ["issue", "list"]:
    print(json.dumps({issues!r}))
elif sys.argv[1:3] == ["pr", "list"]:
    print("[]")
else:
    sys.exit(1)
""",
        )
        bad_json = self.write_fake_bin("bad-json-judge", 'print("{not valid json")\n')
        failing_judge = self.write_fake_bin(
            "failing-judge",
            'import sys; sys.stderr.write("judge boom\\n"); sys.exit(1)\n',
        )

        for label, judge_path in (("malformed_json", bad_json), ("nonzero_exit", failing_judge)):
            with self.subTest(case=label):
                with self.assertRaises(mod.JudgeError):
                    mod.judge_issues(
                        issues,
                        [],
                        [],
                        max_select=1,
                        backend="cmd",
                        custom_cmd=str(judge_path),
                        env=self.env,
                        cwd=self.repo,
                    )

                res = self.run_cli(
                    [
                        "--dry-run",
                        "--repo",
                        str(self.repo),
                        "--judge",
                        "cmd",
                        "--judge-cmd",
                        str(judge_path),
                    ]
                )
                self.assertEqual(res.returncode, 2, f"{label}: stderr={res.stderr!r}")
                self.assertTrue(res.stderr.strip(), f"{label}: expected stderr diagnostic")
                self.assertFalse(wt_marker.exists(), f"{label}: agent-worktree must not be called")


class TestAC4EndToEndExecution(BoltLoopTestCase):
    """AC-4: Claim, spawn, transient poll retry, Draft PR completion, already_running, timeout."""

    def test_ac4_end_to_end_outcomes_labels_cwd_and_log(self):
        mod = load_bolt_loop_module()
        calls_log = self.root / "calls.jsonl"
        poll_state = self.root / "poll_state.json"
        poll_state.write_text(json.dumps({"pr10_polls": 0}), encoding="utf-8")

        issues = [
            {
                "number": 10,
                "title": "Issue 10",
                "body": "Body 10",
                "labels": [{"name": "ready"}],
            },
            {"number": 11, "title": "Issue 11", "body": "Body 11", "labels": []},
            {"number": 12, "title": "Issue 12", "body": "Body 12", "labels": []},
        ]

        self.write_fake_bin(
            "gh",
            f"""
import json, os, sys
from pathlib import Path
with open({str(calls_log)!r}, "a", encoding="utf-8") as fh:
    fh.write(json.dumps({{"bin": "gh", "argv": sys.argv[1:], "cwd": os.getcwd()}}) + "\\n")
args = sys.argv[1:]
if args[:2] == ["issue", "list"]:
    print(json.dumps({issues!r}))
elif args[:2] == ["issue", "edit"]:
    sys.exit(0)
elif args[:2] == ["pr", "list"]:
    if "--head" in args:
        head = args[args.index("--head") + 1]
        if head == "feat/issue-10":
            st = json.loads(Path({str(poll_state)!r}).read_text(encoding="utf-8"))
            st["pr10_polls"] += 1
            Path({str(poll_state)!r}).write_text(json.dumps(st), encoding="utf-8")
            if st["pr10_polls"] == 1:
                sys.stderr.write("transient network error\\n")
                sys.exit(1)
            print(json.dumps([{{"url": "https://github.com/org/repo/pull/100", "isDraft": True}}]))
        else:
            print("[]")
    else:
        print("[]")
else:
    sys.exit(1)
""",
        )

        self.write_fake_bin(
            "agent-worktree",
            f"""
import json, os, sys
with open({str(calls_log)!r}, "a", encoding="utf-8") as fh:
    fh.write(json.dumps({{"bin": "agent-worktree", "argv": sys.argv[1:], "cwd": os.getcwd()}}) + "\\n")
args = sys.argv[1:]
issue = args[args.index("--issue") + 1]
if issue == "11":
    print(json.dumps({{"status": "already_running", "session_name": "repo-issue-11"}}))
else:
    print(json.dumps({{"status": "launched", "session_name": f"repo-issue-{{issue}}"}}))
""",
        )

        judge_bin = self.write_fake_bin(
            "stub-judge",
            """
import json, sys
_ = sys.stdin.read()
print(json.dumps({
    "selected": [
        {"issue": 10, "reason": "first"},
        {"issue": 11, "reason": "second"},
        {"issue": 12, "reason": "third"},
    ],
    "skipped": []
}))
""",
        )

        # Fake clock so zero real sleeping occurs
        clock = [datetime(2027, 1, 1, 1, 0, 0)]

        def now_fn() -> datetime:
            return clock[0]

        def sleep_fn(seconds: float) -> None:
            clock[0] = clock[0] + timedelta(seconds=seconds)

        lock_file = self.root / "state" / "runner.lock"
        log_dir = self.root / "state" / "logs"

        exit_code, summary, _ = self.invoke_run_loop(
            mod,
            [
                "--repo",
                str(self.repo),
                "--judge",
                "cmd",
                "--judge-cmd",
                str(judge_bin),
                "--max-issues",
                "3",
                "--issue-timeout-minutes",
                "3",
                "--poll-interval-seconds",
                "60",
                "--lock-file",
                str(lock_file),
                "--log-dir",
                str(log_dir),
            ],
            now_fn=now_fn,
            sleep_fn=sleep_fn,
        )

        self.assertEqual(exit_code, 0)
        self.assertFalse(summary["dry_run"])
        self.assertEqual(summary["judge"], "cmd")
        results = {r["issue"]: r for r in summary["repos"][0]["results"]}

        # Outcome checks
        self.assertEqual(results[10]["outcome"], "pr_opened")
        self.assertEqual(results[10]["pr_url"], "https://github.com/org/repo/pull/100")
        self.assertEqual(results[11]["outcome"], "already_running")
        self.assertEqual(results[12]["outcome"], "timeout")

        # Subprocess cwd and command checks
        calls = [
            json.loads(line)
            for line in calls_log.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]
        self.assertTrue(calls, "Expected subprocess calls")
        for call in calls:
            self.assertEqual(
                Path(call["cwd"]).resolve(),
                self.repo.resolve(),
                f"Subprocess {call['bin']} ran with wrong cwd: {call}",
            )

        # Issue #10: claimed (add in-progress, remove ready), spawned with autonomous Draft PR prompt,
        # retried transient gh pr list, swapped to in-review
        gh_edits = [c["argv"] for c in calls if c["bin"] == "gh" and c["argv"][:2] == ["issue", "edit"]]
        edits_10 = [a for a in gh_edits if len(a) > 2 and a[2] == "10"]
        self.assertTrue(
            any("--add-label" in a and "in-progress" in a for a in edits_10),
            f"Issue 10 not claimed with in-progress: {edits_10}",
        )
        self.assertTrue(
            any("--remove-label" in a and "ready" in a for a in edits_10),
            f"Issue 10 should remove ready label when present: {edits_10}",
        )
        self.assertTrue(
            any(
                "--add-label" in a
                and "in-review" in a
                and "--remove-label" in a
                and "in-progress" in a
                for a in edits_10
            ),
            f"Issue 10 not transitioned to in-review: {edits_10}",
        )

        wt_calls = [c["argv"] for c in calls if c["bin"] == "agent-worktree"]
        wt_10 = [a for a in wt_calls if "--issue" in a and a[a.index("--issue") + 1] == "10"]
        self.assertEqual(len(wt_10), 1)
        self.assertEqual(wt_10[0][wt_10[0].index("--branch") + 1], "feat/issue-10")
        self.assertIn("--context", wt_10[0])
        ctx_10 = wt_10[0][wt_10[0].index("--context") + 1].lower()
        self.assertIn("draft", ctx_10)
        self.assertIn("bolt", ctx_10)

        # Issue #10 polled twice (transient failure retried)
        pr_polls = [
            c["argv"]
            for c in calls
            if c["bin"] == "gh" and c["argv"][:2] == ["pr", "list"] and "--head" in c["argv"]
        ]
        polls_10 = [a for a in pr_polls if a[a.index("--head") + 1] == "feat/issue-10"]
        self.assertEqual(len(polls_10), 2)

        # Issue #11: NOT polled, transitioned to needs-human
        polls_11 = [a for a in pr_polls if a[a.index("--head") + 1] == "feat/issue-11"]
        self.assertEqual(polls_11, [], "already_running issue must not be polled")
        edits_11 = [a for a in gh_edits if len(a) > 2 and a[2] == "11"]
        self.assertTrue(
            any("--add-label" in a and "needs-human" in a for a in edits_11),
            f"Issue 11 not transitioned to needs-human: {edits_11}",
        )

        # Issue #12: transitioned to needs-human after timeout
        edits_12 = [a for a in gh_edits if len(a) > 2 and a[2] == "12"]
        self.assertTrue(
            any("--add-label" in a and "needs-human" in a for a in edits_12),
            f"Issue 12 not transitioned to needs-human: {edits_12}",
        )

        # Log file written to --log-dir
        log_files = list(log_dir.glob("*.json"))
        self.assertEqual(len(log_files), 1, f"Expected 1 JSON log file in {log_dir}")
        logged = json.loads(log_files[0].read_text(encoding="utf-8"))
        self.assertEqual(logged, summary)

    def test_ac4_cli_stdout_and_log_file_persistence(self):
        """Verify CLI entrypoint prints JSON summary to stdout and writes log file (0 sleeps)."""
        issues = [{"number": 10, "title": "Quick PR", "body": "", "labels": []}]
        self.write_fake_bin(
            "gh",
            f"""
import json, sys
args = sys.argv[1:]
if args[:2] == ["issue", "list"]:
    print(json.dumps({issues!r}))
elif args[:2] == ["issue", "edit"]:
    sys.exit(0)
elif args[:2] == ["pr", "list"]:
    if "--head" in args:
        print(json.dumps([{{"url": "https://github.com/org/repo/pull/10", "isDraft": True}}]))
    else:
        print("[]")
else:
    sys.exit(1)
""",
        )
        self.write_fake_bin(
            "agent-worktree",
            'import json; print(json.dumps({"status": "launched"}))\n',
        )
        judge_bin = self.write_fake_bin(
            "quick-judge",
            'import json, sys; _ = sys.stdin.read(); print(json.dumps({"selected": [{"issue": 10, "reason": "ok"}], "skipped": []}))\n',
        )
        lock_file = self.root / "cli_state" / "runner.lock"
        log_dir = self.root / "cli_state" / "logs"

        res = self.run_cli(
            [
                "--repo",
                str(self.repo),
                "--judge",
                "cmd",
                "--judge-cmd",
                str(judge_bin),
                "--lock-file",
                str(lock_file),
                "--log-dir",
                str(log_dir),
            ]
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        stdout_summary = json.loads(res.stdout)
        self.assertEqual(stdout_summary["repos"][0]["results"][0]["outcome"], "pr_opened")
        log_files = list(log_dir.glob("*.json"))
        self.assertEqual(len(log_files), 1)
        self.assertEqual(json.loads(log_files[0].read_text(encoding="utf-8")), stdout_summary)


class TestAC5LockAndCutoff(BoltLoopTestCase):
    """AC-5: Real flock concurrency exit 3, midnight wraparound, and mid-run cutoff."""

    def test_ac5_flock_concurrency_exits_3_without_calling_gh_or_judge(self):
        lock_file = self.root / "state" / "runner.lock"
        lock_file.parent.mkdir(parents=True, exist_ok=True)
        lock_fh = lock_file.open("a+", encoding="utf-8")
        self.addCleanup(lock_fh.close)
        fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        self.addCleanup(fcntl.flock, lock_fh.fileno(), fcntl.LOCK_UN)

        gh_marker = self.root / "gh_called"
        judge_marker = self.root / "judge_called"
        self.write_fake_bin(
            "gh",
            f'from pathlib import Path; Path({str(gh_marker)!r}).write_text("1", encoding="utf-8")\n',
        )
        sentinel = self.write_fake_bin(
            "sentinel-judge",
            f'from pathlib import Path; Path({str(judge_marker)!r}).write_text("1", encoding="utf-8")\n',
        )

        res = self.run_cli(
            [
                "--repo",
                str(self.repo),
                "--judge",
                "cmd",
                "--judge-cmd",
                str(sentinel),
                "--lock-file",
                str(lock_file),
                "--log-dir",
                str(self.root / "logs"),
            ]
        )
        self.assertEqual(res.returncode, 3, f"Expected exit 3 when lock held; stderr={res.stderr!r}")
        self.assertFalse(gh_marker.exists(), "gh must not be called when lock is held")
        self.assertFalse(judge_marker.exists(), "judge must not be called when lock is held")

    def test_ac5_resolve_cutoff_midnight_wraparound(self):
        mod = load_bolt_loop_module()
        self.assertEqual(
            mod.resolve_cutoff("06:00", datetime(2027, 1, 1, 23, 30)),
            datetime(2027, 1, 2, 6, 0),
        )
        self.assertEqual(
            mod.resolve_cutoff("06:00", datetime(2027, 1, 1, 6, 0)),
            datetime(2027, 1, 2, 6, 0),
        )
        self.assertEqual(
            mod.resolve_cutoff("06:00", datetime(2027, 1, 1, 1, 0)),
            datetime(2027, 1, 1, 6, 0),
        )

    def test_ac5_mid_run_cutoff_stops_further_issues(self):
        mod = load_bolt_loop_module()
        wt_calls_file = self.root / "wt_calls.jsonl"
        issues = [
            {"number": 20, "title": "First", "body": "", "labels": []},
            {"number": 21, "title": "Second", "body": "", "labels": []},
        ]
        self.write_fake_bin(
            "gh",
            f"""
import json, sys
args = sys.argv[1:]
if args[:2] == ["issue", "list"]:
    print(json.dumps({issues!r}))
elif args[:2] == ["issue", "edit"]:
    sys.exit(0)
elif args[:2] == ["pr", "list"]:
    if "--head" in args:
        print(json.dumps([{{"url": "https://github.com/org/repo/pull/20", "isDraft": True}}]))
    else:
        print("[]")
else:
    sys.exit(1)
""",
        )
        self.write_fake_bin(
            "agent-worktree",
            f"""
import json, sys
with open({str(wt_calls_file)!r}, "a", encoding="utf-8") as fh:
    fh.write(json.dumps(sys.argv[1:]) + "\\n")
print(json.dumps({{"status": "launched"}}))
""",
        )
        judge_bin = self.write_fake_bin(
            "two-judge",
            """
import json, sys
_ = sys.stdin.read()
print(json.dumps({
    "selected": [
        {"issue": 20, "reason": "first"},
        {"issue": 21, "reason": "second"},
    ],
    "skipped": []
}))
""",
        )

        # First call(s) return 05:50 (before 06:00 cutoff). Once issue #20 is launched,
        # now_fn returns 06:05 (past cutoff) so #21 is not started.
        def now_fn() -> datetime:
            if wt_calls_file.exists() and wt_calls_file.read_text(encoding="utf-8").strip():
                return datetime(2027, 1, 1, 6, 5)
            return datetime(2027, 1, 1, 5, 50)

        exit_code, summary, _ = self.invoke_run_loop(
            mod,
            [
                "--repo",
                str(self.repo),
                "--judge",
                "cmd",
                "--judge-cmd",
                str(judge_bin),
                "--cutoff",
                "06:00",
                "--lock-file",
                str(self.root / "state" / "runner.lock"),
                "--log-dir",
                str(self.root / "state" / "logs"),
            ],
            now_fn=now_fn,
            sleep_fn=lambda _s: None,
        )

        self.assertEqual(exit_code, 0)
        results = {r["issue"]: r for r in summary["repos"][0]["results"]}
        self.assertEqual(results[20]["outcome"], "pr_opened")
        self.assertEqual(results[21]["outcome"], "cutoff_reached")

        wt_calls = [
            json.loads(line)
            for line in wt_calls_file.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]
        self.assertEqual(len(wt_calls), 1, f"Expected only issue #20 to be launched: {wt_calls}")


class TestAC6NixModuleEvaluation(unittest.TestCase):
    """AC-6: Offline Home Manager Nix evaluation for modules/common/bolt-loop.nix."""

    def _nix_eval(self, args: list[str]) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["nix", "eval", "--offline", *args],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )

    def test_ac6_profiles_and_defaults_evaluate_offline(self):
        self.assertTrue(NIX_MODULE.is_file(), f"Missing Nix module: {NIX_MODULE}")
        for profile in ("khemi", "khemi-wsl"):
            with self.subTest(profile=profile):
                res = self._nix_eval(
                    ["--raw", f"path:.#homeConfigurations.{profile}.activationPackage.drvPath"]
                )
                self.assertEqual(res.returncode, 0, res.stderr)
                self.assertTrue(res.stdout.strip().startswith("/nix/store/"), res.stdout)

        expr = """
        let f = builtins.getFlake ("path:" + toString ./.);
            cfg = f.homeConfigurations.khemi.config;
        in {
          enable = cfg.agents.boltLoop.enable;
          hasTimer = cfg.systemd.user.timers ? "bolt-loop";
          hasPackage = builtins.any (p: (p.name or "") == "bolt-loop") cfg.home.packages;
        }
        """
        res = self._nix_eval(["--impure", "--json", "--expr", expr])
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertFalse(data["enable"], "agents.boltLoop.enable must default to false")
        self.assertFalse(data["hasTimer"], "bolt-loop timer must not be enabled by default")
        self.assertTrue(data["hasPackage"], "bolt-loop binary must be in home.packages")

    def test_ac6_enabled_timer_and_service_config(self):
        self.assertTrue(NIX_MODULE.is_file(), f"Missing Nix module: {NIX_MODULE}")
        expr = """
        let f = builtins.getFlake ("path:" + toString ./.);
            cfg = (f.homeConfigurations.khemi.extendModules {
              modules = [{
                agents.boltLoop = {
                  enable = true;
                  repos = [ "/tmp/repo with space" ];
                };
              }];
            }).config;
            svc = cfg.systemd.user.services."bolt-loop".Service;
            tmr = cfg.systemd.user.timers."bolt-loop";
        in {
          persistent = tmr.Timer.Persistent;
          onCalendar = tmr.Timer.OnCalendar;
          wantedBy = tmr.Install.WantedBy;
          svcType = svc.Type;
          svcEnv = svc.Environment;
          execStart = toString svc.ExecStart;
          failedAssertions = builtins.filter (a: !a.assertion) cfg.assertions;
        }
        """
        res = self._nix_eval(["--impure", "--json", "--expr", expr])
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertEqual(data["failedAssertions"], [])
        self.assertIs(data["persistent"], False)
        self.assertEqual(data["onCalendar"], "01:00")
        self.assertIn("timers.target", data["wantedBy"])
        self.assertEqual(data["svcType"], "oneshot")

        env_val = data["svcEnv"]
        env_joined = " ".join(env_val) if isinstance(env_val, list) else str(env_val)
        self.assertIn(".local/bin", env_joined)
        self.assertIn(".nix-profile/bin", env_joined)

        self.assertTrue(
            data["execStart"].startswith("/nix/store/"),
            f"Service.ExecStart should point to a wrapped Nix store script: {data['execStart']!r}",
        )
        self.assertNotIn(
            " ",
            data["execStart"],
            f"Service.ExecStart should be a single wrapped script path: {data['execStart']!r}",
        )

    def test_ac6_invalid_assertions_fail_nix_eval(self):
        self.assertTrue(NIX_MODULE.is_file(), f"Missing Nix module: {NIX_MODULE}")
        invalid_cases = [
            (
                "enable_with_empty_repos",
                "{ agents.boltLoop = { enable = true; repos = []; }; }",
            ),
            (
                "cmd_without_judgeCmd",
                '{ agents.boltLoop = { enable = true; repos = [ "/tmp/r" ]; judge = "cmd"; judgeCmd = null; }; }',
            ),
        ]
        for label, module_expr in invalid_cases:
            with self.subTest(case=label):
                assertions_expr = f"""
                let f = builtins.getFlake ("path:" + toString ./.);
                    cfg = (f.homeConfigurations.khemi.extendModules {{
                      modules = [ {module_expr} ];
                    }}).config;
                in builtins.filter (a: !a.assertion) cfg.assertions
                """
                res_assert = self._nix_eval(["--impure", "--json", "--expr", assertions_expr])
                self.assertEqual(res_assert.returncode, 0, res_assert.stderr)
                failed = json.loads(res_assert.stdout)
                self.assertTrue(len(failed) >= 1, f"Expected failed assertion for {label}")

                drv_expr = f"""
                let f = builtins.getFlake ("path:" + toString ./.);
                in (f.homeConfigurations.khemi.extendModules {{
                  modules = [ {module_expr} ];
                }}).activationPackage.drvPath
                """
                res_drv = self._nix_eval(["--impure", "--expr", drv_expr])
                self.assertNotEqual(
                    res_drv.returncode,
                    0,
                    f"Expected Nix evaluation failure for invalid config {label}",
                )


if __name__ == "__main__":
    unittest.main()
