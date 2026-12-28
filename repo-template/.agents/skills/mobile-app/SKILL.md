---
name: mobile-app
description: Plan, implement and validate native, hybrid or cross-platform mobile apps using detected platform tooling and authorized devices.
---

# mobile-app

Leia o contrato comum em docs/engineering-flow/workflow.md do repositório quando aplicável. Plano, aprovação humana, testes aprovados e evidência são requisitos do fluxo; autorização existente persiste. Em modo independente o agente ativo entrega; não há delegação automática.

Identifique app novo/existente, plataformas, framework/SDK/versões, toolchain, testes/harness, CI, emuladores/simuladores/dispositivos e acesso autorizado. Preserve arquitetura e contratos existentes. Apps novos seguem new-project; não presuma Flutter, MAUI ou framework obrigatório. Quando a tarefa cria uma tela nova, ou uma tela sem equivalente claro, num repositório que já tem interface (tela nova em app existente), procure o padrão visual existente nesta ordem: (1) o padrão visual documentado do projeto, se houver; (2) o layout, master page, tema, CSS compartilhado e componentes já usados; (3) a tela existente mais parecida. Se achar um padrão, registre no plano qual tela ou arquivo serviu de referência e copie estrutura, espaçamento, componentes e estados dessa referência. Se não achar, não desenhe no chute: peça ao humano uma tela de referência e espere essa indicação antes de implementar. Só se o humano disser que não há referência, use um mínimo neutro e deixe isso explícito no plano para aprovação; não adote Apple, Material, Fluent ou Carbon como visual do sistema. O padrão encontrado no próprio sistema sempre prevalece sobre qualquer guia externo. Um ajuste visual não deve mudar rota, binding, regra ou conteúdo.

Plano inclui critérios de UI e lógica, navegação, ciclo de vida, permissões, armazenamento/offline e bridges nativas quando afetados; selecione apenas cenários pertinentes. Verifique ferramentas antes do uso; instalação, download de imagens/SDK ou novo acesso requer inclusão aprovada.

Após aprovação implemente e execute unitários/integração/UI apropriados no ambiente autorizado. Declare plataforma/versão/dispositivo, entrada/ação, esperado/observado e artefato. UI web híbrida não comprova a parte nativa. Sem ambiente suportado, entregue como não verificado com roteiro e preparo faltante; não substitua execução nativa por screenshots de navegador. Corrija falhas e repita no envelope aprovado.
