# Shared agent environment

Home Manager distributes one set of working agreements, skills and tools to Antigravity and Codex. Either harness can resume a unit in the same Git worktree. The current Antigravity plugin defines expected behavior. The Pi extension is historical context.

## What lives where

- `agents/AGENTS.md` starts from `antigravity/AGENTS.md`. Preserve its communication style, approval cadence, pilot before batch, narrow scope, unsigned atomic commits, human control of remote actions, managed worktrees and waiting discipline. Compose it with one fragment from `agents/adapters/<harness>/` for each global instruction file. Keep repository instructions effective.
- `modules/common/agents.nix` owns shared packages and skill inventory. The Antigravity and Codex modules register them at harness discovery paths. Keep unrelated user entries, built-ins, credentials and marketplace state intact. Refuse ambiguous names before activation.
- Keep authored skills in `agents/skills/`. Pin permanent third-party sources with versions and hashes after checking provenance. Preserve whole directories including references and scripts. Review hardcoded paths and tool names before exposing a skill.
- Ignore `agents/experimental/` once. Discover local children at runtime, with no per-skill declaration, Git tracking or rebuild. A fresh checkout works with no experiments. Preserve trial selection in `try-skill`. Inventory local-only content before migration and retain originals until verified.
- Package executables from `agents/tools/` on PATH. Keep Git, Rex, flakes and direnv. One worktree gets one Rex session. Resolve explicit harness before the global default of `agy`, regardless of coordinator. Validate before creating anything. Keep model, permission and resume options specific to each harness. Preserve same-session limits on mux-handoff.
- Keep the existing Antigravity installation operational until acceptance. Marketplace integrations, alternative multiplexers, automatic model routing and changes to unrelated desktop settings are outside this migration.

## AI-DLC

Human decisions and worker evidence → shared CLI → worktree-local state → harness hooks and the next permitted action.

The CLI in `agents/plugins/aidlc/` owns transitions, validation, locks and recovery. Markdown describes reasoning and role boundaries. Only a full Bolt advances gates. The five individual skills remain independently usable. Each adapter translates tool events, delegates work, presents evidence and obtains human decisions.

| Sequence | Who works and what passes forward |
| --- | --- |
| Analyze gap → design spec | Coordinator retains prior discussion or a deliberate planning handoff. Resolve missing decisions and record scope, acceptance criteria and public interfaces. |
| Audit spec → A+B | Fresh auditor sees the draft and project constraints, independent of planning chat. Resolve findings before the human approves the exact revision. |
| Write tests → audit tests → C | Fresh engineer derives tests from approved requirements. Record failure for the intended reason. Separate auditor checks coverage and negative proof. Lock the reviewed bytes and obtain human confirmation before construction. |
| Implement → rerun locked tests | Fresh implementer receives approved scope, contracts and tests. Fix production code. Escalate changes to locked tests or three repeated failures. |
| Verify → D → close | Fresh verifier checks requirements, independent evidence, integrity and scope. Present receipts to the human. On acceptance record closure and release locks. Push, PR and merge require separate confirmation. |

Execute each row and its steps in order. Return findings to the original author, then repeat independent review. Keep the coordinator's history focused on decisions and outcomes. Missing independent delegation stops a full Bolt. Separate work packages may run concurrently with disjoint ownership.

## Required invariants

1. Resolve the Git worktree root from subdirectories. Bind evidence to unit, worktree, approved revision and baseline commit. Keep specifications and Bolt Logs in the project's existing conventions. Keep transient state under `.aidlc/`. A harness switch must recover the same next action.
2. Reject skipped gates, stale approvals, missing evidence and conflicting writers. Use atomic updates and recover safely after interruption. Before coding approval support, specify how a human decision is distinguished from an agent running a command. A CLI flag alone cannot prove consent.
3. Block covered edits to locked tests, including multi-file patches. Document uncovered write paths. Independently verify the approved file list and hashes at Gate D. Missing, empty, malformed or changed manifests fail closed. Check committed changes since baseline plus staged, unstaged and untracked paths, including deletions and renames.
4. Preserve the four review milestones where applicable — approved spec, locked tests, implementation, closure. A clean working tree alone cannot establish scope. Reopening tests invalidates downstream evidence and requires renewed review and approval.

## Integration decisions after independent review

- Use Codex's user discovery path `~/.agents/skills/`. Leave `~/.codex/skills/.system/` alone. Pilot a shared directory of validated links refreshed at session startup from permanent and experimental inventories. Check both directory names and declared skill names on every refresh. Reject conflicts and keep the last valid view. Test additions and removals in a new session without a rebuild. Compose the AGY reviewer from its adapter metadata and the shared role. Keep its settings and default model unchanged.
- Every Bolt must save the approved spec, gate evidence and decisions in the worktree before advancing. Where tracked unit docs are absent, use `.aidlc/units/<unit>/` for local records. Private UI artifacts may mirror them. Test both layouts. Legacy runs without portable evidence must stop for explicit import and review.
- Require a separate worker with an explicit task packet and no inherited conversation for independent roles. Pilot Codex delegation with history inheritance disabled. Verify isolation with a harmless planning-only marker and inspect the supplied packet. Feature flags alone do not prove isolation.
- Before WP06 implementation, agree on an approval channel outside the worker's control and demonstrate it with a fixture. Unrestricted agents sharing a Unix account can write local receipts. Treat those as workflow records only. If no trusted approval channel is available, pause the transition and report the limitation.
- Antigravity hooks can allow calls on timeout or invalid output. Return a valid denial on handled errors. Test shell writes, hook outages and patch operations independently. Report which writes can proceed. Gate D must reject invalid evidence even when prevention fails. A local manifest cannot protect against an unrestricted writer replacing both tests and evidence.

## Neovim reviewer

`<Space>ac` ──▶ existing terminal or `nvim-reviewer` ──▶ AGY or Codex with `agents/roles/nvim-reviewer/ROLE.md`.

- Set the permanent default in `modules/common/agent-tools.nix` with `home.sessionVariables.NVIM_REVIEWER`. Rebuild Home Manager after changing the default, role or adapters. Start a new login session to refresh inherited variables.
- Run `NVIM_REVIEWER=codex nvim` for one editor instance. The fallback is `agy`. An existing `vim.g.agent_repl_cmd` bypasses managed launch settings until you pick a harness.
- Use `<Space>aC` to select a reviewer for this instance. Switching ends the old conversation after confirmation. Queued comments remain in Neovim. Missing commands produce an error without switching.
- Use `<Space>as` for a line or selection and `<Space>aS` for queued comments. Check the input before submitting. A successful terminal write clears submitted comments even if the CLI is still starting.
- Codex starts with a read-only sandbox and on-request approvals. Review any escalation separately. Both reviewers must wait for confirmation before sending a handoff.

Run `nvim --clean --headless -l tests/nvim/reviewer.lua` and `python3 tests/nvim/launcher.py "$(command -v nvim-reviewer)"` from the repository root after activation.
