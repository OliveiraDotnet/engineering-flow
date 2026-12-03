# SpecGuard 6 (Engineering Flow) — contrato de execução

Triagem por card (`AB-<ID>`) → entender a demanda → plano técnico (Gate 1) → aprovação humana → implementar na branch do card (`Implementor` + `Tester` em loop fechado) → reunir evidências → Gate 2 (commit) → homologação → produção isolada, Tag, SQL e OS de Infra.

O fluxo é definido por papéis e hierarquia de trabalho, não por ferramentas específicas (veja Papéis). Qualquer desenvolvedor pode operar **com um único harness acumulando papéis** (modo standalone) ou **distribuir a hierarquia entre agentes especializados**. Leia somente o índice de skills e carregue a skill escolhida; o nome `$skill` indica invocação nativa, não comando de shell. Instruções locais e autorização humana definem o envelope de execução (`execution envelope`).

## Papéis (Roles) e Hierarquia

| Papel | O que faz no fluxo | Modo Standalone (1 Harness) vs. Modo Multi-Bot |
|---|---|---|
| Aprovador humano | Única autoridade decisória (`sole decision authority`): aprova o Gate 1 (envelope), o Gate 2 (commit e push), decide `BLOCKED_BY_DECISION` / `UNABLE_TO_VALIDATE` e qualquer ida para produção. Não é delegável. | Sempre o usuário humano (ok explícito do aprovador humano). |
| Planejador (Engenheiro-Chefe) | Está no topo da coordenação. Recebe demandas (cards, chat ou e-mail), garante a existência do card (`AB-<ID>`), consulta o `ai-memory`, fecha o plano técnico e o envelope do Gate 1 com o aprovador, acompanha o `Planejamento/DEMANDAS.md` (incluindo cobrança de demandas paradas em homologação) e delega a execução/instalação ao papel Revisor/Entrega. | No modo standalone, o próprio harness planeja com o usuário; no modo multi-bot, um agente planejador/engenheiro-chefe dedicado conduz a triagem. |
| Revisor/entrega (Tech Lead de Repositório) | Responsável operacional pelo(s) repositório(s) do projeto: executa a instalação limpa do pack (onde **apenas `AGENTS.md` é versionado**), confere e adquire o LOCK (`.agent-pack/.runtime/task.lock` via `.agents/tools/task-lock.{sh,ps1} acquire`), mantém `.ai-memory.toml` e `Planejamento/DEMANDAS.md`, escreve o `TASK_SPEC.md` (com o bloco `ef:paths`), acompanha o ciclo `Implementor` ↔ `Tester` (só o harness executa `supervise-harness`, `run-*` e `--commit-gate2`), revisa diff e evidência, faz push e merge na homologação (mantendo a branch do card viva) e, após ok explícito do aprovador humano, promove a branch do card para a `main`, gera a Tag `vX.Y.Z`, consolida o SQL da release, gera a OS da Infra e exclui a branch do card. | No modo standalone, acumulado pelo harness ou usuário; no modo multi-bot, 1 bot especialista por repositório/projeto. |
| Implementor (Harness Coder) | Executa só o envelope aprovado na branch do card (`feat/AB-<ID>-<slug>` ou `fix/AB-<ID>-<slug>`): altera o código-fonte, consome falhas apontadas pelo `Tester`, nunca faz push e é o **único** que executa `git commit` depois do ok explícito no Gate 2 (`--commit-gate2`, removendo o `task.lock` após o commit bem-sucedido; `run-implementor` não cria nem valida o lock). | Qualquer harness CLI ou IDE (invocado diretamente ou via `harness-cycle/scripts/run-implementor.{sh,ps1}`). Instância efêmera **do Tech Lead** (não existe Implementor global); pode criar o seu Tester e sub-implementors dentro dos disjuntores. |
| Tester (Harness QA / Validador) | Nunca altera código de negócio. Valida o `R0-RED` (falha antes do fix) e o `R0-GREEN` (passa depois do fix) em bugs, roda as suítes aprovadas (unitário/integração ou Playwright E2E completo quando legado acoplado) e grava `.agent-pack/evidencias/<CardId>/EVIDENCIA.md` e `.agent-pack/.runtime/test-status.json`. | Mesmo harness em passo de verificação ou runner dedicado via `harness-cycle/scripts/run-tester.{sh,ps1}`. Instância efêmera **do Tech Lead** (não existe Tester global); o TL o chama direto ou o Implementor o cria; sub-testers só leem e executam suíte. |
| Publicador / Validador (opcional) | Audita branches/releases ou executa push quando acionado explicitamente pelo aprovador humano. | Opcional. |

Um mesmo agente pode acumular papéis: trabalhando sozinho com apenas um harness, o agente planeja, implementa, testa e revisa dentro do envelope aprovado, sem depender de bots externos.

## Instalação Limpa e Desacoplamento 99,9% (Apenas `AGENTS.md` Versionado)

Para manter o SpecGuard 6 99,9% desacoplado do repositório alvo e não poluir o Git de equipes compartilhadas:
- O instalador (`install-agent-pack.{sh,ps1}`) faz uma instalação limpa, **não gera arquivos de versão/estado (`.agent-pack/state.txt`)** e consolida arquivos equivalentes existentes sem deixar resquícios de instalações anteriores.
- O script `protect-engineering-flow-files.{sh,ps1}` adiciona todas as pastas e artefatos operacionais (`.agents/`, `.grok/`, `.agent-pack/`, `.ai-memory.toml`, `docs/engineering-flow/`, `docs/ai/`, `prompts/`, `Planejamento/`, `planejamento/`, `.engineering-flow-evidence/`, `*.agent-pack.new`, `*.agent-pack.backup-*`) ao `.gitignore` do repositório alvo — incluindo todos os arquivos runtime da v6 (`session-state.json`, `metrics.jsonl`, `NEXT_PROMPT.md`, `repo-map.txt`).
- Se um `.gitignore` herdado (ex.: EF 3.0) estiver ignorando `AGENTS.md`, o instalador aciona `protect-engineering-flow-files.{sh,ps1}` no modo `unignore-agents-md` (`-UnignoreAgentsMd`) durante o preflight para acrescentar `!AGENTS.md` ao fim do `.gitignore` (preservando regras existentes, UTF-8, BOM e CRLF; sai com código `5` se continuar ignorado).
- **Somente o arquivo `AGENTS.md` na raiz permanece versionável** no Git do projeto — e quando já existir, **é sempre consolidado via blocos gerenciados (`ef:managed`), nunca apagado ou recriado do zero**.

## Triagem (Intake) e Ciclo de Branches por Card

- **Regra Sem Card = Sem Branch:** Toda demanda de produto/bug/feature deve ter um card correspondente (`AB-<ID>`) registrado antes da abertura da branch e da OS. O estado de todas as demandas do projeto é rastreado em `Planejamento/DEMANDAS.md` (`TRIAGEM` → `EM_DEV` → `EM_HOMOLOGACAO` → `APROVADA_PROD` → `EM_PRODUCAO`).
- **Exceção de Manutenção do SpecGuard (`chore/specguard-vX.Y.Z`):** Alterações restritas à instalação, bootstrap ou atualização do próprio SpecGuard (tocando **apenas `AGENTS.md` e/ou `.gitignore`**, sem código de aplicação) podem usar branch de manutenção (`chore/specguard-vX.Y.Z` ou `chore/bootstrap-specguard`) criada a partir da branch principal do repositório, **sem exigir Card `AB-<ID>`** (salvo política interna do projeto). Continua obrigatório o Gate 2 humano antes de commitar/subir — nunca commitar direto na branch de produção.
- **Branch por Card:** Toda branch de trabalho inclui o ID do card no nome (`feat/AB-<ID>-<slug>` ou `fix/AB-<ID>-<slug>`) e **nasce obrigatoriamente a partir da `main` (`master`)**, salvo exceção explícita documentada por projeto na diretriz de entrega.
- **Loop Fechado de Harness (`Implementor` ↔ `Tester` antes do Gate 2):** Com o `task.lock` ativo, **só o harness** (`Implementor` ou `Tester`, ou o mesmo agente acumulando papéis no modo standalone) executa `supervise-harness.{sh,ps1}`, `run-implementor`, `run-tester` e `--commit-gate2`: (1) em bugs, `Tester` em `R0-RED` confirmando a falha antes do fix; (2) `Implementor` aplicando o fix/feature na working tree sem comitar; (3) `Tester` em `R0-GREEN` / `FULL`; se falhar, retorna o log ao `Implementor` (até 3 tentativas; se exceder, para com `UNABLE_TO_VALIDATE`; os disjuntores `DEPTH_EXCEEDED` (15) e `BUDGET_EXCEEDED` (16) também param o ciclo e devolvem ao Tech Lead). O revisor/entrega escreve o `TASK_SPEC.md` (com `ef:paths`), revisa diff e evidência e conduz push, PR e merge. Só quando `STATUS=PASSED` as evidências sobem para o Gate 2.
- **Homologação sem travar Produção:** Após o commit aprovado no Gate 2, o revisor/entrega faz push da branch do card e realiza o merge na branch de integração/homologação (`hom`, `develop` ou `hml`), **sem excluir a branch do card**.
- **Promoção Isolada para Produção:** Quando uma demanda é aprovada para produção (com ok explícito do aprovador humano), o revisor/entrega faz o merge **da branch do card (`feat/AB-<ID>-<slug>`) diretamente na `main`/`master`**. Isso garante que apenas a demanda validada suba para produção, enquanto a branch de homologação preserva todas as demandas em teste.
- **Exceção "repositório sem branch de homologação":** A regra da branch de homologação vale por padrão. A exceção só vale quando registrada explicitamente no `AGENTS.md` do repositório (`- Exceção sem homologação: sim — aprovado por <aprovador humano> em <data>, motivo: <...>`) com ok explícito do aprovador humano; nesse caso, o merge vai da branch do card diretamente para `main`/`master`, com o mesmo ok explícito de produção. Sem esse registro em `AGENTS.md`, a regra de homologação continua valendo.
- **Fechamento de Versão e Limpeza:** Após o merge na `main`/`master`, o revisor/entrega cria a Tag semântica (`vX.Y.Z`), consolida apenas os scripts SQL dos cards daquela Tag em `Planejamento/scripts/Releases/vX.Y.Z_consolidado.sql`, gera o resumo da OS para a Infra (`OS-INFRA-vX.Y.Z.md`) e **só então exclui a branch do card**.

## Modos de operação e Risk Tiering (Anti-Spec-Sprawl)

Para evitar burocracia excessiva em tarefas simples e concentrar rigor onde há risco real, toda demanda é classificada em 3 tiers (compatíveis com **Trivial** e **Completo**):

- **Tier 0 (`Trivial`):** exatamente 1 critério observável, sem risco a dados, contratos, auth ou migração. O agente escreve o critério em uma frase, o implementador executa e entrega o diff para ok humano. Sem plano formal e sem tabela de evidência. A evidência do Trivial é um resumo curto do implementador com o arquivo alterado. Uma linha de conferência não substitui esse resumo.
- **Tier 1 (`Padrão` — Completo enxuto):** bug ou fatia de feature **dentro da arquitetura existente**, sem mudança de schema/migration de produção, sem alteração de autenticação/autorização/LGPD, sem quebra de contrato público e sem dependência nova. Usa **Gate 1 enxuto** (máx. 10 linhas: objetivo, `ef:paths`, `R0`/testes, riscos), loop fechado `Implementor ↔ Tester`, evidência objetiva e Gate 2.
- **Tier 2 (`Crítico` — Completo rigoroso):** envolve migration/SQL de produção, segurança/auth/LGPD, contrato público de API, dependência nova (com auditoria de lock file) ou mudança arquitetural. Exige **Gate 1 completo**, decisão `Dxx`/ADR com escopo em `docs/ai/decisions-and-pendencies.md`, auditoria de `docs/ai/external-boundaries.md`, bateria completa e Gate 2 rigoroso.
- Regra de corte: qualquer coisa além do Tier 0 (`Trivial`) é `Completo` (Tier 1 ou Tier 2); na dúvida entre Tier 1 e Tier 2, escolha **Tier 2**.
- Commit e push seguem o Gate 2 em todos os tiers.

## Anti-padrões

Leia [anti-patterns.md](anti-patterns.md) antes de iniciar qualquer tarefa, nos dois modos.

## Subagentes por Tech Lead

**Não há Implementor nem Tester globais.** Cada Tech Lead (TL) cria, sob demanda e dentro do envelope aprovado no Gate 1, o seu Implementor; o Implementor cria o seu Tester; o TL também chama o Tester diretamente (TL → Implementor → Tester, e TL → Tester direto). A recursão para baixo é permitida, sempre com **retorno obrigatório ao delegador** a cada nível, e os gates permanecem humanos e intactos.

- A autorização de delegação vem do Gate 1: o envelope aprovado lista papéis e limites (`ef:budget`). Dentro dele, delega-se sem perguntar de novo; fora dele vale `BLOCKED_BY_DECISION`. "Sem delegação automática" significa sem delegação fora do envelope autorizado no Gate 1.
- Cada delegação é registrada no `session-state` (`delegate`, com `delegationId`, `parent` e `depth`) e o gasto também (`spend`).
- **Commit só pelo Implementor-raiz do TL; push só pelo TL.** Sub-implementors trabalham em worktree isolado e devolvem diff ao pai. O Tester nunca altera código de negócio. Subagentes não adquirem `task.lock` e não fazem push.
- Alguns TLs criam também, sob demanda e dentro do `ef:budget`, subagentes especializados (analista de segurança, analista funcional, designer UX, desenvolvedor). Todos, inclusive Implementor e Tester, só têm lição gravada na memória do repositório quando o ciclo fecha com prova; o único escritor é `complete-task` depois do Gate 2 (`maintain-agent-memory`).

## Disjuntores de delegação

Dois limites impedem recursão e gasto descontrolados. O Gate 1 pode declarar o bloco, no mesmo estilo do `ef:paths`, no `TASK_SPEC.md`:

```text
<!-- ef:budget:begin -->
max_depth: 3
max_tokens_per_cycle: 300000
max_children_per_node: 3
<!-- ef:budget:end -->
```

Valores inteiros; `max_depth` entre 1 e 5 (acima de 5 só com `decision_ref` humano registrado). Profundidade: TL = 0, Implementor = 1, Tester filho do Implementor = 2, sub-agente dele = 3; um nível a mais é `DEPTH_EXCEEDED` (exit 15). Tokens: o orçamento por ciclo sugerido é 300 000 no Tier 1 e 800 000 no Tier 2; estourar é `BUDGET_EXCEEDED` (exit 16). Os tokens vêm do que o harness reporta (`reported`) ou de estimativa marcada `estimated`. Sem o bloco, a profundidade 3 é imposta quando houver delegação e os tokens ficam `UNMETERED` (aviso, sem bloquear).

Ao estourar qualquer um, o ciclo para (não consome tentativa nem vira `UNABLE_TO_VALIDATE`), grava `reason` em `test-status.json`, devolve ao TL, e `verify-envelope` barra o Gate 2. Continuar exige nova aprovação humana. O limite de 3 tentativas e o orçamento por fase continuam valendo.

## Orçamento por fase

O plano declara um teto por fase, em leituras de arquivo e/ou minutos (e até 3 ciclos no loop `Implementor` ↔ `Tester`, além dos disjuntores de profundidade e tokens). Teto excedido sem entrega: o agente para e devolve o que tem com status `pendente` / `UNABLE_TO_VALIDATE`. Continuar exige nova aprovação humana.

## Plano e aprovação

Antes de implementar, apresente objetivo, card (`AB-<ID>`), branch (`feat/AB-<ID>-<slug>`), critérios de aceitação observáveis, escopo/não objetivos, componentes afetados, riscos/decisões, avaliação de saúde de testes no legado, testes propostos, ferramentas/ambiente necessários e evidências esperadas. Investigação e plano não autorizam implementação.

Registre o que foi aprovado: implementação, testes/cenários/comandos, ambiente e ações externas. O aprovador humano também pode registrar **liberação parcial** no Gate 1 em `docs/ai/decisions-and-pendencies.md` (ex.: liberar base técnica/persistência dev enquanto regras de negócio ou integrações externas seguem bloqueadas por pendências `Pxx`), ficando o agente restrito ao subconjunto liberado. Ausência de pedido de testes não é autorização automática: destaque a validação faltante e pergunte se deve incluí-la. Autorização explícita existente persiste; não peça novamente por passos cobertos. Se só implementação foi aprovada, entregue como implementado e não validado, com verificações pendentes. Inspeção de código não prova teste executado.

Em bug, o R0 entra no plano padrão dos dois modos, então o teste deixa de ser "ausente": a aprovação do Gate 1 cobre o R0. Fora desse plano, a ausência de pedido continua sem autorizar teste.

Mudança material de escopo, comportamento, arquitetura/contratos, dependências (inclusive transitivas relevantes em lock files), saídas externas fora de `docs/ai/external-boundaries.md`, segurança/dados ou validação retorna à decisão humana com evidência, opções e recomendação (`BLOCKED_BY_DECISION`). Não troque ambiente nem instale ferramentas para contornar uma limitação. Um handoff não amplia permissões.

**Gate 2:** commit e push exigem o ok explícito do aprovador humano, dado depois de ele ver as evidências. O commit é feito só pelo implementador (`Implementor`). O push é feito só pelo revisor/entrega (ou publicador) ou, quando indisponível, pelo aprovador humano manualmente. Nenhum outro agente comita ou dá push. Nunca na main ou na master, nunca force push.

## Diretriz de entrega (SpecGuard 6)

As regras detalhadas de entrega por card, promoção isolada para `main`, tag e convenções por projeto ficam na raiz do repositório engineering-flow, em `diretrizes/DIRETRIZ-entrega-pelo-bot-de-projeto.md`.

## LOCK

O LOCK fica em `.agent-pack/.runtime/task.lock` no repositório em trabalho. O arquivo não é versionado.

- Quem cria: quem abre a tarefa (ex.: o revisor/entrega ou o coordenador standalone), executando `.agents/tools/task-lock.{sh,ps1} acquire` após conferir que não existe outro LOCK ativo. O runner `run-implementor` não cria nem valida o lock; ele apenas o remove depois de um commit do Gate 2 bem-sucedido.
- Conteúdo: o harness (`default` ou nome informado), a tarefa (card), a branch, o responsável (campo `bot`), `acquired_at` e `head`.
- Quando expira: no commit da tarefa (removido pelo `run-implementor` após o commit do Gate 2 bem-sucedido, ou invalidado quando `HEAD` avança).
- Trava esquecida: quem libera é o revisor/entrega da demanda (`task-lock.{sh,ps1} release --force`).

## Descoberta proporcional

Quando o repositório de Skills estiver configurado (`- Repositório de Skills:` no `AGENTS.md`), consulte-o antes de escrever o plano (`compile-skills query`). No modo Completo quem conduz a tarefa (coordenador) nunca lê um arquivo inteiro sem justificativa no plano: cada leitura é uma linha no plano com caminho e motivo.

Pesquise primeiro (incluindo consulta ao `ai-memory` quando disponível e ao `docs/ai/project-map.md`). Reuse mapa confirmado e referências; leia apenas caminhos afetados. Verifique status/diff e preserve alterações existentes. Detectores sugerem pistas, não limitam a linguagem nem comprovam suporte automatizado. Examine código, manifests/dependências/versões, scripts, testes, CI/infraestrutura, provedores/acesso a dados e documentação. Separe repos independentes de projetos no mesmo Git root.

No repo existente, confirme o caminho de execução e produza AGENTS.md conciso, `.ai-memory.toml` configurado (quando usar `ai-memory`), mapa técnico com fontes/data e somente memória útil. Preserve regras próprias, marque hipóteses e evite preencher todos os documentos por obrigação. Num repo vazio, reúna requisitos, plataformas, contratos, armazenamento, arquitetura e estratégia de validação antes do plano de scaffolding aprovado.

Tecnologia desconhecida pede investigação adicional e procedimentos verificados. Consulte documentação oficial da versão detectada quando houver incerteza técnica ou decisão concreta; pesquisa externa é opcional, sob demanda. Recomendações atuais não autorizam modernizar legado. Não invente comando, integração, runner ou capacidade universal.

## Camada de teste e Saúde no Legado

A pirâmide mínima é unitário, integração em xUnit e e2e em Playwright. Repo que já usa NUnit ou MSTest continua com eles; xUnit é o padrão só para projeto de teste novo. Não se migra framework.

Dependências padrão no texto: Playwright, bUnit e Testcontainers. O pack não instala nenhuma delas.

- **Avaliação de Saúde de Testes no Legado (Gate 1):** Antes de propor testes em sistemas legados, o planejador/revisor e o implementador avaliam se é **saudável** testar a alteração na camada unitária ou de integração (isto é, sem exigir refatoração invasiva de código legado acoplado, Web Forms, ASP clássico ou procedures fora do escopo da demanda).
  - **Se for saudável:** Cria/executa o teste unitário e/ou de integração focado na camada correspondente.
  - **Se não for saudável no legado:** É proibido forçar refatoração estrutural arriscada apenas para viabilizar teste unitário artificial. A validação (incluindo o `R0` em bugs) sobe obrigatoriamente para o **Teste E2E Completo (Playwright)**, validando o fluxo real de ponta a ponta antes e depois da alteração.
- **R0, regressão obrigatória em bug.** O teste falha antes do fix (`R0-RED`) e passa depois (`R0-GREEN`). As duas execuções entram na evidência com comando, código de saída e contagem. O planejador opina antes. Só o aprovador humano dispensa, de forma explícita e registrada no plano com o motivo.
- **Sem teste de integração:** isso tem de ser reportado explicitamente na evidência (junto com a justificativa de saúde do legado, quando substituído por E2E completo). Não se omite a camada.
- **.NET Framework 4.8:** o harness pode compilar e subir localmente detectando MSBuild ou Developer Prompt (`where msbuild` ou `vswhere`, sem presumir que existem), IIS Express e uma cópia de execução fora do Git; apenas release/publish fica com o aprovador humano no VS 2022. Sem MSBuild detectado, o estado é `pendente` com o bloqueio exato, e o harness não instala nada.
- **SQL:** teste que toca banco só roda pelo harness de teste contra o servidor de teste confirmado no envelope (pelo nome, nunca pela credencial). Sem confirmação: `pendente`.

### Validação no Gate 1

| ID | Critério | Camada | Teste/cenário | Quem executa | Evidência esperada | Obrigatório |
|---|---|---|---|---|---|---|
| R0 | Regressão do bug | unit / integração (se saudável) ou Playwright E2E completo (legado acoplado) | teste automatizado ou E2E | Tester (harness; em 4.8 com MSBuild detectado, ou pendente se ausente) | antes falhou (`R0-RED`), depois passou (`R0-GREEN`) | sim, em bug |
| C | Critério observável | camada saudável do critério (ou E2E completo no legado) | teste aprovado | Tester (harness) | print / `.trx` | conforme o modo |
| B | Bateria completa | unit + integração (ou E2E completo quando legado sem suíte saudável) | suítes dos projetos afetados | Tester (harness) ou aprovador humano | `.trx`, prints E2E e contagem | sim, no Completo |
| T | Resumo do Trivial | manual + teste focado se houver | arquivo alterado | Implementor / Tester | resumo curto com o arquivo | sim, no Trivial |

## Implementação e validação

Execute somente o envelope aprovado. Detecte runners, ferramentas e ambiente existentes antes de usá-los; proponha preparação faltante para aprovação. Use [capabilities.md](capabilities.md) para escolher a validação aplicável. Corrija falhas e repita os cenários afetados dentro do envelope, mantendo os critérios; ampliação material precisa de decisão. Zero testes, screenshots isoladas e leitura de código não equivalem a comportamento verificado.

- **Guarda Determinística Pré-Gate 2 (`.agents/tools/verify-envelope.{ps1,sh}`):** antes de subir evidências ao Gate 2 ou executar `--commit-gate2`, valide deterministicamente que a branch não é protegida (`main`/`master`, `EF_PROTECTED_BRANCHES` e branches declaradas em `AGENTS.md`), que nenhum arquivo operacional do SpecGuard foi parar no staging do Git, que 100% dos arquivos modificados pertencem ao bloco `ef:paths` de `TASK_SPEC.md` e que `test-status.json` está aprovado para o card ativo e com `secretScan == clean`.
- **Fitness Functions Arquiteturais (Tier 2 / Opcional):** quando declaradas em `docs/ai/architecture.md` (`NetArchTest`, `dependency-cruiser`, `ArchUnit`), executam dentro do `--test-cmd` do `Tester`, devolvendo violações de fronteira/camada ao `Implementor` no loop fechado antes do Gate 2 humano.
- **Fronteira Funcional vs. Visual (UI):** quem define e programa a estrutura da tela (composição, campos, rotas, menus, binding e permissões) é o `Implementor`. Ajustes visuais (CSS, espaçamento, componentes reutilizáveis, acessibilidade) preservam rotas, contratos e o que o sistema faz ou mostra; se alterarem regra ou conteúdo, retornam ao plano/envelope.
- **Fechamento independente de Segurança e Revisão:** ao corrigir um achado de segurança ou revisão, o `Implementor` registra o ajuste como `Em verificação`, mas o fechamento definitivo exige reteste e confirmação pelo `Tester` / revisor responsável na evidência.
- **Higiene preventiva de ambiente e segredos:** confira `.gitignore` (`git check-ignore`) **antes** de criar arquivos locais de configuração (`appsettings*.json`, `.env`) ou diretórios de saída de teste (`TestResults/`, `*.trx`). Mantenha `*.example.*` sem valores reais. Exceções temporárias de desenvolvimento (ex.: relaxar validação de certificado TLS local) exigem guarda explícita de ambiente (`IsDevelopment()`), valor seguro (`false`) por padrão, registro em `docs/ai/decisions-and-pendencies.md` e teste cobrindo o comportamento fora de desenvolvimento.
- **Logs de sessão do harness e captura segura (`ef_mask` / `ef_scan`):**
  - Logs de sessão do harness são **sensíveis**. Ler qualquer arquivo que contenha segredo — mesmo um arquivo autorizado do escopo, como um script SQL consolidado — coloca o segredo no transcript da sessão.
  - Invocar a CLI do harness por meio de **wrapper ad hoc** fora de `run-implementor` / `run-tester`, ou redirecionar `1>` / `2>` diretamente para arquivo, é uma **violação documentada**. Use sempre os runners do pack (`--harness-cmd` ou perfil de harness configurado) para garantir captura mascarada em `$EF_HARNESS_LOG_DIR` (`.agent-pack/logs/<CardId>/`).
  - Logs antigos gerados por wrappers ad hoc devem ser varridos no lugar com `ef_scan` ou apagados com o ok explícito do Tech Lead. Se `ef_scan` acusar `SECRET_IN_LOG` (`exit 6`), o Gate 2 fica bloqueado (inclusive com `--allow-unvalidated`) até uma nova execução limpa de `run-tester --phase validate`.

## Evidência e entrega

Relacione cada critério aos seus cenários. Use uma tabela curta ou relatório existente com estas colunas:

| Critério | Cenário/ambiente | Esperado | Observado | Artefato | Status |
|---|---|---|---|---|---|
| Identificador e comportamento | Entrada, ação, comando e versão | Resultado mensurável | Resultado real ou motivo de não execução | Caminho/link acessível, dados mínimos redigidos | verificado / falhou / pendente / não verificado |

Mostre separadamente o que foi implementado, verificado, falhou e ficou pendente. Capture comando, código de saída, quantidade de testes/cenários quando disponível e evidência relevante. Artefatos podem ser relatórios de testes, consultas, logs, screenshots ou gravações vinculados ao comportamento. Não declare sucesso sem resultado observado nem enfraqueça critérios para concluir.

- **Trivial:** o implementador manda um resumo curto com o arquivo alterado. Não basta uma linha de conferência. Se for bug e houver suíte na camada, o R0 focado entra no resumo com as duas execuções.
- **Completo:** tabela e bateria completa (suítes existentes dos projetos afetados, e2e dos critérios de tela/legado acoplado e o R0 se for bug). A imagem é obrigatória em critério de tela, em validação E2E de legado acoplado ou em evidência de cliente, gerada pelo Playwright E2E (estado final e passo-chave; em falha, trace ou vídeo). A imagem acompanha o resultado observado e não fecha critério sozinha.
- **Sem teste de integração:** a linha correspondente fica explícita na evidência, com o motivo (ex: legado acoplado coberto por E2E completo).

Mantenha evidência transitória e estado operacional fora da memória versionada (diretório `.agent-pack/evidencias/<CardId>/` ou o workspace de planejamento quando estiver ativo, ambos ignorados no Git). Não grave credenciais, dados pessoais, payloads sensíveis, sessões ou dumps. Em `docs/ai` e no `ai-memory` registre só fatos duráveis verificados, fonte e data, sem transcrições brutas com dados sensíveis. Entregue motivação/causa, arquivos, decisões, resultados, links e limitações precisas. Documente o cenário manual pendente sem apresentá-lo como executado.

### Lições e regras

O relatório de evidência tem a seção "Lições e regras". O subagente (Implementor, Tester ou um dos tipos especializados sob demanda: analista de segurança, analista funcional, designer UX, desenvolvedor) propõe candidatos nessa seção de `EVIDENCIA.md` quando o loop fecha `PASSED`. Nada é gravado em `docs/ai/`, `ai-memory` ou `AGENTS.md` nesse momento.

O **único escritor** é `complete-task` (Tech Lead), **depois do Gate 2 e antes de `session-state close`**. Uma candidata só se torna lição durável quando o ciclo **fecha com prova**: abertura com evidência **e** prova de fechamento (correção + revalidação independente: papel diferente do autor da correção e artefato apontado, por exemplo `test-status.json` com `passed=true`). O Implementor não fecha a lição com a suíte que ele mesmo rodou. O Tester nunca é escritor. Detalhes e tabela por tipo: skill `maintain-agent-memory`.

Sem prova de fechamento, nada é gravado em `docs/ai/` nem no `ai-memory`: tentativas abertas, falhas sem correção validada, palpites e observações temporárias ficam de fora (podem permanecer só em `deadEnds` / `session-state`, que são transitórios e ignorados no Git). A deduplicação usa uma chave de idempotência (hash SHA-256 de tipo+escopo+causa normalizados): se já existir lição com a mesma chave, atualiza-se a entrada; não se duplica. Antes de gravar, o texto da lição e o destino passam por `ef_scan`; scan sujo recusa a escrita. PII e segredos são proibidos. Formato mínimo: contexto, sintoma, causa, correção, evidência (caminho ou link), data, subagente e Dedupe-Key. Destino automático: `docs/ai/` e `ai-memory` — não `AGENTS.md`.

Este filtro não substitui o Gate 1 nem o Gate 2, e não substitui o `compile-skills` (que continua só após o Gate 2, em ciclos elegíveis).

| # | Tipo | Escopo/contexto | Afirmação (1 frase) | Fonte (abertura + fechamento) | Ação proposta |
|---|---|---|---|---|---|
| 1 | regra | projeto/contexto | frase verificável | caminhos de evidência, sem conteúdo sensível | registrar via `maintain-agent-memory` só se o ciclo fechou com prova |

## Cache de Contexto, Checkpoint de Sessão e Telemetria Local (100% Gitignored)

Para eliminar perda de contexto entre conversas/subagentes, maximizar *Prompt Caching* e combater degradação de atenção (*context rot*), todo estado operacional vive estritamente em `.agent-pack/.runtime/` (ignorado no Git):

- **Checkpoint Estruturado em JSON (`.agent-pack/.runtime/session-state.json`):** gerenciado via `.agents/tools/session-state.{ps1,sh}` (`init`, `update`, `show`, `delegate`, `spend`, `close`). Registra também as aprovações `gates.gate1`/`gates.gate2` (`update --gate gate1|gate2 --approved-by "<nome>"`), a profundidade (`depth`, `maxDepth`), os tokens (`tokenBudget`, `tokensUsed`, `tokenSource`), `status` (`ACTIVE|DEPTH_EXCEEDED|BUDGET_EXCEEDED`) e `delegations[]`. Depois do Gate 2 e **antes** de `close` (que apaga o material do ciclo), o TL avalia primeiro `maintain-agent-memory` (único escritor da lição) e, quando o card declarar `- Gera Skill: sim`, a skill `compile-skills`. Registra `card`, `tier` (`0|1|2`), `branch`, `phase`, `activeRole`, `headCommit`, `attempt`, `criteria[]`, `decisionsInScope[]`, `filesTouched[]`, `nextAction` e **`deadEnds[]`** (lista de abordagens já testadas que falharam e o motivo — obrigatória antes de retentativas para impedir que uma nova sessão repita o mesmo erro). Ao rodar `close`, além de gravar a métrica em `metrics.jsonl`, o script remove os artefatos transitórios do card (`TASK_SPEC.md`, `test-status.json`, `NEXT_PROMPT.md`, `implementor-prompt-*.md`), preservando `metrics.jsonl` e `repo-map.txt`.
- **Ordem Estático-Primeiro (Prompt Caching):** toda montagem de contexto/prompt segue 3 camadas fixas — **(1) Prefixo Imutável** (contrato/papel fixos, sem data, card ou status dinâmico no topo), **(2) Contexto Semi-Estável do Projeto** (`AGENTS.md` + `docs/ai/*` relevantes em ordem determinística) e **(3) Sufixo Dinâmico** (`session-state.json`, `TASK_SPEC.md`, diff e resumo do erro atual).
- **Compaction de Logs nos Handoffs:** nunca cole saídas brutas extensas de build ou testes em `NEXT_PROMPT.md` ou respostas de subagentes. Passe apenas as **20–40 linhas do erro raiz** + o caminho do log mascarado em `.agent-pack/evidencias/` ou `.agent-pack/logs/`.
- **Telemetria Local Enxuta (`.agent-pack/.runtime/metrics.jsonl`):** ao encerrar um card (`complete-task` / `session-state close`), grava 1 linha JSON append-only com `max_depth_reached`, `tokens_total`, `breaker` (`none|DEPTH_EXCEEDED|BUDGET_EXCEEDED`), `date`, `card`, `tier`, `harness_attempts`, `envelope_violations`, `blocked_decisions`, `dead_ends_count` e `rework_post_gate2`, alimentando melhoria contínua e `anti-patterns.md` com dados reais (sem servidor externo).

## Memória Persistente (`ai-memory` + `docs/ai` local) e Isolamento entre Papéis

O SpecGuard 6 utiliza o **`ai-memory` (`akitaonrails/ai-memory`)** quando disponível no ambiente, em conjunto com a documentação local em `docs/ai/` e os artefatos de handoff (`TASK_SPEC.md`, `Planejamento/DEMANDAS.md`, `EVIDENCIA.md`).

- **Isolamento de Memória entre Bots e Harness:** Agentes externos (como bots de planejamento ou de revisão que rodam fora do harness) podem não compartilhar a mesma instância MCP do `ai-memory` do harness de execução. Por isso, toda passagem de bastão entre papéis deve ser explícita e autossuficiente via arquivos locais (`TASK_SPEC.md`, `EVIDENCIA.md`, `test-status.json`, `Planejamento/DEMANDAS.md` e `AGENTS.md`), garantindo que cada agente tenha sua função estritamente separada sem depender de estado implícito.
- **Namespacing Multi-Repo (`.ai-memory.toml`):** Quando o `ai-memory` é utilizado, define-se `workspace = "<slug-do-projeto>"` e `project = "<slug-do-repositorio>"`.
- **Filtro de evidência (desperdício mínimo):** o único escritor é `complete-task` depois do Gate 2. Só se grava lição na memória do repositório (`docs/ai/` e `ai-memory`, não `AGENTS.md`) quando o ciclo do subagente fecha com prova (abertura + revalidação independente, para todos os tipos: Implementor, Tester, analista de segurança, analista funcional, designer UX, desenvolvedor). Sem prova de fechamento, não gravar. Deduplicar pela chave de idempotência (tipo+escopo+causa). Antes de gravar, rodar `ef_scan`. Detalhes na skill `maintain-agent-memory`.
- **Segurança e Privacidade (LGPD):** Dado de cliente só entra se for estritamente útil para teste, e no máximo o username. CPF, CNPJ, e-mail pessoal, telefone, dado bancário, credenciais, tokens, connection strings e segredos nunca entram no `ai-memory` nem em `docs/ai`.

## Gate de 100%

Antes da entrega, todo critério de aceitação da tabela de evidência tem resultado observado: `verificado`, `falhou` ou `pendente`, cada um com motivo. Isto **não** é cobertura de código: cobertura mostra apenas que um teste tocou uma linha, não que o comportamento está correto.

## Workspace de planejamento (opcional)

Convenção por projeto, fora do git, declarada em AGENTS.md (Convenções do projeto). Inclui o controle de fila `Planejamento/DEMANDAS.md`. Veja [planning-workspace.md](planning-workspace.md).

## Pacote SQL de release (opcional)

Governança de scripts SQL Server por card (`AB-<ID>`) e consolidação por Tag de Release (`vX.Y.Z`) + geração de OS para Infra, declarada em AGENTS.md (Convenções do projeto). Veja [sql-release-package.md](sql-release-package.md).
