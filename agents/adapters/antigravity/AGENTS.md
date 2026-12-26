## Antigravity workflow
- **AI-DLC workflow (`aidlc` plugin):** For non-trivial engineering work, use the global `aidlc` plugin skills—`/analyze-gap`, `/design-spec`, `/audit-spec`, `/audit-tests`, and `/verify` as standalone steps, or `/bolt` when running a full gated unit lifecycle.
- Use `ask_question` for AI-DLC approvals. Offer approval, revision, details and pause. If unavailable, ask in chat and wait. Always run the CLI integrity checks.
