# Update technical memory

Use `$maintain-agent-memory` for the lesson below. This prompt is invoked by the single writer (`complete-task` / Tech Lead) **after Gate 2**, never on `PASSED` and never by the Tester.

Apply the evidence filter in that skill: write to `docs/ai/` or `ai-memory` only when the cycle closed with proof (abertura + prova de fechamento, with independent revalidation by a role other than the author of the fix, and an artifact such as `test-status.json` with `passed=true`). If closing evidence is missing, do not write. Do not write to `AGENTS.md` in this automatic hook. Deduplicate by the idempotency key (SHA-256 of normalized tipo+escopo+causa): update an existing equivalent lesson instead of creating a duplicate. Run `ef_scan` on the lesson text and the destination before writing; a dirty scan refuses the write. Never store PII or secrets. Minimum fields: contexto, sintoma, causa, correção, evidência (path or link), data, subagente, Dedupe-Key.


## Lesson

[durable rule, recurring bug, convention, or trap]

## Expected output

- File or `ai-memory` entry updated, evidence, dedupe key, and why it belongs there — or an explicit "nothing written" reason.
- Persistent memory uses **`ai-memory` (`akitaonrails/ai-memory`)** configured via `.ai-memory.toml` (`workspace` shared across project repos + repo `project`) and MCP/workstreams, alongside versioned architecture docs in `docs/ai/`. Never store valid CPF, CNPJ, bank details, personal e-mails, phone numbers, credentials, tokens, connection strings, or sensitive customer data (at most a test username when strictly needed for testing).
