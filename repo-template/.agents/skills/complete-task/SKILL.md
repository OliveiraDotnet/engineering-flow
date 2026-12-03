---
name: complete-task
description: Review task completion and report implemented, verified, failed and pending acceptance criteria with actual artifacts.
---

# complete-task

Leia o contrato comum em docs/engineering-flow/workflow.md do repositório quando aplicável. Plano, aprovação humana, testes aprovados e evidência são requisitos do fluxo; autorização existente persiste. Em modo independente o agente ativo entrega; não há delegação automática.

Confira diff e novos arquivos, escopo aprovado e cada critério. Reuna cenários, esperado, observado, artefato e status seguindo docs/engineering-flow/workflow.md. Use relatórios existentes; não invente evidência, cobertura ou sucesso por inspeção.

Se não houve aprovação de testes, destaque ausência de validação e pergunte se devem ser incluídos; entregue o implementado como não validado enquanto isso. Ferramenta ausente, teste falho e evidência incompleta continuam explícitos. Correções/reexecuções só no envelope. Evidências transitórias ficam fora da fonte; redija dados sensíveis.

Após o Gate 2 e **antes** de `session-state close`, este skill é o **único escritor** de lição durável: avalie `maintain-agent-memory` com o filtro de evidência (abertura + prova de fechamento, revalidação independente, chave de idempotência e `ef_scan`). Só grave lição em `docs/ai/` ou no `ai-memory` quando o ciclo fechou com prova; sem fechamento, não grave. Não grave em `AGENTS.md` neste hook. Não grave no `PASSED` pré-Gate 2 — nesse momento só existe candidato na seção "Lições e regras" de `EVIDENCIA.md`. Em seguida, ainda após o Gate 2 e **antes** de `session-state close`, avalie `compile-skills`: se o card declarou `- Gera Skill: sim` no plano e o ciclo é elegível (gates registrados, evidência 100% verificada), gere o staging e peça revisão humana; o passo é opcional por card.

Ao encerrar o card, feche `.agent-pack/.runtime/session-state.json` gravando 1 linha de telemetria local em `.agent-pack/.runtime/metrics.jsonl` e removendo os artefatos transitórios do card (`TASK_SPEC.md`, `test-status.json`, `NEXT_PROMPT.md`, `implementor-prompt-*.md`) via `.agents/tools/session-state.{ps1,sh} close` (preservando `metrics.jsonl` e `repo-map.txt`). Relate arquivos, decisões, comandos/resultados, links, pendências e riscos, sem ações externas implícitas.
