## Codex workflow
- For non-trivial engineering work, use the AI-DLC skills `$analyze-gap`, `$design-spec`, `$audit-spec`, `$audit-tests`, and `$verify` as standalone steps, or `$bolt` for a full gated unit lifecycle.
- Until the Codex AI-DLC adapter is installed, use the existing plugin in the original harness for full gated runs. If a skill is unavailable, report that limitation and never claim its gates were enforced.
