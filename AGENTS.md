# Guia de implementação do Magic Square Waves

Aplicável ao repositório inteiro. Antes de editar, leia a seção do [SDD](SDD_Player_VGM.md) correspondente ao pedido e localize o teste que exercita o fluxo. Consulte os comandos em [Comandos e critério de aceite](SDD_Player_VGM.md#comandos-e-critério-de-aceite).

### Fronteiras de decisão

- Altere a camada dona da regra. App compõe dependências, Pages apresenta estado e navegação, Domains coordena operações da funcionalidade e Shared oferece componentes e estilos reutilizáveis. Views encaminham intenções ao modelo. Parsing de HTML, acesso ao disco e seleção de decodificador pertencem aos respectivos serviços de PlayerKit.
- Se a solução exigir mudar a arquitetura, um contrato entre camadas, a identidade de álbuns instalados, limites de importação ou o comportamento de reprodução, apresente o impacto, as alternativas e os casos de regressão ao responsável. Aguarde a decisão sobre essa mudança, salvo quando ela já estiver explicitamente aprovada.
- Preserve IDs de álbuns, faixas e ocorrências de playlist, referências de capas e associações salvas. O projeto veda regras específicas para um título de teste, credenciais no repositório e atalhos que contornem validação de arquivos, espaço disponível ou limites de extração.

### Quando o pedido envolve catálogo

1. Identifique o tipo de mudança. Para habilitação, consulte `PlayerKit/Sources/PlayerCatalog/Resources/CatalogConsoles.json` e seu schema. Para correção de índice, busca, paginação, metadados ou URL de uma fonte, edite o adaptador dessa fonte e seus testes. Reutilize a normalização de consulta disponível quando aplicável.
2. Para outra fonte, implemente `CatalogProvider`, retorne páginas e álbuns normalizados e injete o adaptador no ponto de composição. Declare equivalências verificadas por chave estável, inclusive para a coleção embarcada. Um título parecido, por si só, não estabelece equivalência.
3. Deixe download, retomada, progresso, restauração e consulta de disponibilidade no fluxo existente de `CatalogClient` e armazenamento. Uma troca de provedor deve funcionar com as mesmas telas. Mudanças no catálogo de capas ou nas fontes de nomes de faixa seguem os contratos próprios desses serviços.
4. Reproduza o padrão com uma fixture local e verifique o caso real separadamente. Por exemplo, para um resultado ausente por grafia, teste também outro título com a mesma característica e uma variante que deve ser rejeitada.

### Como incluir um console

1. Confira os formatos reais, subfaixas, arquivos auxiliares e marcadores de loop de uma amostra representativa. Verifique se um motor existente já lê esses dados. Para um novo motor, documente origem, versão, licença e validação da entrada.
2. Confira `ConsolePresentation` e `PlayableFormat` em PlayerDomain. Registre apenas as capacidades novas. Para catálogo, confira `CatalogConsole`, consoles aceitos pelo adaptador, mapeamento do índice, configuração e schema. Exibição, suporte do provedor e capacidade de importação são decisões independentes.
3. Reutilize a política de transferência adequada dentro dos limites aprovados. Se o formato for novo, integre a leitura em MediaDecoder e a validação em PlayerStorage onde necessário. Atualize tipos do seletor de Arquivos e declarações do app somente se houver importação avulsa. Isole dependências nativas no target correspondente.
4. Entregue metadados, duração e capacidade de loop pelo contrato existente. O transporte central aplica as preferências em álbuns e playlists. Evite condicionais por console nas Views ou filas paralelas no player.
5. Verifique catálogo → importação → biblioteca → reprodução após reabrir. Cubra entrada válida e inválida, seleção e troca de motor, loop ligado e desligado, fim natural com avanço ligado e desligado e avanço manual em álbum e playlist. Para formatos exclusivamente finitos, valide esse limite com uma amostra e documente-o.

### Testes e acessibilidade antes da entrega

- Para cada mudança de código, compile o app para iOS e execute testes determinísticos da regra afetada. Use Swift Testing em `PlayerKit/Tests/PlayerKitTests`, com entrada mínima, ação pelo contrato usado em produção e assertiva sobre o resultado observável. Cubra o caminho normal e a regressão. Use armazenamento temporário isolado e fixtures sintéticas ou versionadas. A suíte padrão deve funcionar offline.
- Ao alterar o motor PlayerKit, rode a suíte completa durante a implementação. Para as demais mudanças, rode os testes pertinentes durante o trabalho e a suíte completa antes de abrir o PR. Comando da raiz: `swift test --package-path PlayerKit --enable-code-coverage`. Para parsing, formatos ou código nativo, siga também a validação com Address Sanitizer do SDD.
- Para interface, use componentes compartilhados, tokens de fonte e cor e controles nativos. Use papéis semânticos, cabeçalhos e rótulos que expressem a ação disponível. Uma linha com uma ação recebe um foco que abrange toda a área tocável. Ações independentes continuam acessíveis separadamente. Oculte decoração da leitura e forneça indicação de estado além da cor.
- Execute os cenários de UI em simulador novo e limpo. Confira com VoiceOver a ordem e a área de foco, a ação, o estado e o retorno de foco após navegação ou modal. Verifique texto ampliado com Dynamic Type e Reduzir Movimento para animações. Use identificadores estáveis nos testes XCTest. Registre ambiente, comandos, resultados e qualquer validação pendente em iPhone físico.
