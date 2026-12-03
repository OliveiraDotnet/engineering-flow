# TASK_SPEC — AB-100 (fixture sintética)

## Objetivo

- Corrigir o arredondamento do cálculo de desconto da entidade fictícia Pedido.
- Garantir o resultado esperado para valores limite em testes de unidade.

## Critérios de aceite

- C1: desconto de 10% sobre 100,00 retorna 90,00.
- C2: valor zero retorna zero sem exceção.

<!-- ef:paths:begin -->
- value.txt
<!-- ef:paths:end -->
