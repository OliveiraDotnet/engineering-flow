# Evidencia de Testes — Card AB-100 (fixture: ciclo aberto)

| Critério | Cenário | Esperado | Observado | Artefato | Status |
|---|---|---|---|---|---|
| C1 | Desconto de 10% sobre 100,00 | 90,00 | 91,00 | test-output.log | falhou |

<!-- runner:begin -->
- **Fase:** validate
- **Status Final:** REPROVADO (RED)
<!-- runner:end -->

### Lições e regras

| # | Tipo | Escopo/contexto | Afirmação (1 frase) | Fonte (abertura + fechamento) | Ação proposta |
|---|---|---|---|---|---|
| 1 | defeito | AB-100 desconto | off-by-one na borda do desconto | abertura: test-output.log (teste vermelho); fechamento: ausente | não gravar — falta prova de fechamento |
