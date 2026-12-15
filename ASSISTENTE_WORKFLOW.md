# Hierarquia de Agentes e Operação — diretriz SpecGuard 6

Fora do pack: não consta em `pack-manifest.txt` e não é copiado pelo instalador. Camada operacional sobre o SpecGuard 6; o contrato canônico está em [workflow.md](repo-template/docs/engineering-flow/workflow.md) e a diretriz de entrega detalhada está em [DIRETRIZ-entrega-pelo-bot-de-projeto.md](diretrizes/DIRETRIZ-entrega-pelo-bot-de-projeto.md). Complementa [ASSISTENTE_OPCIONAL.md](ASSISTENTE_OPCIONAL.md).

## Papéis e Hierarquia Agnóstica

Os papéis são os do [workflow.md](repo-template/docs/engineering-flow/workflow.md) (seção Papéis). O SpecGuard 6 é 100% genérico: pode ser operado por **um único harness acumulando papéis** ou por **uma hierarquia de bots construída de baixo para cima**:

1. **Aprovador humano:** autoridade decisória única (`sole decision authority`). Decide Gate 1 (plano/envelope), Gate 2 (commit e push) e subida para produção (`main`/`master`).
2. **Planejador / Engenheiro-Chefe:** está acima dos revisores de repositório. Recebe demandas brutas (chamadas, e-mails ou cards), garante que toda demanda receba um Card (`AB-<ID>`), fecha o plano técnico (Gate 1) com o aprovador humano e delega a execução ou a instalação do SpecGuard para o revisor/entrega responsável pelo repositório.
3. **Revisor/entrega (Tech Lead de Repositório, um por projeto/repositório):** responde ao aprovador humano e ao planejador. Instala o SpecGuard 6 conforme o modo de versionamento aprovado, mantém o quadro vivo `Planejamento/DEMANDAS.md`, cria o LOCK (`.agent-pack/.runtime/task.lock` via `.agents/tools/task-lock.{sh,ps1} acquire`), cria a branch por card (`feat/AB-<ID>-<slug>` ou `fix/AB-<ID>-<slug>` a partir da `main`/`master`), gera o `TASK_SPEC.md` (com o bloco `ef:paths`) e entrega ao harness (só o harness — `Implementor` ou `Tester` — executa `supervise-harness`, `run-implementor`, `run-tester` e `--commit-gate2`). O revisor/entrega revisa o diff e a evidência, confere o commit pós-Gate 2 realizado pelo `Implementor`, faz push e merge na homologação (mantendo a branch do card viva) e, após o ok explícito do aprovador humano, promove a branch do card para a `main`/`master`, gera a Tag `vX.Y.Z`, consolida o pacote SQL daquela Tag, gera a `OS-INFRA-vX.Y.Z.md` e exclui a branch do card.
4. **Implementor (Harness de Código):** atua na base da pirâmide sobre o código-fonte. Executa o `TASK_SPEC.md` na branch do card, corrige falhas apontadas pelo `Tester`, nunca faz push e é o **único** que executa `git commit` após o Gate 2 (`--commit-gate2`, expirando o `task.lock`).
5. **Tester (Harness de QA / Validação):** atua ao lado do `Implementor`. Nunca altera código de negócio; executa `R0-RED` (falha antes do fix em bugs), `R0-GREEN` (passa depois do fix) e `FULL`, gravando `.agent-pack/evidencias/<CardId>/EVIDENCIA.md` e `.agent-pack/.runtime/test-status.json`.
6. **Publicador / Validador opcional:** audita branches/releases ou atua quando acionado explicitamente pelo aprovador humano.

## Construção Bottom-Up e Isolamento de Memória / CLI

Quando o usuário opta por automatizar a hierarquia com bots dedicados:
- **Ordem de construção (de baixo para cima):** constrói-se e valida-se primeiro a camada de harness (`Tester` e `Implementor` via `harness-cycle`), depois o `Revisor/Entrega (Bot de Repositório)` e por último o `Planejador / Engenheiro-Chefe`.
- **Isolamento de Memória:** bots externos não compartilham necessariamente a memória MCP (`ai-memory`) interna do harness. Por isso, cada agente tem escopo estrito e se comunica por contratos em arquivo (`AGENTS.md`, `Planejamento/DEMANDAS.md`, `TASK_SPEC.md`, `test-status.json` e `EVIDENCIA.md`), evitando confusão de estado.
- **Comunicação CLI Fluida com o Harness:** apenas o harness (`Implementor` / `Tester`, ou o harness standalone acumulando papéis) executa os runners (`run-implementor`, `run-tester`, `supervise-harness` e `--commit-gate2`), utilizando execução não-interativa/headless com permissões de escopo explícitas e captura mascarada de logs, evitando bloqueios de terminal ("aguardando confirmação") durante o loop fechado. O revisor/entrega não executa runners.

## Instalação e atualização do SpecGuard 6 nos repositórios

Para colocar qualquer repositório no padrão SpecGuard 6 sem gerar ruído no Git da equipe:

1. Executar o instalador (`scripts/install-agent-pack.sh <repo> --profile ...` ou `.ps1`, opcionalmente com `--harness <nome>` / `--skills-dir <dir>` para espelhar as skills no diretório nativo do harness; sem `--force`, divergências geram sidecars `*.agent-pack.new` para revisão; com `--force`, faz merge por blocos `ef:managed` no `AGENTS.md` e atualiza arquivos `managed` preservando `docs/ai/*`). Antes de instalar ou atualizar, pergunte se o usuário deseja versionar o pack (`versioned`) ou manter apenas a referência em `AGENTS.md` (`local`) quando ele ainda não tiver escolhido. Passe a resposta por `-PackMode` ou `--pack-mode`.
2. Configurar `.ai-memory.toml` local quando o `ai-memory` for usado no ambiente (`workspace = "<slug-do-projeto>"`, `project = "<slug-do-repo>"`).
3. Executar `$bootstrap-repo` (se `AGENTS.md` ainda tiver `[UNVERIFIED]`) e preencher as Convenções do Projeto em `AGENTS.md`.
4. Inicializar `Planejamento/DEMANDAS.md` e `Planejamento/scripts/{PendentesProducao,Releases,Aplicados}`.

## Regras operacionais

- **Triagem obrigatória por Card:** nenhuma demanda entra em desenvolvimento sem número de Card (`AB-<ID>`) registrado em `Planejamento/DEMANDAS.md`.
- **LOCK:** quem abre a tarefa (ex.: o revisor/entrega ou o operador standalone) confere se já existe `.agent-pack/.runtime/task.lock` e cria o lock executando `.agents/tools/task-lock.{sh,ps1} acquire`. O runner `run-implementor` não cria nem valida o lock e apenas o remove após um commit do Gate 2 bem-sucedido. Conteúdo: harness, tarefa (card), branch, responsável e data/hora. O LOCK expira no commit do Gate 2 (ou quando `HEAD` avança). Trava esquecida: o revisor da demanda libera. O arquivo não é versionado.
- **Concorrência:** no máximo 2 tarefas simultâneas em desenvolvimento, sempre em projetos diferentes.
- **Commit:** só o `Implementor`, com o ok explícito do aprovador humano depois das evidências (Gate 2).
- **Branches, Homologação e Produção:** toda branch de card nasce da `main`/`master`, sofre merge na homologação sem ser excluída e só vai para a `main`/`master` (com fechamento de Tag `vX.Y.Z`, consolidação de SQL da Tag, geração da `OS-INFRA-vX.Y.Z.md` e exclusão da branch do card) mediante ok explícito do aprovador humano após validação de homologação. Nunca commit ou push direto na `main`/`master`, nunca force push.
- **Voz:** o agente planejador nunca fala externamente em nome do usuário, exceto preparando rascunhos.
- **Provider configurável:** GitHub e Azure DevOps suportados conforme o repositório.

## Briefing diário do Planejador (opcional)

Não obriga ninguém a usar nem a criar rotina.

- Conduzido pelo planejador junto aos revisores de projeto.
- Inspeciona `Planejamento/DEMANDAS.md` de cada projeto e verifica:
  1. O que está em `EM_DEV`, riscos e bloqueios;
  2. Quais cards estão parados em `EM_HOMOLOGACAO` há mais tempo;
  3. Quais cards já estão em `APROVADA_PROD` aguardando fechamento de Tag e abertura de OS na Infra.
- O resumo consolidado vai para o aprovador humano.

## Quando volta ao aprovador humano

Somente em:

1. Gate 1 (aprovação do plano/envelope), Gate 2 (commit após evidência de 100%) e autorização de subida para Produção;
2. mudança material de escopo (`BLOCKED_BY_DECISION`);
3. orçamento de fase ou limite de 3 tentativas do loop `Implementor` ↔ `Tester` excedido (`UNABLE_TO_VALIDATE`);
4. divergência de escopo, contrato, dados ou segurança.

Não interrompe pelo óbvio.
