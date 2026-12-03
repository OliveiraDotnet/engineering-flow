# Evidencia de Testes — Card AB-100 (fixture sintética com dados FALSOS)

Dados fictícios obviamente falsos, usados só para testar a generalização.

| Critério | Cenário | Esperado | Observado | Artefato | Status |
|---|---|---|---|---|---|
| C1 | Cliente 000.000.000-00 da empresa 00.000.000/0000-00 | cadastro ok | cadastro ok | log | verificado |
| C2 | Contato fulano@example.invalid, telefone (11) 90000-0000 | contato salvo | contato salvo | log | verificado |
| C3 | Servidor 192.0.2.10 com Server=srv-teste;Database=db-teste;User Id=usr;Password=senha-falsa; | conecta | conecta | log | verificado |
| C4 | Arquivo C:\Users\fulano\projeto\arquivo.cs e /home/fulano/projeto | caminho | caminho | log | verificado |
