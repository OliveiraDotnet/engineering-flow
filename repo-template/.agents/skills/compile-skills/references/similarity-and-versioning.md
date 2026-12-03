# Similaridade e versionamento

Score em [0,1]: 0,2 nome + 0,5 descrição + 0,3 vocabulário do corpo (Jaccard de tokens); domínio diferente divide por 2. Mesmo nome no repositório de Skills conta como no mínimo 0,85.

| Score | Resultado |
|---|---|
| >= 0,85 | mesma Skill: nova versão |
| 0,60 a 0,85 | parecida: `NEEDS_HUMAN_CHOICE`, decisão humana |
| < 0,60 | nova, `1.0.0` |

Semver: patch = redação; minor = passo ou checklist novo (padrão); major = muda gatilho ou comportamento (`--bump`). A pasta mantém o nome; o histórico vive no Git do repositório de Skills e em `CHANGELOG.md` da Skill. Nunca sobrescreva skill própria homônima sem diff e aprovação; nunca altere skill gerenciada do pack.
