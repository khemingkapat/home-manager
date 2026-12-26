"""Run with the built nvim-reviewer executable as the only argument."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib

launcher = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as tmp:
    def run(*args, default=None, status=0):
        env = {"PATH": tmp}
        if default is not None:
            env["NVIM_REVIEWER"] = default
        result = subprocess.run([launcher, *args], env=env, capture_output=True, text=True)
        assert result.returncode == status, result
        return result.stdout.splitlines()

    run("codex", status=127)
    for name in ("agy", "codex"):
        stub = Path(tmp, name)
        stub.write_text(f'#!{sys.executable}\nimport sys\nprint(*sys.argv[1:], sep="\\n")\n')
        stub.chmod(0o700)
    agy = run()
    assert agy[:-1] == ["--agent", "nvim-reviewer", "--model", "gemini-4-neon-high", "--settings"]
    assert Path(agy[-1]).read_bytes() == Path("agents/adapters/antigravity/nvim-reviewer-settings.json").read_bytes()
    assert run("agy", default="codex") == agy
    codex = run(default="codex")
    assert codex[:-1] == ["--sandbox", "read-only", "--ask-for-approval", "on-request", "-c"]
    assert tomllib.loads(codex[-1])["developer_instructions"] == Path("agents/roles/nvim-reviewer/ROLE.md").read_text()
    run(default="unknown", status=2)
    run("agy", "codex", status=2)
