---
name: compile-skills
description: Use depois do Gate 2 aprovado e antes do `session-state close`, para transformar um ciclo validado em Skill versionada em staging, com revisão humana obrigatória. Não use para skill manual: use `create-repo-skill`.
---

# compile-skills

**Entrada exigida:** Card com Gate 1 e Gate 2 registrados no session-state, test-status passed=true com secretScan clean e evidência 100% verificada.

Leia o contrato comum em docs/engineering-flow/workflow.md do repositório quando aplicável. SpecGuard 6 execution gate: plano, aprovação humana (Gate 1 e Gate 2), testes aprovados e evidência são requisitos do fluxo; autorização existente persiste. Esta skill não delega, não comita e não faz push.

Transforma o que passou nos gates (spec, critérios, evidência, último prompt) em uma Skill generalizada, **em staging**. Nada entra no repositório de Skills sem revisão humana. Para procedimento recorrente sem ciclo de origem use `create-repo-skill`; as regras de qualidade (nome lowercase-hyphen sob 64 caracteres, sem segredo, sem sobrescrever homônima) são as mesmas e não são duplicadas aqui.

Script: `.agents/skills/compile-skills/scripts/compile-skills.sh` (e `.ps1`). Staging: `.agent-pack/skills-staging/<card>/` (ignorado no Git; sobrevive ao `close`).

## Passos (nesta ordem)

1. **Elegibilidade:** `compile-skills.sh eligibility`. Recusa com `NOT_ELIGIBLE` (exit 3, nada gerado) se faltar Gate 1/Gate 2 registrado (`session-state update --gate gate1|gate2 --approved-by "<nome>"`), `test-status.json` com `passed=true` e `secretScan.status=clean`, evidência com 100% `verificado`, `verify-envelope` verde ou card coerente. O TL decide no Gate 1 (`- Gera Skill: sim|não`).
2. **Coleta:** `collect` copia somente texto das fontes do pack e gera `collect-report.md` separando "passou" de "descartado". Não copia logs, prints nem dumps.
3. **Generalização:** `generalize` remove CPF/CNPJ, e-mail, telefone, IP/host, connection string, tokens, caminhos de máquina, `AB-<número>` (vira `AB-<ID>`) e termos da denylist externa `EF_SKILLS_DENYLIST_FILE`. O relatório traz só contagens, nunca valores. Resíduo > 0 = `GENERALIZATION_BLOCKED` (exit 4); revisor humano não consegue promover por cima.
4. **Empacotamento:** `package --name <skill> --domain <d>` gera `SKILL.md` com `name`, `description`, `domain`, `version`, `source: compile-skills`, `input`.
5. **Similaridade, versão e diff:** `>= 0,85` mesma Skill (nova versão semver, `proposed.diff`, `CHANGELOG.md` da Skill); `0,60–0,85` `NEEDS_HUMAN_CHOICE` (exit 6; decisão humana via `--decision new|version`); `< 0,60` nova `1.0.0`. Nome igual ao de skill do pack = `NAME_COLLISION` (exit 5); skill do pack nunca é alterada.
6. **Revisão humana:** `REVIEW.md` (resumo, relatórios, diff, roteiro em `references/review-checklist.md`). Peça a revisão ao Aprovador Humano.
7. **Promoção:** `promote --name <skill> --approved-by "<nome>" --review-ref <REVIEW.md>`. Exige os dois argumentos (senão exit 2), recusa resíduo e staging alterado desde o REVIEW (exit 8). Sem repositório de Skills configurado: `BLOCKED_BY_DECISION` (exit 7), sem inventar destino. Copia como alteração **não commitada**; commit é do Implementor após ok humano e push é do TL.
8. **Índice:** `tools/generate-skills-index.sh --skills-root <repo de Skills>`; o pack também regenera `SKILLS-INDEX.md`.
9. **Registro na evidência:** anote em `EVIDENCIA.md` a Skill gerada (nome, versão, hash do staging, aprovador), sem valores sensíveis. Só então rode `session-state close`.

## Repositório de Skills

Repositório Git separado, configurado por `- Repositório de Skills: <caminho ou URL>` no `AGENTS.md` ou por `EF_SKILLS_REPO`. O pack não o cria. Consulta pelo próximo TL: `compile-skills.sh query --domain <d> [--text <termos>]` (somente leitura). Não há sincronização automática para `.agents/skills/` nesta versão.

## Referências

- `references/skill-package-format.md`
- `references/generalization-checklist.md`
- `references/review-checklist.md`
- `references/similarity-and-versioning.md`
