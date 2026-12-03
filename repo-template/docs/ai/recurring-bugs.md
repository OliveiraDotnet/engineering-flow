# Recurring bugs

Registre apenas recorrências confirmadas por evidência, e somente quando o ciclo do subagente **fechou com prova** (abertura + correção com revalidação independente). Sem prova de fechamento, não grave. Não registre entrada "suspected": a lição só entra com prova de fechamento. Mantenha cada entrada curta; se a lição já existir (mesma Dedupe-Key), atualize-a em vez de duplicar. Proibido gravar PII, credenciais ou segredos; o texto e o destino passam por `ef_scan` antes da gravação. Formato mínimo e destinos por tipo de subagente: skill `maintain-agent-memory`.

```md
## [Title]

Last verified: [commit, issue or test]
Subagent: [implementor | tester | security-analyst | functional-analyst | ux-designer | developer]
Date: [YYYY-MM-DD]
Dedupe-Key: [sha256 hex of normalized tipo+escopo+causa]

Context:
- ...

Symptom:
- ...

Root cause and affected flow:
- ...

Correction:
- ...

Evidence (path or link, no secrets):
- ...

Safe prevention or regression test:
- ...

Manual validation, if needed:
- ...
```
