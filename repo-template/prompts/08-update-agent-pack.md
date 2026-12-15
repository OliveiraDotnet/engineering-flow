# Update the Agent Pack in this repository

Use the native `update-agent-pack` skill in the active harness.

## Trusted source

- Path to the updated Agent Pack or `AGENT_PACK_HOME`:
- Desired integrations if they must change:
- Pack mode (`versioned` or `local`). If unspecified, ask whether to track the pack or keep only the `AGENTS.md` reference in Git before applying changes.

## Goal

1. Generate and explain the plan before writing.
2. Preserve this repository's rules, facts, commands, and customizations.
3. Add, update, rename, or retire only artifacts whose ownership is proven by state or the compatibility catalog.
4. Resolve conflicts per artifact; do not force a global replace.
5. Validate the diff and check UTF-8/mojibake before finishing.
6. Persist the integration selection in state so a removed provider does not return on the next update.

Do not change production code during this update.
