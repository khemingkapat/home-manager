# Migration work packages

[Architecture and lifecycle](ARCHITECTURE.md) · Planning only. No gate has been passed by writing this plan.

Before each unit, record its baseline, exact file allowlist, commands, expected failures and rollback in its spec. Use the existing Antigravity workflow until WP09 passes. Keep changes independently revertible. Pilot one item before batch migration.

| Unit | Requires | Ownership and proof of completion | Reversal |
| --- | --- | --- | --- |
| [WP01](WP01.md) Shared instructions | — | Shared AGENTS.md, adapter fragments, global file declarations and repo inheritance reference. Compare both rendered files against every existing rule. Start fresh sessions and check repo-specific overrides and absence of foreign tool instructions. | Restore old links and any prior Codex file. |
| WP02 Distribution | WP01 | Common agents module and both harness registration paths. Discover and invoke one skill with a relative resource in both harnesses. Reject collisions without overwriting user files. Build both profiles. | Remove pilot registration and restore existing skill link. |
| WP03 Collections | WP02 | Skills, source pins, trial discovery and ignore rule. Reconcile all 47 observed entries against a fresh inventory. Verify clean checkout and add/remove an ignored trial without rebuilding. No trial enters Git. | Restore original paths from inventory and local backup. |
| WP04 Tools | WP02 | Shared tool packages and extraction of mux-handoff from the Antigravity module. From a fixture project check command resolution and execution, missing Rex context and dry-run behavior. | Restore original package definitions. |
| WP05 Workers | WP03, WP04 | Worktree launcher, skill and Rex tests. Exercise both parent harnesses with default agy and explicit Codex. Reject unknown harness before side effects. Verify resume, same-session delivery, self and cross-session rejection in disposable sessions. | Restore launcher and end only fixture sessions. |
| WP06 CLI | WP02 | AI-DLC core and fixture tests. Exercise every transition, approval provenance, interrupted writes, concurrent writers, stale evidence, manifest failures and committed scope violations. Preserve legacy manifests or stop with recovery instructions. | Revert CLI package and restore fixture snapshot. |
| WP07 Roles | WP03, WP06 | Six shared workflow skills. Trace one sequential Bolt including a returned finding. Check context boundaries and refusal without an independent auditor. Invoke each standalone skill and confirm gate state is unchanged. | Restore prior plugin skills. |
| WP08 Hooks | WP04, WP06, WP07 | Adapter hooks and registrations. Replay real event formats and attempt allowed and locked edits in both harnesses. Show that a missed change fails final verification. Recover from a nested directory. | Restore previous hook registrations and verify startup. |
| WP09 Acceptance | WP05, WP08 | Integration fixtures and receipts. Complete one disposable Bolt per harness and resume across harnesses after Gate C. Check rollback, both profiles, original agy workflow and Manoonchai before cutover. | Reactivate recorded Home Manager generation and restore local files. |

## Execution rules

- WP03, WP04 and WP06 can start together after WP02. Serialize edits to shared modules through one integration owner. WP05 and WP07 can overlap when prerequisites pass. Use managed Rex worktrees and local commits only.
- Capture the current Home Manager generation, link targets and local-only files before activation. A generation rollback cannot restore edited out-of-store sources. Keep a separate local backup and use the baseline Git revision for tracked content.
- For each Nix change build both activation packages from a snapshot that includes the intended tracked files. Run from the repository root.

```sh
nix build --no-link '.#homeConfigurations.khemi.activationPackage'
nix build --no-link '.#homeConfigurations.khemi-wsl.activationPackage'
```

Record command, revision, exit status, expected failure and observed outcome. Test live links against the intended checkout. Builds alone cannot verify out-of-store targets. Keep one owner for live activation. Stop on any unexpected replacement or regression.

## Review checkpoints

The independent Antigravity review identified three prerequisites. WP02 must prove runtime collision handling. WP06 must demonstrate the approval boundary before implementing transitions and preserve portable evidence in projects without tracked unit docs. WP07 and WP08 must demonstrate isolated delegation and actual hook failure behavior before WP09. See the [integration decisions](ARCHITECTURE.md).

WP01 preserves the existing Neovim reviewer files and registration. WP09 checks them after activation. Porting that agent is outside the first migration.

## Supervision for this migration

The user authorized milestone supervision. Workers may review intermediate evidence and proceed within approved scope. Record delegated checks as automated or agent decisions. Never manufacture human approval records. Independent reviews and sequential stages remain required. Pause on material scope changes, risks to existing data, unresolved findings or three unsuccessful attempts. Remote actions remain separately authorized.

| Human checkpoint | Units | Acceptance demonstration |
| --- | --- | --- |
| M1 Shared environment | WP01–04 | Compare working rules, skill discovery and executable tools in both harnesses. |
| M2 Orchestration | WP05 | Demonstrate default and overridden workers and a verified Rex handoff. |
| M3 AI-DLC | WP06–09 | Complete representative Bolts and resume one across harnesses. |

For the migration, defer WP06 execution until M2 acceptance even though its technical dependencies allow earlier work.

## Supervision modes in the future CLI

WP06 owns the mode and transition policy. WP07 describes role behavior. WP08 maps authorized decisions to harness events. WP09 tests the same unit under all three modes. Keep strict as the default. Record the chosen mode, scope, evidence and actual decision maker at each transition. Reject silent changes of mode on resume.

- **Strict** requires human approval at A+B, C and D.
- **Milestone** delegates intermediate checks within a human-approved package group and waits at its acceptance boundary.
- **Autonomous** delegates routine checks within explicit scope, escalates exceptions and waits for final human acceptance.

No mode grants additional tool permissions, relaxes test integrity, substitutes self-review for independent review or authorizes a push, PR or merge.
