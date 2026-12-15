# Adoção — SpecGuard 6 (Engineering Flow 6.0)

Instalação e exemplos: [README](README.md) e [manual](MANUAL_DE_USO.md). Versão atual `6.3.2`. O **SpecGuard 6** evolui a linha `5.x` mantendo o fluxo 100% agnóstico de ferramenta (fonte canônica em `.agents/`, com espelhamento opcional via `-Harness`/`-SkillsDir` para o diretório nativo de skills de qualquer harness) e a escolha de versionamento por projeto. Instala as ferramentas operacionais em `.agents/tools/` (checkpoint estruturado de sessão com limpeza de runtime no `close` via `.agents/tools/session-state.{ps1,sh}`, trava `.agents/tools/task-lock.{ps1,sh}` e guarda determinística pré-Gate 2 `.agents/tools/verify-envelope.{ps1,sh}` com leitura de branches protegidas do `AGENTS.md`), cache de símbolos por commit (`inspect-repo -GenerateRepoMap`), Playbooks de Arquitetura Greenfield/Brownfield, decisões `Dxx` escopadas (`applies_to`), Risk Tiering (`Tier 0/1/2`), telemetria local (`metrics.jsonl`) e Fitness Functions no `harness-cycle`. Na raiz do repositório `engineering-flow`, `tools/{verify-envelope,session-state,task-lock}.{ps1,sh}` permanecem como wrappers finos de compatibilidade. Este pack não instala runtimes nem configura contas externas.

## Instalação e versionamento

Inspecione com DiscoverOnly/--discover-only, confira Git roots e perfis, faça DryRun/--dry-run e instale dentro do escopo autorizado. Core sempre, web/sqlserver/mobile sugeridos por evidência, quality apenas explícito. Perfil explícito evita autodetecção. Vários repos recebem instalação por Git root; pasta não Git requer AllowNonGit/--allow-non-git. Repo Git vazio recebe instruções e segue new-project para planejar antes de criar aplicação.

Antes de instalar ou atualizar, pergunte se o usuário deseja versionar o pack ou manter apenas a referência em `AGENTS.md`, salvo escolha já informada. Passe `-PackMode` ou `--pack-mode` com a resposta em cada repositório.
1. Executa-se o instalador apontando para o repositório (ex: `bash ./scripts/install-agent-pack.sh /caminho/repo --profile web,sqlserver`). **Orientação para o harness que executa a instalação:** identifique o diretório padrão de leitura de skills do próprio harness (para autocomplete/IntelliSense) e passe `--harness <claude|cursor|copilot|dsh|agents>` ou `--skills-dir <dir-relativo>` (ex.: `--harness claude` → `.claude/skills` + `.claude/agents`; `--harness dsh` ou `--skills-dir .dsh/skills` → `.dsh/skills`). O instalador espelha as skills do perfil escolhido e protege automaticamente esse diretório no `.gitignore`. Sem `--force`, arquivos divergentes preexistentes geram sidecars `*.agent-pack.new` para revisão sem sobrescrever customizações locais.
2. Em `local`, o instalador mantém apenas `AGENTS.md` do pack versionável e não cria um novo estado. Em `versioned`, a nova instalação gera `.agent-pack/state.txt` e permite versioná-lo junto com `.agents/`, `docs/engineering-flow/`, `docs/ai/`, `prompts/` e `AGENTS.md`.
3. Preserve os blocos `ef:managed` e as regras próprias de `AGENTS.md`. Mantenha runtime, logs, evidências, espelhos e configurações locais fora do Git nos dois modos.
4. Opcionalmente, configura-se o arquivo `.ai-memory.toml` local (`workspace = "<slug-do-projeto>"` e `project = "<slug-do-repo>"`), preenchem-se as Convenções do Projeto em `AGENTS.md` e inicializam-se `Planejamento/DEMANDAS.md` e `Planejamento/scripts/{PendentesProducao,Releases,Aplicados}`.
5. **Commit da instalação/upgrade do SpecGuard:** para versionar os arquivos autorizados resultantes da adoção ou atualização do pack (sem tocar código de aplicação), abra uma branch de manutenção (`chore/specguard-vX.Y.Z` a partir da branch principal do repositório) e solicite aprovação humana no Gate 2 antes de commitar/subir — não exige Card `AB-<ID>` (salvo regra interna do projeto) e nunca commita direto na branch de produção. Se você trocou de branch após rodar o instalador, confira na branch ativa com `git check-ignore` que `.ai-memory.toml` e as pastas operacionais continuam ignorados.

## Atualização por Reconciliação (`update-agent-pack`) ou Reinstalação Limpa

- **Reinstalação local sem estado (sem `--force`):** Como as pastas `.agents/`, `docs/engineering-flow/` e `prompts/` são locais (ignoradas no Git) e `AGENTS.md` guarda as regras do projeto, para atualizar basta rodar `install-agent-pack` **sem** `--force`: o instalador preserva `AGENTS.md` e `docs/ai/` locais, gerando sidecars `*.agent-pack.new` para revisão quando houver diferença.
- **Merge por blocos no `AGENTS.md` com `--force` / `-Force`:** Use `--force` para atualizar automaticamente os blocos gerenciados (`<!-- ef:managed:begin:<id> -->` … `<!-- ef:managed:end:<id> -->`) do `AGENTS.md` via merge por blocos (preservando todo conteúdo do projeto fora dos blocos e gerando backup `AGENTS.md.agent-pack.backup-*`) e atualizar arquivos `managed` (com backup). Arquivos `seed` (`docs/ai/*`) **nunca são sobrescritos** mesmo com `--force` — o conteúdo local é preservado e divergências de template geram apenas sidecar `*.agent-pack.new`. Se o `AGENTS.md` atual não tiver marcadores `ef:managed` (ou tiver marcadores malformados), o instalador mantém o `AGENTS.md` intacto, preserva `AGENTS.md.agent-pack.new` para revisão e sai com **código 7** (`AGENTS_MD_MERGE_SKIPPED`).
  - **Migração única para repositórios antigos (sem marcadores):** o Tech Lead do repositório envolve as seções do pack no `AGENTS.md` com os marcadores `ef:managed` usando `AGENTS.md.agent-pack.new` como referência e reinstala com `--force`.
- **Reconciliação (`update-agent-pack`)** — Para repositórios com `.agent-pack/state.txt`, execute `-Check` ou `--check`, revise os conflitos e só então use `-Apply` ou `--apply` com o modo escolhido.
- **Sem estado** — Se houver arquivos reconhecidos pelo catálogo de compatibilidade, confira o plano de adoção antes de atualizar. Caso contrário, reinstale sem `--force` e revise cada `*.agent-pack.new`, começando pelo `AGENTS.md`.

| Propriedade | Comportamento |
|---|---|
| managed | Skills, prompts e docs do método; atualizados pelo pack |
| merge | `AGENTS.md` e configuração local preservados com proposta de diferenças para revisão/merge |
| seed | `docs/ai/*` pertencem ao repositório local; não são sobrescritos silenciosamente por template |

## Camada de Harness (`Implementor` + `Tester` + `harness-cycle`)

**Sem agentes globais (6.3.0):** não existem Implementor nem Tester globais; cada Tech Lead cria o seu Implementor, que cria o seu Tester (o TL também chama o Tester direto), com retorno obrigatório ao delegador. Commit só pelo Implementor-raiz; push só pelo TL. Os **disjuntores** limitam profundidade (padrão 3) e tokens por ciclo (`ef:budget`): `session-state delegate` sai com **15** (`DEPTH_EXCEEDED`) e `session-state spend` com **16** (`BUDGET_EXCEEDED`); `verify-envelope` e `supervise-harness` usam os mesmos códigos e gravam `reason` em `test-status.json`.

O SpecGuard 6 formaliza os dois papéis da base da pirâmide que operam diretamente sobre o código-fonte:
- **`Implementor` (`prompts/12-implementor-harness.md` e `run-implementor.{sh,ps1}`):** recebe o `TASK_SPEC.md` (e o relatório de falha do Tester quando em retentativa), não cria nem valida o `.agent-pack/.runtime/task.lock` (que deve ser adquirido previamente via `.agents/tools/task-lock.{sh,ps1} acquire` por quem abre a tarefa), altera o código na branch do card (`feat/AB-<ID>-<slug>` ou `fix/AB-<ID>-<slug>`) sem fazer commit durante o loop, e executa o `git commit` exclusivamente quando invocado com `--commit-gate2` após o ok humano no Gate 2 (removendo o `task.lock` após o commit bem-sucedido).
- **`Tester` (`prompts/13-tester-harness.md` e `run-tester.{sh,ps1}`):** nunca altera código de negócio; valida `R0-RED` (falha antes do fix), `R0-GREEN` (passa após o fix) e `FULL`, gravando `.agent-pack/evidencias/<CardId>/EVIDENCIA.md` e `.agent-pack/.runtime/test-status.json`.
- **Supervisor (`supervise-harness.{sh,ps1}`):** executa o loop fechado pré-Gate 2 entre `run-implementor` e `run-tester` com limite máximo de 3 tentativas.
- **Comunicação CLI Sólida e Não-Bloqueante:** Quando um bot ou supervisor invoca um harness via CLI em modo headless, o comando deve incluir as flags não-interativas do respectivo CLI para evitar bloqueios aguardando confirmação humana no terminal.

## Limites verificáveis

Detectores levantam manifests, projetos, CI/scripts e pistas de runtime/provider sem imprimir conexão, script body ou segredo. PowerShell retorna JSON/markdown com metadados; Bash retorna markdown e caminhos para inspeção posterior. Não são parsers universais nem executam app/teste. Verifique versão e comando no repo real. SQL genérico não identifica SQL Server; use provider/T-SQL específico. AndroidManifest, alvos iOS em projeto Xcode, pubspec/MAUI e dependências mobile/híbridas são pistas que precisam confirmação; Kotlin/Swift isolados não selecionam mobile. Tecnologias não reconhecidas continuam investigáveis.

Testes do pack exercitam scripts, instalação limpa, ciclo de harness (`test-harness-cycle`), atualização/ownership/seleções, rollback e fixtures. Checks de contrato são estáticos, não prova de obediência de modelos. Browser real, banco, app desktop ou device mobile só são verificados quando executados e autorizados na tarefa. Zero testes, ambiente ausente, falha e evidência incompleta são estados distintos. [Capabilities](repo-template/docs/engineering-flow/capabilities.md) define evidência por área. Os testes PowerShell exigem PowerShell 7 ou mais novo; cada `.ps1` tem equivalente `.sh`.

## Higiene Git no destino

Instalação e atualização acrescentam somente padrões faltantes ao `.gitignore` existente, preservando conteúdo, encoding UTF-8, BOM e CRLF originais. DryRun/WhatIf e Check não escrevem.

Se o repositório tiver um `.gitignore` herdado (por exemplo da linha 3.0) que ignore `AGENTS.md`, o instalador verifica `git check-ignore` no preflight (antes de copiar qualquer arquivo, exceto com `--allow-non-git`) e executa `protect-engineering-flow-files` no modo `unignore-agents-md` (`-UnignoreAgentsMd` no PowerShell) para acrescentar `!AGENTS.md` ao fim do `.gitignore` sem apagar nem alterar regras existentes; se `AGENTS.md` permanecer ignorado após o append, aborta com exit `5`.

No modo `local`, `protect-engineering-flow-files.{sh,ps1}` garante que todas as pastas e artefatos operacionais (incluindo diretórios espelho passados via `-Harness`/`-SkillsDir`) fiquem ignorados no `.gitignore`:
```gitignore
*.agent-pack.new
*.agent-pack.backup-*
.agent-pack/
.agents/
.grok/
.ai-memory.toml
docs/engineering-flow/
docs/ai/
prompts/
.engineering-flow-evidence/
Planejamento/
planejamento/
```
Se o Git já rastreia arquivos do pack, selecionar `local` interrompe a operação. Revise com a equipe a migração do índice separadamente. O instalador não retira arquivos do Git.

## Repositório de Skills

Repositório Git **separado e privado** (o pack não o cria), configurado por `- Repositório de Skills: <caminho ou URL>` no `AGENTS.md` ou por `EF_SKILLS_REPO`. Nesta versão os Tech Leads só o **consultam** (`compile-skills.sh query`). O staging fica em `.agent-pack/skills-staging/<card>/` (ignorado no Git). `promote` exige `--approved-by` e `--review-ref`, recusa resíduo de generalização e staging alterado, e deixa a alteração **sem commit**. O índice do repositório de Skills é gerado com `tools/generate-skills-index.sh --skills-root <repo> --output <repo>/SKILLS-INDEX.md` (`-SkillsRoot` no PowerShell). Denylist de nomes de cliente: `EF_SKILLS_DENYLIST_FILE`, fora do repositório.
