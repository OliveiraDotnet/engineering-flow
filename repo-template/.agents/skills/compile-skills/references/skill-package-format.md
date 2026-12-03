# Formato da Skill gerada

Frontmatter obrigatório:

```yaml
name: <lowercase-hyphen, menos de 64 caracteres, igual ao nome da pasta>
description: <gatilho: quando usar e quando não usar>
domain: <ex.: dotnet, sqlserver, web, legado, db-change>
version: <semver, 1.0.0 para Skill nova>
source: compile-skills
input: <entrada exigida; alimenta o índice>
```

Corpo: gatilho, pré-condições, passos que alteram decisões, checklist de teste, critérios de pronto e anti-padrões. `references/` e `scripts/` só quando úteis, com caminhos relativos. Sem valor de segredo, sem acoplamento a `.agent-pack/.runtime`, sem referência ao card real (use `AB-<ID>`).

`generate-skills-index` ignora chaves desconhecidas (`domain`, `version`, `source`).
