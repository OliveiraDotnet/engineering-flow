---
name: update-agent-pack
description: Inspect and safely reconcile an existing repository installation with a newer Agent Pack, including added, changed, renamed, or retired skills, agents, prompts, and rules. Use when the user asks the active harness to check, update, migrate, synchronize, or repair an installed Agent Pack without losing repository-specific guidance or local customizations.
---

## Engineering Flow execution gate

Follow docs/engineering-flow/workflow.md in the target repository. Understand demand, present a technical plan, receive human approval, implement, execute only approved tests, gather criterion-linked evidence, deliver. Existing explicit authorization persists. Investigation/plan do not authorize implementation. Absence of a test request does not automatically authorize tests: highlight missing validation and ask whether to include it. If only implementation is approved, deliver it as unvalidated with pending checks. Material changes in scope, behavior, architecture/contracts, dependencies, security/data or validation return to the human. This gate governs execution steps below; no automatic delegation or second provider is required.

# Update Agent Pack

1. Confirm the repository root, read its applicable `AGENTS.md` and `.agent-pack/state.txt` when present, then inspect `git status`. Do not modify production code.
2. Locate the latest trusted SpecGuard checkout from the user-provided path or `AGENT_PACK_HOME`. Do not download or guess a source.
3. Before installing or updating, ask the user whether to track the pack in Git (`versioned`) or keep only the `AGENTS.md` reference in Git (`local`) unless the user already chose. Wait for the answer and pass `-PackMode` or `--pack-mode` explicitly, even when the agent runs without a terminal. Never untrack files automatically. Without `.agent-pack/state.txt`, reinstall without `--force` and consolidate `AGENTS.md` via `ef:managed` blocks. With state, inspect the plan first:
   - Windows: `pwsh -File "$env:AGENT_PACK_HOME\scripts\update-agent-pack.ps1" -RepoPath . -Check -PackMode <mode>`
   - Linux/macOS: `bash "$AGENT_PACK_HOME/scripts/update-agent-pack.sh" . --check --pack-mode <mode>`
   - SpecGuard 6 keeps `.agents/skills/` as canonical source; if the active harness reads skills from another native directory for autocomplete/IntelliSense (e.g., `.claude/skills`, `.cursor/skills`, `.github/skills`, `.dsh/skills`, or any custom path), pass `-Harness <claude|cursor|copilot|dsh>` / `--harness ...` or `-SkillsDir <relative-dir>` / `--skills-dir ...` to the installer so it mirrors the profile's skills there and automatically adds that directory to `.gitignore`.
4. Review every planned action and its evidence. The deterministic updater owns file selection; do not invent extra files or profiles.
5. Resolve conflicts by artifact:
   - Preserve confirmed project facts, commands and rules.
   - For `merge` guidance, compare the installed baseline, the current repository file and the new pack source. Merge only the pack-owned change.
   - For a customized managed artifact, prefer an evidence-backed merge or detach it with `keep-local`. Use `accept-pack` only when replacing that specific artifact is intended.
   - Never delete a modified retired artifact until its useful local content has been migrated or explicitly discarded.
6. Rerun check mode with the explicit artifact resolutions. Apply only when the plan has no unresolved conflicts:
   - PowerShell: replace `-Check` with `-Apply`; pass `-AcceptMerge`, `-AcceptPack`, or `-KeepLocal` artifact IDs as needed. In a non-interactive agent shell, add `-Confirm:$false` only after the reviewed plan is conflict-free.
   - Shell: replace `--check` with `--apply`; repeat `--accept-merge`, `--accept-pack`, or `--keep-local` for the required IDs.
7. Inspect the diff and check `git ls-files` and `git check-ignore --no-index` on the active branch. Keep runtime data, logs, evidence, harness mirrors and `.ai-memory.toml` ignored. In `versioned`, preserve project rules for `.agents/`, `docs/engineering-flow/`, `docs/ai/`, `prompts/` and `.agent-pack/state.txt`. In `local`, keep those paths ignored. Preserve `AGENTS.md` in both modes. For pack maintenance use `chore/specguard-vX.Y.Z` from the primary branch and request human Gate 2 approval before committing or pushing.
8. Run the pack validation requested by the plan and the installed `check-text-encoding` skill. Start a new harness session after persistent instructions change.

Never use the installer's broad force option as an update strategy. If the updater cannot prove ownership from state or a trusted compatibility catalog, preserve the file and report the required decision.
