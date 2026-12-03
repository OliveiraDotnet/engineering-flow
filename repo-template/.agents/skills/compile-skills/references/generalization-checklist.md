# Checklist de generalização

A varredura determinística (`generalize-skill`) troca por placeholder e conta por categoria, sem imprimir valores:

| Categoria | Placeholder |
|---|---|
| CPF / CNPJ | `<CPF>` / `<CNPJ>` |
| E-mail, telefone | `<EMAIL>`, `<TELEFONE>` |
| IP, host, servidor | `<HOST>` |
| Connection string | `<CONNECTION_STRING>` |
| Tokens e chaves | `<TOKEN>`, `<SEGREDO>` |
| Caminho de máquina | `<CAMINHO>` |
| `AB-<número>` | `AB-<ID>` |
| Nomes da denylist externa (`EF_SKILLS_DENYLIST_FILE`, fora do repositório) | `<Cliente>` |

Revisão manual adicional: exemplos concretos viram `<Entidade>`, `<Tabela>`, `<Cliente>` mantendo a forma do procedimento. Resíduo > 0 bloqueia (`GENERALIZATION_BLOCKED`, exit 4).
