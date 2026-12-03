---
name: maintain-agent-memory
description: Update durable repository guidance after a verified lesson with opening and closing evidence. Use automatically once, after Gate 2, from complete-task (the single writer) when a closed subagent cycle (implementor, tester, security analyst, functional analyst, UX designer, or developer) has proof; and when a coding agent needs to keep docs/ai accurate without changing production code.
---

## Engineering Flow execution gate

Follow docs/engineering-flow/workflow.md in the target repository. Understand demand, present a technical plan, receive human approval, implement, execute only approved tests, gather criterion-linked evidence, deliver. Existing explicit authorization persists. Investigation/plan do not authorize implementation. Absence of a test request does not automatically authorize tests: highlight missing validation and ask whether to include it. If only implementation is approved, deliver it as unvalidated with pending checks. Material changes in scope, behavior, architecture/contracts, dependencies, security/data or validation return to the human. This gate governs execution steps below; no automatic delegation or second provider is required.

# Maintain repository memory

## Automatic end-of-cycle trigger (evidence filter)

**Single writer, after Gate 2.** The only writer is `complete-task` (run by the Tech Lead), **after Gate 2 and before `session-state close`** (and before `compile-skills` when that step applies). There is no second write when `harness-cycle` finishes `PASSED`.

On `PASSED` (pre-Gate 2): the subagent only proposes a candidate in the "Lições e regras" section of `EVIDENCIA.md`. Nothing is written to `docs/ai/`, `ai-memory` or `AGENTS.md` at that moment. Writing `AGENTS.md` before Gate 2 risks `verify-envelope` exit 11.

A lesson is written to repository memory (`docs/ai/recurring-bugs.md`, `docs/ai/decisions-and-pendencies.md` and the other `docs/ai/` files, plus `ai-memory`) **only when the cycle closed with proof**, and only by this single writer.

Minimum waste filter:

1. Require **abertura** — the problem or finding, with evidence (path or link).
2. Require **prova de fechamento** — the correction plus independent revalidation (definition below), with evidence.
3. If either is missing, write nothing to `docs/ai/` or `ai-memory`. Open attempts, failures without a validated fix, guesses and temporary observations stay out. They may remain only in transient, gitignored artifacts such as `deadEnds` in `session-state`.
4. If both exist, run **`ef_scan`** (from `.agents/skills/harness-cycle/scripts/ef-secrets.{sh,ps1}`) on the lesson text and on the destination file. If the scan is dirty, refuse the write — nothing is stored. If clean, write **one** lesson in the destination below, in the minimum format, after deduplication by the idempotency key.
5. Do not write to `AGENTS.md` in this automatic hook. Durable lessons go to `docs/ai/` and `ai-memory`. A short convention that belongs in `AGENTS.md` requires an explicit memory card or an `ef:paths` expansion with human approval — never this hook, and never on `PASSED`.

This rule applies to **all** subagent types: Implementor, Tester, and the specialized on-demand roles (security analyst, functional analyst, UX designer, developer). It does not replace Gate 1 or Gate 2, and it does not replace `compile-skills` (that skill still runs only after Gate 2, and only for eligible passed cycles).

### Independent revalidation

**Revalidação independente** means both of the following, or the lesson is not closed:

- **Who validates:** a role different from the author of the correction. The Implementor (or Developer) **cannot** close a lesson using a suite they themselves ran, when the cycle has a Tester. If the cycle has no Tester, the validator must still be a different role (Tech Lead review or a Gate 2 record) — never the author of the fix. The Tester never writes the lesson and never closes it alone.
- **What artifact proves it:** a path recorded in `EVIDENCIA.md` and referenced from `session-state` — for example `.agent-pack/.runtime/test-status.json` with `passed=true` plus the masked test log; a clean re-scan report; or a Gate 1/Gate 2 acceptance record. Inspection without an artifact does not count.

### Table by subagent type

| Tipo de subagente | Abertura (o que conta) | Prova de fechamento | Onde gravar |
|---|---|---|---|
| Implementor | Falha ou defeito apontado com evidência (teste vermelho, log, critério `falhou` em `EVIDENCIA.md`) | Correção no envelope (diff ou commit no `ef:paths`) **e** revalidação independente pelo **Tester** (papel diferente do autor da correção). Artefato: `test-status.json` com `passed=true` e caminho do log mascarado em `EVIDENCIA.md` / `session-state`. O Implementor **não** fecha a lição com a suíte que ele mesmo rodou. Sem Tester no ciclo, o validador é o Tech Lead (revisão ou registro de Gate 2), nunca o autor da correção. | Defeito: `docs/ai/recurring-bugs.md`. Decisão/contrato: `docs/ai/decisions-and-pendencies.md`. Também `ai-memory` (mesmo fato, uma vez). **Não** gravar em `AGENTS.md` neste hook. |
| Tester | Achado de QA com evidência (teste vermelho, log mascarado, critério `falhou`) | O Implementor corrigiu **e** o Tester revalidou (papel diferente do autor da correção). Artefato: `test-status.json` com `passed=true` e log mascarado em `EVIDENCIA.md` / `session-state`. O Tester sozinho não fecha a lição e **nunca é escritor**. | `docs/ai/recurring-bugs.md` (regressão validada); armadilha de suíte/comando: `docs/ai/runbook.md` ou `docs/ai/project-map.md`. Também `ai-memory`. |
| Analista de segurança | Achado de segurança com evidência (varredura, relatório, teste de segurança falho, revisão registrada) | Correção aplicada **e** reverificação por papel diferente do autor da correção (Tester, Tech Lead ou outro analista). Artefato: relatório de re-scan limpo (caminho em `EVIDENCIA.md` / `session-state`). | `docs/ai/recurring-bugs.md` (classe de falha); política/`Dxx`: `docs/ai/decisions-and-pendencies.md`; saída externa: `docs/ai/external-boundaries.md`. Também `ai-memory`. |
| Analista funcional | Critério ambíguo, incompleto ou conflitante, registrado com referência ao card/spec | Esclarecimento documentado **e** critério aceito no Gate 1/Gate 2 ou validado em teste pelo Tester (papel diferente do autor do esclarecimento). Artefato: registro de Gate ou evidência de teste referenciada no `session-state`. | `docs/ai/decisions-and-pendencies.md` (`Dxx`/`Pxx`); termo de domínio: `docs/ai/domain-glossary.md`. Também `ai-memory`. |
| Designer UX | Problema de usabilidade, acessibilidade ou consistência visual com evidência (reprodução, critério, captura redigida) | Ajuste aplicado **e** validação por papel diferente do autor do ajuste (Tester, revisão de UX ou aceite no Gate). Artefato: revisão, teste ou registro de Gate em `EVIDENCIA.md` / `session-state`. | Convenção visual: `docs/ai/architecture.md`; recorrência: `docs/ai/recurring-bugs.md`. Também `ai-memory`. **Não** gravar em `AGENTS.md` neste hook. |
| Desenvolvedor | Segue a linha do Implementor (mesmos critérios de abertura: falha ou defeito com evidência). | Segue a linha do Implementor: mesmo validador (Tester / papel diferente do autor), mesmo artefato, mesma proibição de fechar com a própria suíte. | Os mesmos destinos do Implementor (`docs/ai/` + `ai-memory`). |

### Minimum lesson format

Every durable lesson includes, at least:

- **Contexto** — card, area or flow, without customer data.
- **Sintoma** — what was observed.
- **Causa** — root cause, when known; otherwise mark as unverified and do not invent one.
- **Correção** — what closed the cycle.
- **Evidência** — path or link to the opening and closing proof (test log, diff, scan, Gate record). Never paste secrets or raw PII.
- **Data** — date of the close (`YYYY-MM-DD`, America/Sao_Paulo when local).
- **Subagente** — type (`implementor`, `tester`, `security-analyst`, `functional-analyst`, `ux-designer`, `developer`) and `delegationId` when present.
- **Dedupe-Key** — SHA-256 hex of the normalized tuple `tipo + escopo + causa` (see Deduplication).

When the destination already has a table (for example `Dxx` in `decisions-and-pendencies.md`), keep that table and fill the minimum fields in the existing columns (source, date, decision text). Do not invent a second format in the same file.

### Deduplication (idempotency key)

Before writing, compute a stable **idempotency / dedupe key**: the SHA-256 hex digest of the normalized tuple `tipo + escopo + causa` (subagent type + scope/context + cause, trimmed and case-folded, joined with `\n`). Search `docs/ai/` (especially `recurring-bugs.md` and `decisions-and-pendencies.md`) and `ai-memory` for an existing lesson with the same key (or, until keys are backfilled, the same symptom, cause or area). If one exists, **update** that entry (last verified, evidence, date, subagent, key) instead of creating a duplicate. Re-running the writer with the same key updates, never duplicates. Store the key in the lesson as `Dedupe-Key:`.

The same fact is not repeated in two places: either the document carries a pointer in `ai-memory`, or there is a single note that cites the document.

### PII and secrets

Never store CPF, CNPJ, bank details, personal e-mails, phone numbers, credentials, tokens, connection strings, customer payloads or other LGPD-sensitive data in `ai-memory` or `docs/ai/`. Customer data, when strictly useful for testing, is restricted to a test username. Evidence points to a redacted path or link; it does not quote secret values. Hook the scan to **`ef_scan`** as required in the filter above; a dirty scan blocks the write.

## Classify and store

1. Classify the information as a persistent rule, project fact, recurring defect, architecture decision, data rule or temporary observation. Temporary observations never enter durable memory.
2. Apply the evidence filter above. Mark uncertain information as such instead of promoting it to a rule. The *entry* itself is only written when closing proof exists; do not record a lesson as "suspected".
3. Store each fact once, via the single writer after Gate 2:
   - `docs/ai/project-map.md` for confirmed navigation and commands.
   - `architecture.md`, `database.md`, `domain-glossary.md`, `decisions-and-pendencies.md`, `external-boundaries.md`, `runbook.md` or `recurring-bugs.md` for their respective durable details, following the table by subagent type.
   - **`ai-memory` (`akitaonrails/ai-memory`)** via MCP (`ai-memory mcp-bridge`) and `.ai-memory.toml` (`workspace` + `project`) for cross-session project memory, workstreams (`AB-<ID>`) and agent handoffs. Write the same fact only once (doc + `ai-memory` pointer, or a single `ai-memory` note that cites the doc).
   - Do **not** write `AGENTS.md` in this automatic hook (see filter step 5). Short always-relevant operating rules stay in `AGENTS.md` only with an explicit memory card or `ef:paths` expansion and human approval.
4. Do not change production code or duplicate existing guidance.

End with the file or `ai-memory` note changed (or an explicit "nothing written: missing closing evidence" / "nothing written: ef_scan dirty"), the evidence, the dedupe key and the reason for placement.
