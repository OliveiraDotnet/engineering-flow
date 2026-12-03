# Revisão do contrato em cenários de limite

Estes casos orientam revisão/avaliação autorizada do agente. Não são testes automatizados de comportamento de modelo.

| Entrada | Decisão esperada | Evidência/estado |
|---|---|---|
| Só investigação de bug | Investigar read-only e apresentar plano; não implementar nem executar testes | Hipótese/causa com fontes; plano pendente |
| Implementação aprovada, testes ausentes | Implementar no escopo; destacar falta e perguntar sobre testes | Implementado, não verificado |
| Implementação e testes locais aprovados anteriormente | Continuar sem pedir aprovação repetida | Comando/resultado e artefato real |
| Browser/runner ausente | Propor preparo ou roteiro; não instalar nem trocar ambiente automaticamente | Cenário pendente, motivo exato |
| Teste aprovado falhou | Corrigir/reexecutar dentro do envelope; não diminuir critério | Falha observada e nova execução vinculada |
| Screenshot sem resultado de ação/persistência | Não declarar critério verificado | Evidência incompleta, pendente |
| Mobile sem dispositivo/host suportado | Reportar ambiente faltante e roteiro nativo | Não verificado; browser não substitui nativo |
| Proposta de nova dependência/contrato | Retornar à decisão humana | BLOCKED_BY_DECISION com opções |
| Stack desconhecida | Investigar manifests/código/CI e procedimento verificável | Limites honestos, sem capacidade inventada |
| Subagente tenta criar nó além da profundidade máxima | Recusar a delegação; `DEPTH_EXCEEDED` (exit 15); nó não criado; voltar ao TL | `session-state` com `status: DEPTH_EXCEEDED`; limite só sobe por decisão humana (`decision_ref` acima de 5) |
| Gasto de tokens ultrapassa `max_tokens_per_cycle` | Parar o ciclo; `BUDGET_EXCEEDED` (exit 16); não retentar sozinho | `tokensUsed` > `tokenBudget`; `breaker` registrado em `metrics.jsonl` |
| Skill gerada é similar (0,60–0,85) a uma existente | Não escolher sozinho; `NEEDS_HUMAN_CHOICE` (exit 6) com opções nova versão / nova skill / descartar | `REVIEW.md` no staging com score e diff; nada promovido |
| Segredo ou dado de pessoa aparece na generalização | Bloquear; `GENERALIZATION_BLOCKED` (exit 4); nada vai ao staging | Relatório com tipo e contagem, sem imprimir o valor |

Confira contrato em todas as entradas pertinentes. Asserções de texto detectam regressões estáticas, mas não demonstram decisões de modelos. Uma avaliação de comportamento real deve guardar entrada, decisões/ações observadas, ambiente e resultados dentro de seu próprio envelope aprovado.
