# SDD v0.5 — Magic Square Waves

## Como trabalhar neste projeto

Este é o guia de implementação do player. Leia a seção do fluxo que vai mudar e abra os arquivos indicados antes de editar. Use os testes existentes para identificar a entrada do fluxo e o resultado que ele precisa preservar.

1. Escolha uma entrega com um caminho verificável de ponta a ponta. Para mídia, confirme entrada, validação, armazenamento, reabertura e reprodução.
2. Edite a camada que possui a regra. Consulte o mapa de módulos e reutilize a operação existente quando a mesma regra servir a mais de uma entrada.
3. Preserve o comportamento de bibliotecas já instaladas. Para mudar um registro persistido, planeje e teste a migração na mesma entrega.
4. Ao concluir, registre comandos, ambiente, amostras, resultados e verificações pendentes. Se uma dependência ou o ambiente bloquear uma verificação, avance no trabalho independente e registre o ponto exato do bloqueio.

| Mudança | Primeiro lugar a consultar |
| --- | --- |
| Interface, navegação e acessibilidade | [Padrões de interface](#padrões-de-interface) |
| Aceitar outro tipo de arquivo ou mudar a Biblioteca | [Importação e persistência](#importação-e-persistência) |
| Leitura do Zophar ou download | [Catálogo](#catálogo) |
| Busca, sugestões ou atualização de capas | [Capas do SteamGridDB](#capas-do-steamgriddb) |
| Decodificação, loop ou troca de faixa | [Áudio e decodificação](#áudio-e-decodificação) |
| Incluir um console ou motor | [Guia para novos formatos](#guia-para-novos-formatos) |
| Preparar amostras e validar uma entrega | [Testes e arquivos de referência](#testes-e-arquivos-de-referência) |
| Integrar uma mudança na `main` | [Validação de pull requests](#validação-de-pull-requests) |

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

## Produto e estado atual

App pessoal nativo para iPhone, com interface em português e reprodução pela Biblioteca offline. O mínimo é **iOS 26.0**. O iPhone de referência informado usa **iOS 27.2**. A ferramenta usada nos builds e testes registrados é **Xcode 27.2**. O escopo atual de uso é local, sem publicação na App Store. MP3, AAC e ROMs completas ficam fora do escopo.

| Área | Estado atual |
| --- | --- |
| Biblioteca | Importa SPC, AST, PSF e 2SF autônomos e pacotes ZIP e 7z pelo app Arquivos. Organiza por jogo e coleção, exibe metadados e permite remover faixas ou álbuns. |
| Catálogo | O Zophar fornece listas paginadas por console, busca global, detalhes e pacotes originais para SNES, NES, Nintendo Wii, PlayStation e Nintendo DS. |
| Configurações | Integração opcional com o SteamGridDB para buscar e baixar capas. A aba Playlists oferece listas manuais e rascunhos com o modelo local da Apple. |
| Reprodução | Em primeiro e segundo plano, com miniplayer, Agora Reproduzindo, tela bloqueada e Central de Controle. Troca de faixa manual e modo aleatório. |
| Formatos adicionais | VGM/VGZ de Sega e USF/miniUSF de Nintendo 64 seguem como extensões. É possível habilitar a listagem desses consoles no JSON enquanto a importação estiver indisponível. |

Se houver SPCs no bundle em [Super Mario World (EMU)](<Super Mario World (EMU)>), a primeira abertura importa essa coleção uma vez. Com a amostra local completa de 66 faixas, **Overworld** fica pré-selecionada sem iniciar o áudio ou mostrar o miniplayer. Um clone do repositório inclui apenas o diretório reservado e inicia com a biblioteca vazia.

## Arquitetura

O repositório tem um app SwiftUI no Xcode e um pacote Swift local. O app usa Swift 6. O manifesto de `PlayerKit` usa Swift Tools 6.2, C++17 e plataformas iOS 26 e macOS 26. macOS é usado para testar o pacote. A composição cria uma única instância de `LibraryStore`, compartilhada pela Biblioteca, pelo resolvedor de mídia e pela fachada do Catálogo. A composição escolhe os provedores, conecta eventos de importação e remoção e injeta as preferências de reprodução. [Projeto Xcode](<Magic Square Waves.xcodeproj/project.pbxproj>) · [Manifesto](PlayerKit/Package.swift) · [Composição](MagicSquareWaves/App/MyApp.swift)

| Camada | Responsabilidade e dependências atuais |
| --- | --- |
| App SwiftUI | `ContentView` organiza abas e fluxos. `LibraryViewModel` publica a coleção, coordena importação e remoção e atualiza as capas. `PlayerViewModel` possui a fila e o transporte e reconcilia a seleção quando muda a biblioteca. `LibraryArtworkModel` gerencia capas, e `SystemMediaControls` conecta o transporte à tela bloqueada e à Central de Controle. As telas do Catálogo renderizam o estado de `CatalogBrowseModel` e `CatalogAlbumModel`, ambos `@MainActor @Observable`. |
| `PlayerDomain` | Tipos de valor `Track`, `ImportReport` e `AlbumMetadata`, em Swift puro. [Domínio](PlayerKit/Sources/PlayerDomain/Track.swift) |
| `PlayerStorage` | O actor `LibraryStore` serializa acesso a disco e SwiftData, staging, importação, deduplicação e migração. Usa `PlayerDomain`, `MediaDecoder` e `CMiniz`. [Biblioteca](PlayerKit/Sources/PlayerStorage/LibraryStore.swift) |
| `SPCDecoder` | Adaptador Swift que valida SPC, NSF e NSFE, possui a instância de `CGME` e gera PCM. O nome do alvo é histórico. [Decodificador](PlayerKit/Sources/SPCDecoder/SPCDecoder.swift) |
| `MediaDecoder` | Abre a mídia pelo formato e expõe PCM estéreo, taxa de amostragem, metadados e fim. Usa `SPCDecoder` para GME, `CBRSTM` para DSP ADPCM Wii `NintendoAST` para AST PCM16 do Wii e `PortableSoundDecoder` para PSF e 2SF. [Seleção do motor](PlayerKit/Sources/MediaDecoder/MediaDecoder.swift) |
| `PlayerAudio` | O actor `AudioPlayback` possui a instância do decodificador em uso, o `AVAudioEngine` e seus buffers. Depende de `MediaDecoder`. [Áudio](PlayerKit/Sources/PlayerAudio/AudioPlayback.swift) |
| `PlayerCatalog` | `CatalogClient` expõe dados normalizados e estado de download via `CatalogProvider`, `CatalogTransfer` e `CatalogLibrary`. `ZopharSource` implementa o provedor configurado. `SteamGridDB` implementa `ArtworkProvider`, e `ArtworkMatch` classifica os candidatos normalizados. [Fachada](PlayerKit/Sources/PlayerCatalog/CatalogClient.swift) · [Modelos de apresentação](PlayerKit/Sources/PlayerCatalog/CatalogViewModels.swift) · [Capas](PlayerKit/Sources/PlayerCatalog/SteamGridDB.swift) |
| `TrackMetadata` | Associa títulos usando dados internos e referências normalizadas. Depende de `PlayerDomain`. `TrackTitleCatalog` adapta as fontes de referência e a composição injeta o resolvedor na Biblioteca e no Catálogo. [Motor](PlayerKit/Sources/TrackMetadata/TrackTitleNormalizer.swift) · [Adaptador](PlayerKit/Sources/PlayerCatalog/TrackTitleCatalog.swift) |
| C e C++ locais | `CGME` contém o subconjunto do Game Music Emu para SPC, NSF e NSFE. `CMiniz` lê ZIP e `CSevenZip` adapta o decodificador em domínio público do LZMA SDK 26.06 para 7z. `CBRSTM` adapta a reconstrução DSP ADPCM do vgmstream r2168 sob sua licença permissiva. `CPlayStationAudio` e `CNintendoDSAudio` adaptam os motores nativos para PSF e 2SF. Cada alvo expõe seu próprio header. [Alvos e dependências](PlayerKit/Package.swift) |

### Onde colocar cada arquivo do app

| Diretório em `MagicSquareWaves/` | Responsabilidade |
| --- | --- |
| `App/` | Composição e ciclo de vida. Crie os serviços usados por várias abas uma vez e injete suas dependências. |
| `Pages/<seção>/` | Telas que o usuário pode abrir. Componha as views e conecte as ações ao modelo. Em `Controllers/`, mantenha coordenação de navegação quando uma pilha também controla o ciclo de vida de um detalhe. Veja o controlador do Catálogo. |
| `Domains/<seção>/` | Componentes específicos em `Views/`, estado e intenções em `ViewModels/`, valores em `Models/` e operações em `Services/`, conforme a necessidade. A Biblioteca possui a linha numerada de faixa e a busca de capas. Playlists possui o editor de rascunho, a pesquisa e a revisão. |
| `Shared/Components/` | Controles usados por várias telas. Álbum e playlist compartilham grade, cartão, cabeçalho, rótulo de faixa, botão aleatório e ação destrutiva. Use `LoadingIndicator` para espera indeterminada e `ProgressIndicator` quando a fração é conhecida. |
| `Shared/DesignSystem/` | `AppFont` mapeia papéis visuais para fontes nativas. `AppColor` centraliza acento, contraste, texto e superfícies. Os componentes consomem esses valores e conservam a semântica dos controles nativos. |
| `Shared/Services/` | Integrações de sistema usadas entre seções, incluindo Chaves e MediaPlayer. Os motores, armazenamento e provedores de rede continuam isolados em seus módulos SwiftPM. |

A distribuição de pastas é uma convenção deste projeto. Aplique Observation para modelos de apresentação e mantenha estado transitório da interface no ancestral comum que o possui. Passe valores ou ações aos componentes compartilhados. O Catálogo preserva sua pilha e o modelo do álbum ao trocar de aba. [Estado de interface no SwiftUI](https://developer.apple.com/documentation/swiftui/managing-user-interface-state/) · [Dados observáveis no SwiftUI](https://developer.apple.com/documentation/swiftui/managing-model-data-in-your-app/) · [Controlador de navegação](MagicSquareWaves/Pages/Catalog/Controllers/CatalogNavigationController.swift)

### Padrões de código e fronteiras

- **Interface.** Views compõem layout, navegação, acessibilidade e intenções. Converta eventos dos serviços em estado observável no `MainActor`. Reutilize os tipos de valor entre camadas.
- **Dados e rede.** Centralize cada regra de mídia no pacote. Use o actor de armazenamento para ler ou gravar a Biblioteca. Mantenha HTTP, parsing e redirecionamentos no módulo do provedor. A interface recebe modelos tipados e os comandos de transferência `download`, `resume` e `state(for:)`.
- **Tipos e `switch`.** Normalize extensão e conteúdo na borda. Para casos internos tipados de formato, estado e capacidade, enumere os casos no `switch` para o compilador apontar o que falta ao adicionar um caso. O `default` ao receber uma extensão externa representa entrada desconhecida ou indisponível. A resolução de motor pertence à camada de decodificação e deve servir tanto à importação quanto ao player.
- **Concorrência.** Mantenha um dono por objeto nativo e por operação de persistência. Separe erros de cancelamento e descarte callbacks obsoletos comparando o token ou a geração. Mantenha `Sendable` nas fronteiras. Pontes com `@unchecked Sendable` precisam de isolamento verificável, como o mutex do estado no delegado de download.
- **Previsibilidade.** Use nomes descritivos, funções com responsabilidade clara e erros tipados com mensagens correspondentes na interface. Trate entradas externas inválidas como erros recuperáveis. Preserve o estilo Swift dos arquivos tocados e explique em comentário os motivos de restrições de concorrência, formato ou compatibilidade.
- **Dependências.** Fixe versão ou commit, registre origem e licença e mantenha patches locais pequenos e identificados. Prefira código já disponível no pacote e recursos nativos. Adicione dependência ou alvo quando houver uma fronteira real, como uma ponte ou um motor nativo.

## Padrões de interface

Use `TabView`, `NavigationStack`, `List`, `fileImporter`, símbolos SF e componentes nativos de Liquid Glass. O padrão atual usa modo escuro e acento mint. A hierarquia visual segue a ideia de biblioteca, miniplayer e Agora Reproduzindo, com identidade visual própria.

| Tela | Padrão a preservar |
| --- | --- |
| Biblioteca | Grade adaptável por jogo, com uma coluna em tamanhos de acessibilidade do Dynamic Type. Reserve até quatro linhas por cartão, duas para o título e duas para o subtítulo. Empilhe o texto visível logo abaixo da capa, com o subtítulo imediatamente depois do título. Reserve o espaço que sobrar abaixo do conjunto. Mantenha **Importar** na barra e os estados de carregamento, biblioteca vazia e relatório de importação. |
| Álbum da Biblioteca | Centralize arte, título com semântica de cabeçalho e metadados. Use um botão nativo mint e centralizado com os ícones de play e aleatório e o rótulo acessível **Reproduzir aleatoriamente**. Agrupe as faixas por coleção, com numeração discreta e título na cor primária. Na faixa do miniplayer, a onda sonora substitui o número e o título usa mint, inclusive na pausa. O menu **…** traz **Remover álbum** e, quando faltar arte, **Buscar capa**. O gesto lateral permite remover uma faixa. Confirme com alerta nativo e volte à Biblioteca quando o álbum deixa de existir. |
| Miniplayer | Acessório inferior das abas enquanto houver uma sessão de faixa iniciada, inclusive em pausa ou após o fim natural. Use `playerTrack` para a visibilidade e `isPlaying` para o símbolo Reproduzir/Pausar. O controle de abrir Agora Reproduzindo é separado dos de reprodução e próxima faixa. Desative o acessório quando a sessão é descartada ou a faixa é removida. |
| Agora Reproduzindo | Folha sem rolagem, com fechar à esquerda, arte, faixa, jogo, tempo decorrido, controles e modo aleatório. Na horizontal, arte e controles ficam lado a lado. O título ocupa uma linha com movimento contínuo e respeita Reduzir Movimento. Foco no título ao abrir e retorno ao miniplayer ao fechar, quando presente. A pausa mantém a folha aberta. |
| Catálogo | Nota inicial de atribuição e grade de consoles. Cada cartão dispara uma seleção. Consoles e jogos usam o mesmo caminho tipado no `NavigationStack`. Um jogo selecionado na lista ou na busca é empilhado sobre a lista de origem. A busca nativa fica visível ao entrar na tela inicial ou em um console. A primeira busca é global e a segunda é restrita ao console da página. Ambas paginam e voltam à primeira página ao mudar o termo. Use linhas nativas com um único elemento acessível e área de foco que cobre a linha. Exiba título, console e formato, com ano, título alternativo e desenvolvedora quando disponíveis. |
| Detalhe de jogo no Catálogo | Navegação empilhada com voltar padrão no topo. Mostre metadados e lista de faixas. Coloque **Baixar** abaixo do título e do subtítulo, em uma cápsula na cor de acento com proporções aproximadas de 74 × 32 pontos e área de toque de pelo menos 44 pontos de altura. Quando instalado, apresente **Abrir** e navegue até o álbum na aba Biblioteca. Preserve o progresso abaixo do cabeçalho. Uma linha com a quantidade de avisos abre a subpágina **Avisos de importação**, com voltar padrão. A mesma ação retoma uma transferência quando houver dados de retomada. Voltar deixa a transferência em andamento. |
| Playlists e Configurações | A aba Playlists reutiliza a grade da Biblioteca. Os editores manual e com IA têm navegação própria em tela cheia. Use um `Form` nativo com as chaves **Loop de faixas** e **Avançar ao fim da faixa** na seção Reprodução. A seção Integrações abre a subpágina **Capas do SteamGridDB**, com link para a API, campo seguro e ação **Cancelar integração** após salvar. |

Use textos orientados à ação, rótulos e valores acessíveis para controles por ícone e indicadores de estado que funcionem também sem cor. Oculte a arte decorativa do VoiceOver. Preserve os identificadores dos testes de interface ao mexer nos controles, como `mini-player-transport`, `open-now-playing`, `now-playing-transport`, `playback-elapsed`, `catalog-add-to-library`. [Abas e Biblioteca](MagicSquareWaves/App/ContentView.swift) · [Agora Reproduzindo](MagicSquareWaves/Pages/Playback/NowPlayingView.swift) · [Lista do Catálogo](MagicSquareWaves/Pages/Catalog/CatalogView.swift) · [Detalhe do Catálogo](MagicSquareWaves/Pages/Catalog/CatalogAlbumView.swift)

`AlbumCover` usa a capa local quando disponível e `ConsoleCover` como alternativa. A arte padrão do app fica em `AppIcon.appiconset`, com uma imagem opaca de 1024 × 1024 e `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` nos dois perfis do target. [Ícone](MagicSquareWaves/Assets.xcassets/AppIcon.appiconset/MoonHeadphones.png) · [Componentes nativos de SwiftUI](https://developer.apple.com/videos/play/wwdc2025/323/)

## Importação e persistência

| Entrada normal | Caminho |
| --- | --- |
| App Arquivos | `LibraryPage.fileImporter` → `LibraryViewModel.importFiles` → `LibraryStore.importFile`. O seletor oferece SPC, AST, PSF, XA, 2SF, ZIP e 7z. `LibraryStore` também aceita NSF, NSFE, BRSTM, BNS e FAG avulsos quando chamado diretamente. |
| Catálogo | `CatalogClient.download` ou `resume` → `CatalogTransfer` → `LibraryStore.importCatalogArchive`. Use a chave estável da Biblioteca e grave título, nome alternativo, lançamento, fabricante e plataforma quando fornecidos. |
| Coleção inicial | `MagicSquareWavesApp` → `LibraryViewModel.load` → `LibraryStore.seedIfNeeded` com os SPC do bundle. O marcador local registra quando a coleção inicial foi importada. |

As entradas convergem para a mesma validação de faixas e a mesma gravação. A importação por URL coordena leitura com `NSFileCoordinator`, usa acesso de segurança quando fornecido pelo seletor e limita a cópia para staging. A extensão é normalizada para minúsculas. O decodificador confirma o conteúdo e gera um pequeno bloco de PCM antes de a faixa ser admitida. [Tipos de documento](PlayerInfo.plist) · [Implementação da importação](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

- **Mídia.** `SPCDecoder` valida SPC pela assinatura `SNES-SPC700 Sound File Data` e pelo tamanho mínimo de `0x10180` bytes. Para NSF e NSFE, valida as assinaturas `NESM` seguida de `0x1A` e `NSFE`, respectivamente, e deixa o GME confirmar a estrutura e o índice. O máximo é 4 MiB por arquivo emulado. `MediaDecoder` confere a relação entre extensão e assinatura e valida os chunks e a geometria dos formatos Wii, com limite de 16 MiB por arquivo.
- **ZIP.** `ZIPTracks` usa miniz 3.1.0 para ler o ZIP em disco e validar cabeçalhos, estrutura, caminhos e CRC antes do commit. Processa uma entrada por vez. As faixas válidas ficam em staging até concluir a validação do pacote. As alocações internas individuais do leitor ZIP têm limite de 2 MiB. Um ZIP íntegro com mídia inválida ou áudio indisponível preserva as faixas válidas e lista avisos. Acessórios desconhecidos são ignorados. Um ZIP inseguro, corrompido ou acima dos limites falha por inteiro. Compactados aninhados, links simbólicos, caminhos fora do conjunto e nomes de entrada que colidem após normalização Unicode e de caixa são rejeitados. Um `.vgz` identificado como gzip é relatado como áudio indisponível. O aceite exige pelo menos uma faixa válida.
- **Limites.** O perfil padrão aceita 32 MiB por ZIP, 64 MiB expandidos e 8 MiB por entrada. O Wii aceita 2 GB por ZIP, 4 GB expandidos e 32 MiB por entrada. O teto de decodificação por arquivo é de 16 MiB para BRSTM e BNS e 32 MiB para AST, com leitura mapeada e saída em blocos. Valide a integridade de entradas maiores ou de formatos indisponíveis em blocos e mantenha apenas o prefixo necessário para detectar compactados aninhados. Ambos aceitam até 512 entradas. A transferência aplica o mesmo limite comprimido da importação. O pacote local usa o perfil Wii quando contém uma entrada BRSTM, BNS ou AST. Mantenha manifesto versionado, schema e validação no código coerentes. [Manifesto de limites](PlayerKit/Sources/PlayerStorage/Resources/ImportLimits.json) · [Schema](PlayerKit/Sources/PlayerStorage/Resources/ImportLimits.schema.json) · [Validação comum](PlayerKit/Sources/PlayerStorage/ArchiveTracks.swift) · [miniz 3.1.0](https://github.com/richgel999/miniz/releases/tag/3.1.0)
- **Metadados.** Use tags válidas antes de nomes de fallback. Título ausente usa o nome do arquivo sem extensão para SPC, BRSTM, BNS, AST, PSF e 2SF ou **Faixa N** para NSF e NSFE, com contagem a partir de 1. Jogo ausente usa o nome da coleção ou **Sem jogo identificado**. A coleção usa o nome do ZIP local ou o título do catálogo. Exiba nomes externos como texto e derive nomes de armazenamento da identidade interna.

O padrão atual usa `Application Support/MagicSquareWaves`, com `Library.store`, arquivos `Tracks/<sha256>.<extensão>` e staging temporário em `Staging/<UUID>/Import`. Para SPC, BRSTM, BNS e AST, o digest identifica tanto o arquivo quanto a faixa. Para NSF e NSFE, o ID lógico é `<sha256>-<índice a partir de zero>`, e as faixas do mesmo arquivo compartilham a mídia. Cada PSF ou 2SF autônomo também é identificado pelo digest. As faixas com bibliotecas auxiliares usam o digest do conjunto e o índice da faixa nele. Reimportar os mesmos bytes deduplica o arquivo e as faixas. A gravação combina escrita atômica e um save SwiftData. Se o lote falhar, reverta o contexto e remova os arquivos novos criados nessa tentativa. Preserve a limpeza de staging e de arquivos órfãos na abertura. [Armazenamento e commit](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

`LibrarySchema` 1.0.0 tem `TrackRecord`. `CatalogLibrarySchema` 1.1.0 acrescenta `CatalogRecord` com ID externo, IDs das faixas e avisos. `AlbumLibrarySchema` 1.2.0 acrescenta `ExcludedTracks` para remoções de faixas em um álbum específico. `RestorationLibrarySchema` 1.3.0 acrescenta `CatalogTrackHistory` para guardar nomes de origem e vínculos com faixas republicadas. `LibraryMigrations` usa migração leve entre as versões. O armazenamento informa se o álbum está ausente, completo ou com pendências a partir dos arquivos presentes e das faixas excluídas. A coleção inicial é ligada ao ID conhecido de Super Mario World antes de a Biblioteca exibir os álbuns. [Esquemas e migração](PlayerKit/Sources/PlayerStorage/LibraryStore.swift) · [Teste de migração](PlayerKit/Tests/PlayerKitTests/CatalogTests.swift)

Os metadados do catálogo ficam em `AlbumMetadata/<sha256-do-ID-externo>.json`. `LibraryStore.snapshot()` reúne faixas e álbuns com seus metadados, membros e capas em uma chamada ao actor. Mantenha novos campos compatíveis com os arquivos já gravados.

O ID do álbum é o SHA-256 da chave estável da Biblioteca entregue pelo catálogo ou, para mídia local, da composição de plataforma, jogo e coleção. Use esse ID na grade, na navegação, na fila, no realce da faixa atual, nas capas e na remoção. Use o título como texto de exibição. Uma faixa deduplicada pode participar de vários álbuns do catálogo.

### Remoção

A solicitação inclui o ID do álbum e, para uma faixa, o ID da faixa. O app encerra a sessão se a remoção atingir a faixa ativa no álbum em reprodução. O armazenamento atualiza os vínculos do álbum e move a mídia sem referências para `PendingRemoval` antes do save. Se o save falhar, restaura os arquivos e reverte o contexto. Ao abrir a Biblioteca, reconcilia o diretório com os registros persistidos. Preserve a mídia que ainda tenha outra faixa do mesmo NSF/NSFE ou uma associação a outro álbum. Quando a última faixa do álbum for removida, limpe os metadados e a capa, e permita que o Catálogo adicione o álbum novamente. Se só parte do álbum sair, mantenha o vínculo necessário para reconhecer que a instalação está incompleta. [Remoção e recuperação](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

## Catálogo

`CatalogConsoles.json` é lido na inicialização. A validação exige a versão e as propriedades de topo do schema, com valores booleanos para as chaves de console reconhecidas. As chaves predefinidas são `snes`, `nes`, `megaDrive`, `masterSystem`, `nintendo64` e `wii`. `snes`, `nes` e `wii` vêm com `true`. Visibilidade no catálogo e capacidade de importação são decisões independentes. A importação fica habilitada para o console com formato e contêiner validados. Configuração inválida aparece como erro do catálogo e deixa a Biblioteca offline disponível. [Configuração](PlayerKit/Sources/PlayerCatalog/Resources/CatalogConsoles.json) · [Schema](PlayerKit/Sources/PlayerCatalog/Resources/CatalogConsoles.schema.json) · [Consoles e formatos](PlayerKit/Sources/PlayerCatalog/CatalogModels.swift)

Para conectar outra fonte, implemente `CatalogProvider` e injete a implementação em `MagicSquareWavesApp`. O provedor declara consoles, atribuição e destino HTTPS para os arquivos. Ele converte sua API ou HTML em `CatalogPage`, `CatalogGame` e `CatalogAlbum`. Os consoles exibidos são a interseção do JSON local com o suporte declarado pelo provedor. Mantenha caminhos, IDs de busca e seletores no adaptador da fonte. `CatalogLibrary` dá à fachada acesso aos limites, ao estado instalado e à importação. A composição encaminha mudanças entre os modelos para atualizar a interface. [Contrato dos provedores](PlayerKit/Sources/PlayerCatalog/CatalogProvider.swift) · [Composição](MagicSquareWaves/App/MyApp.swift)

`CatalogGame.id` identifica o resultado na fonte e nas transferências. Use um prefixo próprio do provedor. `CatalogGame.libraryKey` identifica a edição na Biblioteca. Para uma edição nova, a chave assume o ID do resultado. Quando substituir um provedor, forneça a chave anterior nas correspondências verificadas, inclusive para edições já instaladas. Identifique equivalências por edição, incluindo plataforma e versão quando aplicável. A chave antiga mantém o mesmo álbum, a capa, as entradas de playlist e as associações da IA. Inclua o caso de reabertura e remoção na regressão. [Modelos normalizados](PlayerKit/Sources/PlayerCatalog/CatalogModels.swift) · [Teste de troca de provedor](PlayerKit/Tests/PlayerKitTests/PlayerKitTests.swift)

`AppNavigation` mantém a seleção de abas e o caminho da Biblioteca. Para abrir um álbum de outra seção, resolva a chave estável no modelo da Biblioteca e envie o ID ao coordenador. O caminho do Catálogo permanece sob seu controlador próprio. [Navegação compartilhada](MagicSquareWaves/App/Navigation/AppNavigation.swift)

O indicador **Na biblioteca** e a ação **Abrir** consultam a presença do álbum na Biblioteca, inclusive após a remoção de algumas faixas. Enquanto houver faixas a restaurar, um botão circular de atenção fica ao lado de **Abrir**. A confirmação nativa inicia a restauração e o progresso aparece no detalhe. Se a tentativa falhar, um alerta apresenta o erro e o botão permite tentar novamente. O armazenamento preserva a pendência quando o pacote não inclui as faixas esperadas. [Detalhe do catálogo](MagicSquareWaves/Pages/Catalog/CatalogAlbumView.swift)

A restauração tenta primeiro o ID original. Quando o arquivo foi republicado, o armazenamento aceita uma correspondência única pelo nome de origem e pelo índice da faixa, dentro do mesmo álbum. Para NSFE e remoções antigas sem nome de origem, a restauração depende do ID original. O histórico liga IDs substituídos à faixa restaurada para preservar playlists e relações salvas. [Correspondência](PlayerKit/Sources/PlayerStorage/CatalogRestoration.swift)

`CatalogBrowseModel` decide entre grade, carregamento, resultados e erro. Ele remove espaços nas extremidades do termo, espera 300 ms ao digitar, volta à página inicial quando o termo muda e descarta o resultado de uma requisição superada. `CatalogAlbumModel` controla carregamento, erro, nova tentativa e a intenção de baixar ou retomar. A rota mantém o modelo do álbum e sua requisição enquanto o detalhe estiver empilhado, inclusive sob a subpágina de avisos ou quando outra aba estiver visível. Voltar à aba reaproveita o resultado ou a tarefa em andamento. Um erro de leitura só dispara nova requisição por ação de tentar novamente. Ao retirar a rota, descarte o modelo e cancele a requisição pendente. A permissão para iniciar a transferência é a mesma consultada pela tela e aplicada por `CatalogClient`. As Views mantêm navegação, layout, foco e vínculos dos controles. [Modelos de apresentação](PlayerKit/Sources/PlayerCatalog/CatalogViewModels.swift)

### Padrão de leitura do provedor

1. Em `ZopharSource`, consulte o índice por console com `page` e leia `gamelist` e o link de próxima página. Para buscas, use `search` e, quando houver um console selecionado, `search_consoleid`. A busca do Zophar devolve a lista inteira. Preserve a ordem do resultado original, acrescente os resultados compatíveis vindos de até três grafias alternativas, deduplique por ID e entregue páginas de até 50 jogos. Para navegar entre páginas, o adaptador reaproveita em memória apenas a lista normalizada da busca mais recente, identificada pelo termo e pelo escopo de consoles. A lista pode ser reutilizada por até dois minutos. Quando faltarem correspondências verificadas, consulte até dois fragmentos e compare os resultados com o termo completo. Preserve correspondências verificadas de consultas bem-sucedidas mesmo quando outra falhar. Se uma falha impedir a confirmação de qualquer correspondência, ofereça nova tentativa.
2. Use `zophar:<caminho-da-página>` como ID. Preserve o caminho fornecido pelo site e o console correto. Títulos repetidos, inclusive no mesmo console, são permitidos.
3. Leia o detalhe ao abrir o jogo. `music_info` fornece metadados, `tracklist` lista as faixas e `mass_download` contém a opção **Download original music files**. Use um ZIP original do host autorizado. Os links individuais de MP3 servem à página do provedor.
4. Faça parsing com libxml2 e XPath em `HTMLDocument`. Converta o resultado para os modelos do módulo e libere a árvore. Mantenha a sessão efêmera, sem cache persistente de HTML, cookies ou credenciais. Cancele buscas superadas e troque a página atual após a resposta da busca em curso.

`CatalogSearchQuery` normaliza espaços e caracteres Unicode, sugere grafias com palavras juntas ou separadas, extrai fragmentos para provedores que aceitam consultas parciais e valida títulos principais e alternativos. Outros provedores podem reutilizar o serviço. Cada adaptador decide quantas variantes consultar e administra suas requisições e paginação. [Normalização de busca](PlayerKit/Sources/PlayerCatalog/CatalogSearchQuery.swift)

A leitura limita cada HTML a 2 MiB. As sessões têm 30 s para requisição, 120 s para o recurso e limite de duas conexões por host. Downloads de Wii têm até 15 minutos para acomodar o tamanho dos pacotes. A política de destino valida HTTPS, host, caminho, redirecionamento e resposta. As páginas usam `www.zophar.net/music/` e os ZIPs originais usam `fi.zophar.net/soundfiles/`. Mantenha os seletores e o mapeamento no provedor. Uma mudança de HTML deve ter uma amostra sintética que reproduza a estrutura em teste. [Leitor e seletores](PlayerKit/Sources/PlayerCatalog/ZopharSource.swift) · [Política de rede](PlayerKit/Sources/PlayerCatalog/CatalogNetwork.swift) · [Acervo Zophar](https://www.zophar.net/music)

Os pacotes locais ZIP e 7z usam `ArchiveTracks` para validar caminhos, tipos de entrada, arquivos aninhados, limites e espaço livre. O leitor 7z confere o CRC de cada faixa ou do bloco sólido que a contém. Para blocos sólidos acima de 8 MiB, reserva espaço temporário no mesmo volume e usa mapeamento de arquivo. Cabeçalhos e área de trabalho do decodificador têm limites de memória próprios. O armazenamento publica faixas apenas depois de validar o pacote inteiro. [Leitor 7z](PlayerKit/Sources/PlayerStorage/SevenZipTracks.swift) · [LZMA SDK 26.06](https://www.7-zip.org/sdk.html)

`MediaImportPreparation` prepara as faixas e os arquivos intermediários. `LibraryStore` controla a área temporária e publica a mídia e os registros na transação de importação. Na restauração de PSF e 2SF, o hash do conjunto pode mudar junto com os IDs. Uma correspondência inequívoca pelo nome original preserva o ID e a mídia da faixa que já está instalada. Para uma faixa ausente, o histórico vincula o ID anterior à faixa restaurada, inclusive para playlists. Uma correspondência ambígua interrompe a restauração antes do commit. [Preparação da mídia](PlayerKit/Sources/PlayerStorage/MediaImportPreparation.swift) · [Reconciliação](PlayerKit/Sources/PlayerStorage/CatalogRestoration.swift)

### Padrão de download

O fluxo é **Pronto → Baixando → Importando → Disponível offline**, com estado **Interrompido** em caso de erro. Use `URLSessionDownloadDelegate` para progresso real. Com total conhecido, mostre porcentagem e bytes. Com total desconhecido, mostre indicador indeterminado e bytes recebidos. A transferência valida o destino e os limites. Consulte o espaço disponível no volume temporário e use o tamanho declarado pelo servidor quando a consulta HEAD retornar esse valor. Continue a conferir os bytes durante o download, descontando o trecho já presente numa retomada. Mova o arquivo temporário antes do retorno do delegado e envie o ZIP ao importador. Antes de copiar ou expandir, verifique o volume da Biblioteca e considere os arquivos preparados e definitivos que coexistem até o commit. Remova o ZIP temporário ao concluir a tentativa. Atualize a Biblioteca após o commit.

O app admite uma transferência ativa por vez. A última interrupção pode guardar dados de retomada em memória durante a execução, associados ao mesmo ID e URL do pacote. Quando o iOS fornece esses dados, **Baixar** retoma a transferência e o VoiceOver anuncia essa ação na dica. Nos demais casos, inicia uma nova tentativa. Voltar preserva o andamento. Após vincular, importar ou remover, leia o estado instalado completo da Biblioteca. Cada leitura traz a revisão do armazenamento. O cliente aceita a revisão mais recente e descarta uma resposta atrasada, permitindo que uma remoção e um download diferentes apareçam corretamente no mesmo catálogo. A Biblioteca fornece o estado instalado após relançar. Um registro Wii com avisos antigos de AST indisponível pode ser baixado novamente. O novo lote deduplica a mídia por digest e preserva o ID do álbum e sua capa. [Estado e coordenação](PlayerKit/Sources/PlayerCatalog/CatalogClient.swift) · [Download e progresso no iOS](https://developer.apple.com/documentation/foundation/urlsessiondownloadtask) · [Retomada no iOS](https://developer.apple.com/documentation/foundation/pausing-and-resuming-downloads)

## Normalização de nomes de faixas

Após baixar e validar o ZIP, o armazenamento prepara as faixas e entrega ao resolvedor os dados necessários à identificação. A composição habilita a etapa para todos os consoles com importação ativa, atualmente SNES, NES/Famicom, Wii, PlayStation e Nintendo DS. O Catálogo publica **Normalizando nomes das faixas**. O motor devolve títulos por ID, e a Biblioteca grava e exibe esses títulos sem alterar mídia, ordem original ou vínculos de playlists. [Composição](MagicSquareWaves/App/MyApp.swift) · [Motor local](PlayerKit/Sources/TrackMetadata/TrackTitleNormalizer.swift)

| Formato | Evidência usada |
| --- | --- |
| SPC | O título ID666/xid6 lido pelo decodificador tem prioridade. O SNESmusic.org pode complementar uma edição cadastrada quando número e título correspondem ao nome completo do arquivo. |
| NSF | Uma playlist M3U ou M3U8 do próprio ZIP pode dar o título quando referencia o nome completo do NSF e seu índice. Números decimais começam em 1, e os hexadecimais com prefixo `$` começam em 0. A posição da linha na playlist pode diferir do índice. |
| NSFE | O decodificador resolve os rótulos internos respeitando a ordem de reprodução do arquivo. Índices brutos de uma M3U ficam fora dessa associação. |
| Wii | Compare o nome completo e a extensão com uma fonte cadastrada para a edição. A duração publicada pode incluir números diferentes de loops e fade. |
| PSF e 2SF | Use o título do bloco `[TAG]` da faixa e preserve o nome do arquivo quando o título estiver ausente. Leia os metadados sem iniciar o emulador. |

Quando restarem títulos pendentes, procure uma referência pelo título, plataforma e ano em [TrackTitleSources.json](PlayerKit/Sources/PlayerCatalog/Resources/TrackTitleSources.json). As consultas baixam apenas referências textuais em sessão efêmera. Arquivos com nomes ambíguos ou referências conflitantes preservam o título anterior. Se nenhum título puder ser confirmado, salve as faixas válidas e apresente o alerta nativo com **OK**. Playlists auxiliares têm limite de 64 KiB por arquivo e 256 KiB por pacote e são descartadas ao terminar a importação. [SNESmusic.org](https://snesmusic.org/v2/profile.php?profile=set&selected=2753) · [Formato NSFe](https://www.nesdev.org/wiki/NSFe) · [Luma’s Workshop](https://www.lumasworkshop.com/wiki/List_of_Music) · [WeSound](https://github.com/volzach/WeSound/blob/1c847a2ae4544c2c3276877383ada75525737b6e/New%20Super%20Mario%20Bros.%20Wii.txt)

O menu de qualquer álbum da Biblioteca oferece **Normalizar nomes das faixas**, incluindo importações locais. A tela chama a ação do modelo, que mantém o estado da consulta e apresenta o resultado. O armazenamento prepara os metadados disponíveis e usa o título e a plataforma locais quando o álbum ainda não tem um registro de metadados. O resolvedor injetado escolhe a referência externa quando houver uma edição e um formato compatíveis. Antes de gravar, o armazenamento confere novamente a edição e a presença das faixas. Grava apenas novos títulos, atualiza a revisão da Biblioteca e remove o registro de títulos ao remover o álbum. Correspondências já salvas e ausência de correspondências têm mensagens distintas. [Armazenamento](PlayerKit/Sources/PlayerStorage/LibraryStore.swift) · [Regressão com pacote real](PlayerKit/Tests/PlayerKitTests/WiiCatalogIntegrationTests.swift)

## Capas do SteamGridDB

O SteamGridDB fornece arte independente das trilhas do Zophar. A configuração usa uma chave pessoal, armazenada no Chaves do iOS em `ArtworkCredentials`, com um serviço por provedor. O modelo de capas consome `ArtworkProvider` e usa candidatos e prévias normalizados. O adaptador valida o endereço do arquivo original antes de carregar a capa escolhida. Nunca coloque credenciais em código, amostras, relatórios ou logs. Cancelar a integração remove a chave, interrompe novas consultas e preserva as capas já salvas. [Configurações e Chaves](MagicSquareWaves/Pages/Settings/ArtworkSettingsView.swift)

1. Depois da atualização da Biblioteca, `LibraryArtworkModel` enfileira álbuns sem capa e prioriza os recém-adicionados. Ao abrir o app ou salvar uma chave, também considera álbuns existentes. A fila automática processa um por vez e registra as tentativas da sessão em memória para evitar repetir a mesma consulta a cada atualização.
2. `ArtworkMatch` usa título e nome alternativo, normaliza grafia, pontuação, artigos e numerais de forma geral, e usa plataforma e ano quando há informação correspondente no candidato. Uma forma abreviada com prefixo possessivo exige metadados que sustentem o vínculo. Empates seguem para escolha manual. Preserve essa regra para todos os jogos e use títulos específicos apenas como amostras de teste.
3. **Buscar capa** mostra sugestões ordenadas quando a decisão automática é insuficiente. A miniatura aparece conforme a linha entra na tela. Ela é mantida em memória e, quando disponível, a escolha usa a mesma imagem que foi apresentada.
4. O actor `SteamGridDB` consulta `/search/autocomplete/{título}` e `/grids/game/{id}` na API v2. As imagens vêm dos hosts HTTPS permitidos do provedor, sem o token da API e sem redirecionamentos. Aceite imagens estáticas quadradas de 512 ou 1024 pixels. Respostas JSON e miniaturas têm limite de 512 KiB, e o download da imagem original tem limite de 8 MiB.
5. A capa aceita vira um JPEG de até 512 pixels em `Artwork/<sha256-da-identidade-do-álbum>.jpg`. A identidade usa o ID do catálogo ou, para mídia local, jogo, coleção e plataforma. O armazenamento confere se o álbum ainda existe antes de gravar. A Biblioteca e o player reutilizam o arquivo offline. Uma falha de capa deixa a mídia disponível com a arte do console.

[API do SteamGridDB](https://www.steamgriddb.com/api/v2) · [Cliente HTTP](PlayerKit/Sources/PlayerCatalog/SteamGridDB.swift) · [Correspondência](PlayerKit/Sources/PlayerCatalog/ArtworkMatch.swift) · [Fila e apresentação](MagicSquareWaves/Domains/Library/ViewModels/LibraryArtworkModel.swift)

## Playlists

`PlaylistStore` salva um registro JSON atômico por lista, com a capa reduzida a 512 px e o ID de cada ocorrência. A faixa usa os IDs de álbum e mídia já presentes na Biblioteca. Repetições usam ocorrências distintas. Remover a playlist elimina o registro e sua capa. Arquivos de música pertencem à Biblioteca. Uma faixa removida da Biblioteca deixa de ser reproduzível na playlist e aparece como indisponível na edição.

O editor manual busca por álbum, jogo ou faixa. Álbuns e playlists aplicam a mesma preferência de loop ao iniciar a faixa e quando o usuário altera a configuração. Com repetição ativa, a playlist conserva a ocorrência atual até o avanço manual. Nas playlists cronológicas, alcançar a duração gravada em uma ocorrência reproduzida sem loop leva ao próximo momento. Se o áudio terminar antes, aplica-se a preferência geral de avanço. O player e o miniplayer mantêm a arte do álbum da faixa em reprodução.

Ao salvar uma edição da playlist ativa, reconcilie a fila com as ocorrências salvas. Preserve a faixa atual e a ordem aleatória já sorteada quando ela ainda existir. Se a ocorrência atual for removida, encerre a sessão. A prévia pausa o player principal e os comandos de retomada ou troca interrompem a prévia antes de iniciar outra reprodução.

### Geração local

A geração com IA está em **beta**. A confirmação da sequência e das faixas depende de revisão humana. A disponibilidade de fontes, os títulos dos arquivos e o conteúdo da biblioteca variam entre jogos. O Foundation Models opera no dispositivo e a pesquisa textual requer internet.

O editor exibe **Criar com IA** quando o Foundation Models está disponível. A pré-análise procura títulos e nomes alternativos instalados. Para um portal, valida os dois jogos e exige a indicação da fase. O app envia o título e a plataforma às consultas públicas de gameplay. O modelo local recebe até 400 caracteres do pedido, rótulos dos momentos e candidatos extraídos dos metadados. A busca combina o índice aberto e índices públicos de guias e usa o Zophar para enriquecer a identidade das faixas. Extraia referências de fases e chefes das fontes obtidas e mantenha os links para a revisão.

A composição injeta a pesquisa de gameplay, a consulta de trilhas e o recomendador. `CampaignMatching` conserva o recorte dos candidatos e valida os índices retornados. `FoundationCampaignRecommender` traduz o pedido e os candidatos para o modelo local. [Regra de correspondência](MagicSquareWaves/Domains/Playlists/Services/CampaignMatching.swift) · [Adaptador da Apple](MagicSquareWaves/Domains/Playlists/Services/FoundationCampaignRecommender.swift)

O aplicativo monta o grafo em memória, ordena os nós e valida os pontos de entrada e retorno. Uma campanha completa conserva correspondências únicas de metadados. Para as demais escolhas, envie ao Foundation Models um recorte com até quatro momentos e seus candidatos locais. Aceite somente escolhas dentro do conjunto oferecido. O percurso reutiliza vinhetas e temas de mapa entre as fases quando disponíveis. Os momentos sem correspondência são omitidos da fila e aparecem na revisão. Em caso de falha, preserve o pedido para correção ou nova tentativa. [Pesquisa de gameplay](PlayerKit/Sources/PlayerCatalog/GameplayResearch.swift) · [Grafo da campanha](MagicSquareWaves/Domains/Playlists/Models/PlaylistCampaign.swift) · [Editor de playlists](MagicSquareWaves/Pages/Playlists/PlaylistEditor.swift)

Associações incertas são apresentadas antes da playlist, com as sugestões do modelo, outras faixas locais e prévia de até 20 segundos. A aceitação grava a relação do momento com a faixa no armazenamento do álbum. A geração seguinte reutiliza a relação somente se a faixa continuar no álbum. Ao remover o álbum, remova também esse registro. Ao prosseguir sem confirmar uma relação, omita suas ocorrências e informe a quantidade pendente. [Revisão](MagicSquareWaves/Pages/Playlists/PlaylistSuggestionsView.swift) · [Armazenamento](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

O extrator atual reconhece padrões textuais de mundo, fase e chefe e preserva a ordem encontrada nas fontes. As fontes não são analisadas como áudio ou vídeo. O grafo cria momentos de mapa e transição a partir de heurísticas e os candidatos usam nomes de faixas e dados disponíveis no catálogo. Os momentos sem candidatos continuam disponíveis para escolha manual. O modelo não recebe o texto integral dos guias. Uma seleção exata por nome não comprova o contexto musical, portanto mantenha a revisão do resultado antes de salvar.

## Áudio e decodificação

SNES e NES/Famicom usam **Game Music Emu 0.6.5**, compilado do código local em `CGME`, com `USE_GME_SPC`, `USE_GME_NSF`, `USE_GME_NSFE` e configuração little-endian. Preserve os avisos e textos de licença da cópia local, incluindo LGPL 2.1 e GPL 2. Os patches em `Music_Emu.cpp` e `Music_Emu.h` dão 64 bits aos contadores de amostras e deixam o fade desativado até configuração explícita. [Seleção de motores](PlayerKit/Sources/CGME/gme_types.h) · [Licença](PlayerKit/Sources/CGME/LICENSE.LGPL-2.1) · [Release do Game Music Emu](https://github.com/libgme/game-music-emu/releases/tag/0.6.5)

`SPCDecoder` abre os bytes, valida o formato e inicia o índice informado, com 0 como padrão. Desliga a duração automática e a detecção de silêncio como fim. Retorna PCM estéreo intercalado de 16 bits a 32 kHz. `AudioPlayback` converte para Float planar e agenda quatro buffers prealocados de até 2.048 frames por `AVAudioPlayerNode` dentro de `AVAudioEngine`. Conecte o nó na taxa nativa do decodificador. Pare e reconecte o grafo ao trocar de taxa e use o número efetivo de frames do último bloco de uma faixa sem loop. Mantenha leitura, decodificação e alocação fora da rotina de renderização em tempo real. [Adaptador](PlayerKit/Sources/SPCDecoder/SPCDecoder.swift) · [Saída de áudio](PlayerKit/Sources/PlayerAudio/AudioPlayback.swift)


O Wii reproduz **BRSTM 1.0** com DSP ADPCM, PCM8 ou PCM16, e **BNS com DSP ADPCM**, incluindo o invólucro IMD5. O parser Swift valida limites, canais, tamanhos, índices e offsets antes de entregar um pacote DSP à ponte C. A reconstrução DSP é adaptada do **vgmstream r2168**, revisão `d9875b1fff307e4759dfb85e49e3d5e6fb196f7c`. O arquivo é mapeado para leitura e o motor produz um bloco de PCM por vez. Para faixa mono, replique o canal. Para BRSTM com múltiplas camadas, reproduza a primeira faixa de áudio declarada no contêiner. Preserve amostras de introdução, salve o histórico ADPCM imediatamente antes do ponto de loop e restaure-o a cada repetição. A faixa sem loop termina no número de amostras declarado. [Código do vgmstream](https://github.com/vgmstream/vgmstream/blob/d9875b1fff307e4759dfb85e49e3d5e6fb196f7c/src/coding/ngc_dsp_decoder.c) · [Licença](PlayerKit/Sources/CBRSTM/LICENSE) · [Validação do Wii](PlayerKit/Sources/MediaDecoder/NintendoStreamHeader.swift)

O decodificador AST lê STRM big-endian com PCM16 em blocos BLCK planares. Replique mono e combine os canais traseiros com os lados correspondentes na saída estéreo de arquivos com quatro canais. Preserve o início e o fim do loop informados no cabeçalho. Valide todos os blocos antes de reproduzir. Alguns originais de Super Mario Galaxy omitem uma ou duas unidades de alinhamento de 32 bytes no último canal do bloco final. Use silêncio apenas para as amostras ausentes dentro da duração declarada. [Decodificador AST](PlayerKit/Sources/MediaDecoder/NintendoAST.swift) · [Cabeçalho de referência](https://github.com/vgmstream/vgmstream/blob/master/src/meta/ast.c) · [Blocos de referência](https://github.com/vgmstream/vgmstream/blob/master/src/layout/blocked_ast.c)

- **Loop.** A preferência `playback.loopEnabled` é persistida em `UserDefaults` e começa ligada. Com loop ativo, preserve a introdução e os pontos de repetição do arquivo ou a emulação contínua. Com loop desligado, o Wii termina no fim declarado do arquivo. SPC, NSF e NSFE usam introdução e duração de loop quando disponíveis ou a duração informada pelo GME, com limite padrão de 150 segundos quando faltam metadados. Ao alterar a preferência durante a reprodução, preserve o áudio já agendado e aplique o novo estado aos próximos blocos. Preserve a posição ao pausar e retomar.
- **Limites de duração.** Os decodificadores informam se a faixa em uso vai repetir. O motor de áudio aplica um limite fixo para prévias e descarta o limite sugerido pela cronologia quando a faixa entra em repetição. Se o usuário desativar o loop durante essa ocorrência, ela termina pelo decodificador e segue a preferência geral de avanço. O modelo de reprodução envia a preferência e o tipo de limite, recebe o evento de fim e controla a fila.
- **Fim e erro.** No fim natural, aguarde o último buffer e mantenha seleção, player, miniplayer e fila disponíveis. **Reproduzir** reinicia a faixa. A preferência persistida `playback.advanceAfterTrack` começa desligada. Quando ligada, avance para a próxima ocorrência da fila atual, inclusive em modo aleatório. Na última ocorrência, permaneça em estado concluído. `AudioPlayback` distingue fim natural do limite de um trecho programado. Prévia e erro de decodificação ficam fora do avanço automático. Se uma faixa muito curta terminar durante a abertura, publique a seleção antes de aplicar o evento de fim. Erro de decodificação descarta a sessão e gera mensagem acessível.
- **Troca de faixa ou de motor.** Invalide os callbacks da faixa anterior, pare o nó, descarte o decodificador antigo e inicie a nova faixa. `AudioPlayback` protege preenchimento e fim por geração. `PlayerViewModel` confere seu token antes de publicar seleção e tempo. Mantenha o estado visual da reprodução durante a preparação e recuse comandos concorrentes no modelo para evitar que os botões pisquem. Se outro motor exigir um formato PCM diferente, reconecte o grafo fora da renderização. [Estado de transporte](MagicSquareWaves/Domains/Playback/ViewModels/PlayerViewModel.swift) · [API do Game Music Emu](https://github.com/libgme/game-music-emu/blob/0.6.5/gme.txt)
- **Fila e modo aleatório.** A fila guarda as faixas do álbum em reprodução e usa seu ID para determinar o contexto. Próxima fica indisponível ao fim da fila. Anterior volta ao início da faixa após três segundos ou vai à faixa anterior antes desse ponto, se houver uma. O botão da tela do álbum inicia a fila embaralhada ou pausa e retoma a fila aleatória do próprio álbum. O símbolo de aleatório permanece fixo, e o símbolo de transporte e o rótulo acessível refletem a ação atual. O controle do player preserva a faixa atual e reorganiza as restantes do álbum.

Álbuns e playlists usam o mesmo `ShuffleButton` em `Shared/Components`. Cada tela informa a disponibilidade de faixas, o estado de reprodução do contexto e a ação. O modelo mantém o estado do botão durante a troca e bloqueia comandos concorrentes enquanto prepara a próxima faixa.

### Áudio em segundo plano e controles do iOS

A sessão usa `AVAudioSession.Category.playback` e o bundle declara `UIBackgroundModes` com `audio`. Sair do primeiro plano preserva a reprodução, e voltar atualiza o tempo da interface. Ao pausar, pare o fluxo no hardware com `AVAudioEngine.pause()`, preserve a posição e publique taxa zero no Now Playing. Retome o mesmo grafo e a fila de PCM quando a saída permaneceu válida. Encaminhe os comandos remotos de reproduzir, pausar, alternar play/pause, avançar e voltar pelo mesmo modelo usado pelos botões locais. O comando Reproduzir verifica o estado do motor mesmo quando a interface ainda indica reprodução. [Declaração de segundo plano](PlayerInfo.plist) · [Sessão de áudio](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playback)

Ao conectar uma saída externa durante a reprodução, recupere o grafo se o sistema o tiver parado. Reagende o PCM pendente da mesma faixa, preservando o decodificador, o loop e o limite da ocorrência. Se o motor parar enquanto o iOS ainda resolve a saída, publique a pausa e preserve a intenção de retomar quando a saída externa estiver disponível. Uma pausa explícita cancela a retomada pendente, inclusive durante um comando Reproduzir. A conexão durante uma pausa explícita mantém a pausa. A perda confirmada da saída em uso pausa o transporte e atualiza a tela bloqueada. Ao fim de uma interrupção, retome se o iOS recomendar e se a faixa estava tocando antes da interrupção. Uma pausa explícita ou a perda da saída cancela essa retomada. O ViewModel aplica as atualizações do mesmo transporte pela revisão emitida pelo motor. No iPhone físico, valide a troca durante a reprodução, durante a pausa e o primeiro comando Reproduzir enviado pelo acessório com a tela bloqueada. [Mudanças de rota](https://developer.apple.com/documentation/avfaudio/responding-to-audio-route-changes) · [Reconfiguração do motor](https://developer.apple.com/documentation/avfaudio/avaudioengineconfigurationchangenotification)


`MPNowPlayingInfoCenter` recebe título, nome do álbum da sessão, tempo, taxa de reprodução e, quando houver capa local legível, `MPMediaItemPropertyArtwork`. Use `MPMediaItemArtwork` com retorno adequado ao tamanho solicitado. Publique de novo se a capa chegar ou mudar durante a sessão, atualizando o tempo quando a faixa estiver tocando. Resolva a capa pelo ID do álbum da sessão e atualize os metadados ao trocar de faixa. [Integração do player](MagicSquareWaves/Shared/Services/SystemMediaControls.swift) · [Arte no MediaPlayer](https://developer.apple.com/documentation/mediaplayer/mpmediaitemartwork)

## Guia para novos formatos

| Console | Formato e condição de entrega |
| --- | --- |
| Super Nintendo | SPC implementado e verificado no escopo atual, com GME 0.6.5 e ZIP validado. É a regressão de referência ao estender o player. |
| NES / Famicom | NSF e NSFE implementados com GME, incluindo seleção por índice, armazenamento compartilhado e importação por ZIP. A regressão permanente usa NSF. Ao alterar o núcleo NES, preserve a enumeração, os metadados e a ordem das faixas e valide também um NSFE representativo. [Build de referência do GME](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/CMakeLists.txt#L133) · [NSF](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Nsf_Emu.cpp#L110) · [NSFE](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Nsfe_Emu.cpp#L88) |
| Nintendo Wii | BRSTM 1.0, BNS e AST PCM16 implementados. Teste loop exato, introdução, mídia sem loop, BRSTM com camadas, BNS com IMD5, AST multicanal e troca entre taxas de amostragem. Outros contêineres Wii devem ser validados individualmente antes de habilitar. [Jogo de referência](https://www.zophar.net/music/nintendo-wii/new-super-mario-bros-wii) |
| PlayStation | PSF1 e miniPSF com PSXE e OpenBIOS geram PCM estéreo a 44,1 kHz. FAG e CD-XA têm decodificadores de ADPCM próprios. |
| Nintendo DS | 2SF e mini2SF com SkyEmu. Sobreponha os segmentos de ROM do conjunto e gere PCM estéreo a 44,1 kHz. A versão atual contempla conjuntos que inicializam diretamente da ROM. |
| Mega Drive / Genesis e Master System | VGM e VGZ com GME como candidato inicial. Confirme o conjunto de chips da amostra e a variante compilada do YM2612 quando aplicável. Valide por console e conjunto de chips. VGZ é gzip que contém VGM. Limite a expansão e valide a assinatura `Vgm ` e a estrutura do resultado antes de encaminhar ao motor. Use amostras VGM e VGZ equivalentes e verifique áudio, identificação e erro explícito para chips indisponíveis. [Implementação VGM no GME](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Vgm_Emu.cpp) · [Opções de build e chips](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/CMakeLists.txt#L45) |
| Nintendo 64 | USF e miniUSF com USFLIB. Comece com uma prova separada de `lazyusf2` com PSFlib ou núcleo equivalente, fixando revisão, licença e requisitos de build ao escolher. Use os callbacks de arquivo do parser para resolver bibliotecas exclusivamente no conjunto importado, preservando caminhos relativos validados. Um conjunto incompleto deve apresentar o erro e ficar fora da biblioteca reproduzível. Verifique USF avulso, miniUSF completo, biblioteca ausente, referências externas e ciclos. [lazyusf2](https://gitlab.com/kode54/lazyusf2) · [PSFlib](https://github.com/kode54/psflib) |
| Console candidato futuro | Game Boy com GBS continua como proposta. Inclua outros consoles somente após definição de escopo e aceite equivalente. |

### Sequência de implementação

1. **Prove a decodificação.** Fixe a revisão e a origem do motor. Prepare amostras de entrada bem definidas e valide assinatura, metadados, faixa, PCM, loop e fim conforme aplicável. Cheque build para simulador e iPhone antes de integrar um núcleo nativo novo.
2. **Centralize a escolha.** `LibraryStore` e `AudioPlayback` compartilham o despacho em `MediaDecoder`. Cadastre cada formato em `PlayableFormat` e reutilize essa escolha na importação e na reprodução. A entrada é mídia local validada. O resultado descreve formato, capacidades verificadas, metadados, índice de faixa interna e PCM. Deixe a View lidar com capacidades e estados.
3. **Modele arquivo e faixa.** Preserve a distinção entre digest do arquivo e ID lógico adotada para NSF/NSFE. Mantenha a identidade dos registros existentes e sua associação com o Catálogo e referências futuras de playlists. Se precisar alterar `Track.storageName` ou a persistência, teste a migração com uma Biblioteca instalada.
4. **Ligue os dois caminhos.** Atualize os tipos de documento e o seletor, a política de ZIP, a validação de mídia e a seleção no áudio. Para pacotes que incluem bibliotecas auxiliares, valide o conjunto antes de publicar faixas. Derive a identidade local de plataforma, jogo e coleção. Preserve o ID externo para álbuns do catálogo.
5. **Ative o que foi comprovado.** Somente marque um formato ou combinação como reproduzível depois de importar, decodificar e reproduzir PCM real, reabrir offline e testar a troca relevante. Separe o sinal de visibilidade no catálogo da capacidade do player. Atualize a matriz com a parte efetivamente verificada.

### CD-XA de PlayStation

`PlayStationXA` lê setores completos Mode 2 Form 2 avulsos ou com cabeçalho RIFF/CDXA, até 32 MiB por arquivo. Aceita ADPCM de 4 bits em mono e estéreo a 18,9 ou 37,8 kHz. As faixas internas são identificadas pelo arquivo e canal descritos no setor e compartilham a mídia armazenada. O título usa o nome do arquivo, com numeração caso contenha várias faixas. O decodificador lê em blocos e sinaliza o fim a partir dos setores disponíveis. CD-XA não codifica pontos de loop. Álbuns e playlists aplicam a configuração **Avançar ao fim da faixa** ao receber o fim natural. [Decodificador](PlayerKit/Sources/MediaDecoder/PlayStationXA.swift) · [Especificação de CD-XA](https://psx-spx.consoledev.net/soundprocessingunitspu/#spu-adpcm-vs-xa-adpcm)

### Motores PSF e 2SF

`CPlayStationAudio` adapta o PSXE MIT, fixado em `8459c63ed78c703f46e3c51daa65a2fdf96d02e6`. A ponte carrega o OpenBIOS da PCSX-Redux em memória e injeta os programas PS-X EXE após preparar o kernel. O binário aberto foi obtido no commit `c6d850a17e7e6365840cdf50a30df12861cb8d24` de psxrecomp. Seu SHA-256 é `fabe498fbf224e4721f12f31b6f5fe0659205e341dc4e5c5f91b9bd1a1011c57`. O arquivo de licença acompanha o recurso. Os patches locais desabilitam saídas fatais nos acessos de hardware sem implementação e liberam o DMA ao fechar o motor. [PSXE](https://github.com/allkern/psxe/tree/8459c63ed78c703f46e3c51daa65a2fdf96d02e6) · [Perfil e fontes do OpenBIOS](https://github.com/RetroPortingToolKit/psxrecomp/blob/c6d850a17e7e6365840cdf50a30df12861cb8d24/bios/OpenBIOS.toml)

`CNintendoDSAudio` usa o núcleo Nintendo DS do SkyEmu MIT, fixado em `e339dc73ef72f2a941c2d75b288ef90c47ecbcbf`. Inclui os BIOS abertos de Gilead Kutnick sob licença BSD de duas cláusulas. A ponte usa ROM em memória, sem arquivos de save ou log e sem renderizar o vídeo. A tabela de instruções ARM é inicializada uma vez. [SkyEmu](https://github.com/skylersaleh/SkyEmu/tree/e339dc73ef72f2a941c2d75b288ef90c47ecbcbf) · [BIOS de Nintendo DS](https://github.com/skylersaleh/SkyEmu/blob/e339dc73ef72f2a941c2d75b288ef90c47ecbcbf/src/freebios/drastic_bios_readme.txt)

`PortableSoundSet` valida versão, tamanho, CRC e dependências relativas de PSF e 2SF antes da decodificação. O carregamento usa apenas os membros do pacote, com limites de profundidade e detecção de ciclos. Faixas autônomas preservam o digest do arquivo. Faixas dependentes compartilham um único conjunto armazenado por versão, com IDs por digest e índice. Remover a última faixa apaga o conjunto. Cada membro tem até 8 MiB, cada conjunto tem até 64 MiB e a expansão da ROM 2SF tem até 32 MiB.

`PortableSoundDecoder` implementa o mesmo contrato usado por álbuns e playlists. Quando o loop está ativado, o programa emulado controla a repetição. Quando desligado, a duração e o fade do arquivo limitam a execução. O decodificador pode sinalizar o fim de efeitos que terminam em silêncio. O avanço após o fim continua a cargo da política comum do player.

Na reprodução PSF, a tag `_refresh` válida da faixa tem precedência sobre as tags das bibliotecas e a região do cabeçalho PS-X EXE. Os valores 50 e 60 selecionam PAL e NTSC, respectivamente. O motor usa NTSC quando a origem é indeterminada. Essa seleção controla o relógio de vídeo e a frequência das interrupções e mantém PCM estéreo a 44,1 kHz. [Temporização PSF](PlayerKit/Sources/MediaDecoder/PlayStationVideoTiming.swift) · [Temporização do hardware](https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gpu-timings)

Para PSF, o PSXE satura a saída PCM no intervalo assinado antes de empacotar os canais. O decodificador limita os picos a −1 dBFS antes de aplicar o fade. `AudioPlayback` reutiliza a maior atenuação aprendida durante a sessão por álbum de origem, inclusive em playlists. Quando a reprodução não informa um ID de álbum, a margem é por arquivo e índice de faixa. A margem acompanha os picos à medida que são decodificados, com transição curta quando há amostras disponíveis antes do pico. O histórico mantém até 64 entradas em memória e os arquivos originais permanecem intactos.

Na saída comum de álbuns e playlists, `PlaybackOutputLevel` converte o PCM estéreo em Float para o mixer. O Wii é a referência com ganho unitário. Nintendo DS recebe até +3 dB e PlayStation até +2 dB. O ganho é igual nos dois canais. Um pico pode reduzir o reforço até o fim daquela reprodução, com alvo de −1 dBFS de pico de amostra e ganho mínimo unitário. A saída antecipa até 5 ms de PCM para iniciar a redução antes do pico, inclusive na fronteira entre blocos. Os quadros antecipados entram na fila uma única vez e respeitam o fim do decodificador e o limite da ocorrência. Se o decodificador PSF já aplicou proteção ao álbum, a saída retira o reforço. As configurações físicas de volume pertencem ao sistema.

### Entregas futuras

- **M1** prevê VGM e VGZ, busca local da Biblioteca, histórico, gerenciamento da fila e pastas de playlists. Valide interrupções de áudio e desconexão de fones em aparelho. Playlists devem guardar IDs estáveis das faixas. Remover uma entrada de playlist preserva a mídia.
- **M2** integra Nintendo 64 após a prova de núcleo e do conjunto USF/miniUSF. Registre versões, licenças, consumo e resultados no simulador e no dispositivo.
- **Catálogo e artes** já têm catálogo e download de pacotes SNES, NES, Wii, PlayStation e Nintendo DS e capas via SteamGridDB. Cancelamento explícito e download de trilhas em segundo plano seguem como extensões. Preserve a importação compartilhada e a Biblioteca offline ao fazer essas mudanças.

## Testes e arquivos de referência

### Amostras e resultados esperados

Use amostras sintéticas ou autorizadas, pequenas e reproduzíveis. Para cada amostra nova, registre junto ao teste a origem, o formato real, o que a amostra exercita e o resultado esperado. Se houver pacote ou conjunto de dependências, registre a lista esperada de caminhos relativos. A extensão sozinha é insuficiente para definir o caso.

| Caso | Amostra e verificação |
| --- | --- |
| SPC sintético | Gere `Track A.spc` e `Track B.spc` em memória, com metadados distintos para evitar deduplicação. Confira PCM silencioso, importação da coleção inicial, reabertura e execução única do seed. |
| SPC real para verificação local | A coleção opcional `Super Mario World (EMU)` fornece `11a Overworld.spc` e `01 Nintendo Logo.spc` para regressões manuais de loop e silêncio com mídia real. |
| SPC avulso sem tags | Derive uma fixture temporária de SPC válido limpando as tags de título e jogo conforme o teste existente. Confirme fallback e deduplicação. |
| ZIP válido e ZIP com avisos | Gere ZIP em memória com miniz, com uma ou mais faixas e nomes determinísticos. Acrescente entrada SPC truncada, áudio indisponível e acessório quando o caso pedir. Confira quantidades, avisos, vínculos de álbum e reabertura. |
| ZIP ou arquivo inválido | Exercite arquivo vazio, truncado, extensão divergente, entrada acima dos limites, pacote aninhado, caminho inválido e CRC inconsistente. Confira a ausência de publicação parcial. |
| NSF com várias faixas | Use `PlayerKit/Tests/PlayerKitTests/Fixtures/game-music-emu-test.nsf`, amostra do GME 0.6.5. O teste altera a contagem no cabeçalho em memória, verifica PCM e reabertura e confirma que a mídia fica até a última faixa ser removida. |
| Wii sintético | Gere BRSTM, BNS e AST em memória para conferir PCM, fim exato, loop ADPCM fora da fronteira do pacote, seleção de canais, alteração da preferência durante a faixa e rejeição de offsets inválidos. Teste também limites do ZIP e remoção dos arquivos após reabrir. |
| PlayStation e DS ao vivo | Use `MSW_PORTABLE_SOUND_FIXTURES` apontando para um diretório temporário com `ds.zip` do Zophar e `tarzan.7z` original do acervo joshw. `MSW_PORTABLE_AUDIO_GRAPH=1` habilita a prova de duração de playlists com AVAudioEngine. [New Super Mario Bros.](https://www.zophar.net/music/nintendo-ds-2sf/new-super-mario-bros) · [Índice joshw](https://psf.joshw.info/d/) |
| Wii ao vivo | Use o ZIP original de **New Super Mario Bros. Wii** em diretório temporário. Confirme progresso, reabertura, as 88 faixas BRSTM, os 2 sons BNS e repetição do mesmo PCM ao cruzar o fim de uma faixa com loop. |
| Super Mario Galaxy | Aponte `MSW_GALAXY_TEST_ARCHIVE` para o ZIP original. Confira 96 AST e 1 BNS após reabrir a Biblioteca, compare o PCM no ponto exato do loop e valide o fim de uma faixa sem loop. [ZIP original no Zophar](https://www.zophar.net/music/nintendo-wii/super-mario-galaxy) |
| Exclusão de álbum | Importe um ZIP em um armazenamento temporário, associe uma capa e reabra. Remova as faixas separadamente e verifique a preservação da capa até a última faixa, a limpeza da mídia e dos metadados e a rejeição de uma gravação tardia. |
| HTML do Catálogo | Use HTML sintético no teste do parser. Cubra paginação, página sem resultados, títulos repetidos, filtro por console, metadados do álbum e escolha do ZIP original. |
| Busca de capas | Use respostas JSON simuladas com nomes e anos distintos. Cubra normalização geral, títulos alternativos, conflitos de console e ano, e empates que exigem escolha manual. |
| Migração e falha de gravação | Gere Bibliotecas 1.0 e 1.1 em diretórios temporários. Abra com o esquema atual e verifique arquivos, IDs e referências. Force uma falha de cópia no meio do lote, confira a reversão e repita após recuperar a condição. |
| Álbuns e remoção | Importe álbuns homônimos, incluindo um par com faixas compartilhadas. Remova uma faixa ou álbum por ID, reabra a biblioteca, confira os arquivos presentes e reimporte o álbum parcial. |
| Estado e apresentação do Catálogo | Simule o serviço para controlar escopo da busca, paginação, resposta atrasada, erro e retomada. Intercale snapshots da Biblioteca, aplicando a revisão mais recente antes de uma antiga, e verifique o estado de cada álbum. |

Os testes fixos estão em [PlayerKitTests.swift](PlayerKit/Tests/PlayerKitTests/PlayerKitTests.swift) e [CatalogTests.swift](PlayerKit/Tests/PlayerKitTests/CatalogTests.swift). Eles usam Swift Testing com `@Test`, `#expect` e `#require`. O helper `withLibrary` cria um diretório temporário único para cada caso e remove os arquivos no final. Mantenha dados sintéticos gerados em memória ou nesse diretório. Se precisar de novas amostras permanentes do pacote, agrupe por formato em `Fixtures/<formato>/`, use nomes descritivos como `two-tracks.nsf` e declare o recurso de teste no manifesto. Preserve os nomes originais das amostras já empacotadas.

A suíte padrão do pacote roda em um clone limpo. Os testes de interface que selecionam o álbum inicial ou faixas pelo nome ainda usam a coleção local `Super Mario World (EMU)`. Os testes de integração com os ZIPs do Wii e o teste do grafo de áudio são opcionais e ativados pelas variáveis descritas abaixo. Mantenha as amostras locais fora do Git.

### Matriz para a seleção e a troca

Ao acrescentar um caso ao `switch` de formatos, mantenha uma tabela de casos de teste com console, extensão, conteúdo, contêiner, índice e resultado. Cada caso deve produzir um resultado claro, como importado, indisponível ou inválido. Compare as duas portas de entrada do importador quando a mesma mídia puder chegar por Arquivos e pelo Catálogo.

| Entrada de referência | Decisão esperada |
| --- | --- |
| SPC válido avulso, índice interno 0 | Importa e seleciona o motor SPC. O mesmo conteúdo em um ZIP usa a mesma validação de faixa. |
| Arquivo com extensão `.spc` e conteúdo de texto | Inválido. A seleção por extensão é apenas a entrada da validação. |
| ZIP ou 7z íntegro com formatos suportados | Importa todas as faixas válidas. Subfaixas de NSF/NSFE e faixas PSF/2SF com bibliotecas auxiliares compartilham a mídia por índice. |
| ZIP íntegro com SPC válido e NSF inválido | Importa o SPC e registra o erro da entrada NSF. |

- Para **NSF/NSFE**, cubra índice válido e fora da faixa, duas faixas diferentes no mesmo arquivo, reimportação e retorno à faixa anterior.
- Para **VGM/VGZ**, cubra mídia equivalente nos dois formatos, gzip inválido ou acima do limite, identidade do console distinta da extensão e conjunto de chips indisponível.
- Para **USF/miniUSF**, cubra conjunto completo e incompleto e confirme que a mídia só aparece na Biblioteca após a resolução local.
- Para **transporte**, teste A → B → A, pausa e retomada, troca rápida durante buffers pendentes e conclusão obsoleta. A última faixa aceita permanece selecionada e só o motor atual publica posição, fim ou erro. Se houver novo formato de PCM, confira a troca nos dois sentidos. Após adicionar um motor, verifique também a reprodução de um SPC da coleção local.

### Níveis de verificação

- **Pacote.** Swift Testing para modelos, parser, importação, persistência, migrações e PCM. Mantenha a suíte padrão reproduzível offline e rode Address Sanitizer ao alterar código nativo, formatos ou parsing.
- **Interface.** XCTest com `accessibilityIdentifier` para ações, esperas por estado e assertivas explícitas sobre o transporte. Com o SPC curto de referência, valide o fim natural em álbum com o avanço ligado e desligado. Em playlist manual, use duas ocorrências do mesmo SPC para verificar repetição, seleção por ocorrência e parada na última posição. O teste opcional de `AVAudioEngine` cobre fim natural, limite fixo e repetição além da duração da ocorrência em SPC, NSF, NSFE, BRSTM, BNS e AST. [Transporte de playlists](PlayerUITests/PlaylistTests.swift)

Os [testes de reprodução](PlayerUITests/PlaybackTests.swift) verificam miniplayer oculto na abertura, troca de faixa, pausa e retomada nas duas telas, alternância do botão aleatório e abertura do alerta de remoção. Para o caso de fim no simulador, importe pelo `LibraryStore` um álbum com ID `test:/finite-wii` e um BNS sintético de seis segundos sem loop chamado `Teste de fim.bns`. O caso procura essa amostra antes de rodar. [Testes de configurações](PlayerUITests/SettingsTests.swift) conferem a persistência dos dois switches de reprodução e a subpágina de capas. Os [testes de navegação do Catálogo](PlayerUITests/CatalogNavigationTests.swift) verificam os campos de busca global, do NES e do Wii. Os cenários com o Zophar ao vivo abrem um jogo pela lista e pelas duas buscas, verificam o detalhe em primeiro plano, alternam entre abas com o álbum aberto e retornam à lista de origem. Para testar a subpágina de avisos, use `LibraryStore` para instalar no simulador um ZIP com um BNS válido e `Faixa inválida.ast`, sob o ID `zophar:/music/nintendo-wii/super-mario-galaxy`. Confira que os avisos aparecem na subpágina, inclusive ao trocar de aba. Para verificar reabertura, mantenha um teste de persistência independente do tempo de inicialização da automação.

A amostra `test:/finite-wii` também verifica a presença da ação de normalização e o alerta quando não há correspondências. Para o teste de filtragem por console, instale essa amostra em um simulador limpo com a coleção inicial. A Biblioteca deve apresentar um álbum no Super Nintendo e um no Wii, e cada subpágina deve conter apenas o álbum correspondente. [Teste de navegação da Biblioteca](PlayerUITests/LibraryNavigationTests.swift)

Para a regressão de loop cronológico, grave via `PlaylistStore` uma playlist com o título `Teste de loop cronológico`, duas ocorrências de um SPC com emulação contínua e duração programada de um segundo por ocorrência. O teste liga o avanço automático, verifica que a primeira ocorrência continua após três segundos e confirma que **Próxima faixa** seleciona a segunda.
- **Fonte ao vivo.** Execute verificações pontuais separadas dos testes determinísticos. Registre provedor, páginas, álbum, progresso, resultado da importação e reabertura. Use uma biblioteca temporária e limpe os arquivos de trabalho.
- **iPhone.** Teste importação pelo app Arquivos, localização da faixa, reprodução, retorno de foco e rótulos com VoiceOver, Dynamic Type, contraste escuro e Reduzir Transparência. Para mídia em segundo plano, confira título, tempo, comandos e capa na tela bloqueada e na Central de Controle. Troque para um álbum sem capa e confirme que a imagem anterior sai. Verifique também interrupção do sistema e desconexão de fones. Registre versão do iOS e modelo.

## Validação de pull requests

Abra o PR de `feature/…` para `main` e mantenha a branch atualizada com a base. O workflow **PR checks** executa os quatro checks abaixo. O check de branch precisa executar também quando a origem tem um nome inválido para registrar a falha. Preserve os nomes dos jobs ao editar o YAML porque o ruleset referencia esses nomes. [Workflow PR checks](.github/workflows/pr-checks.yml) · [Regras da main](.github/CONFIGURACAO.md)

| Check obrigatório | O que valida |
| --- | --- |
| **Feature branch** | Nome da branch de origem com prefixo `feature/` e sufixo não vazio. |
| **SwiftLint** | Lint no `macos-26` com SwiftLint instalado via Homebrew. Erros reprovam o check. `.swiftlint.yml` define os níveis de `type_body_length` e `large_tuple`. |
| **Dependency review** | Alterações de dependências reconhecidas pelo GitHub. Reprova a partir de vulnerabilidade de severidade `low`. Bibliotecas C/C++ incluídas no código seguem revisão de origem, versão e avisos de segurança separadamente. |
| **Unit tests** | Executa `swift test --package-path PlayerKit --enable-code-coverage` no `macos-26`; a suíte padrão usa as fixtures do repositório. |

**Checks summary** registra resultados e arquivos alterados em Actions, inclusive quando outro check falha. **PR checks comment** roda após a conclusão, encontra um PR aberto pelo SHA e pelo repositório de origem e cria ou atualiza um único comentário. O workflow de comentário usa permissão de escrita no PR sem executar seu código. [Workflow de comentário](.github/workflows/pr-comment.yml)

O ruleset ativo **Check Code Quality** exige PR e os quatro checks, bloqueia exclusões e force push e configura o GitHub Code Quality para erros e cobertura mínima de linhas de 90%. O workflow versionado gera cobertura no runner. A avaliação desse percentual pelo GitHub depende do envio do relatório ao Code Quality, etapa ainda ausente do workflow. [Regras da main](.github/CONFIGURACAO.md) · [Limites de cobertura no GitHub](https://docs.github.com/en/code-security/how-tos/maintain-quality-code/restrict-code-coverage)

## Comandos e critério de aceite

Execute na raiz. Se o terminal apontar para as Command Line Tools, selecione o Xcode para o comando ou para a sessão com `DEVELOPER_DIR`. Use caminhos graváveis para produtos intermediários. Os exemplos abaixo usam o Xcode instalado em `/Applications/Xcode.app`.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version

# Suíte padrão do GitHub Actions em um clone limpo
swift test --package-path PlayerKit --enable-code-coverage
swift test --package-path PlayerKit --scratch-path /tmp/msw-asan --sanitize address

xcodebuild -project 'Magic Square Waves.xcodeproj' -scheme 'Magic Square Waves' \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/msw-ios-build CODE_SIGNING_ALLOWED=NO build

xcodebuild -project 'Magic Square Waves.xcodeproj' -scheme 'Magic Square Waves' \
  -configuration Debug -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/msw-device-build CODE_SIGNING_ALLOWED=NO build

xcrun simctl list devices available
MSW_SIMULATOR_ID='UUID_DO_SIMULADOR'
xcodebuild -project 'Magic Square Waves.xcodeproj' -scheme 'Magic Square Waves' \
  -configuration Debug -destination "id=$MSW_SIMULATOR_ID" \
  -derivedDataPath /tmp/msw-ios-build -parallel-testing-enabled NO test
```

Use um simulador novo e limpo para cada execução de testes e o UUID retornado por `simctl`. Prepare nele apenas as amostras necessárias ao cenário. O build genérico de iPhone verifica compilação e ligação. Para instalar em aparelho, selecione a equipe de assinatura e o dispositivo no Xcode. Para relançar o app no simulador, use o `PRODUCT_BUNDLE_IDENTIFIER` do target **Magic Square Waves**. O target **PlayerUITests** tem um identificador próprio. [Configuração do target](<Magic Square Waves.xcodeproj/project.pbxproj>)

### Revisão antes de concluir

- Confira as entradas normais do fluxo. Uma mudança de importação compartilhada vale para Arquivos, Catálogo e coleção inicial naquilo que cada entrada suporta.
- Confira atualização e reabertura com dados anteriores, IDs persistidos e deduplicação. Se houver falha no meio, verifique a reversão e uma nova tentativa.
- Para entrada externa, preserve validação de tipo e assinatura, limites, confinamento de caminhos e tratamento de erros. O código nativo roda no mesmo processo. Valide os bytes antes de chamar a biblioteca C, fixe versões e revise avisos de segurança ao atualizar dependências.
- Verifique a camada de cada regra. Mantenha seletores de HTML e transporte no provedor, ponte C atrás de adaptadores Swift, disco dentro do armazenamento e widgets compostos de estado tipado. Mantenha configurações e schemas correspondentes.
- Rode a validação proporcional à mudança. Um teste com mock confirma apresentação. Decodificação real com uma amostra confirma o motor. Um build genérico confirma compilação. Teste no dispositivo confirma comportamento físico. Registre cada resultado com essa distinção. Mantenha o aceite pendente quando faltar evidência do comportamento anunciado.

### Testes opcionais do pacote Wii

Coloque `search.html`, `album.html` e `original.zip` em um diretório temporário. Use o HTML da busca do Zophar por New Super Mario Bros. e o HTML da página de New Super Mario Bros. Wii. Defina `MSW_WII_TEST_DIRECTORY` com o caminho e execute `swift test --package-path PlayerKit --filter realWiiCatalogAlbum`. Para verificar a transferência e o progresso ao vivo, defina também `MSW_WII_TEST_LIVE_DOWNLOAD=1`. Nesse modo, o teste baixa e apaga o ZIP temporário. Use `MSW_WII_TEST_AUDIO_GRAPH=1` para exercitar o AVAudioEngine em uma máquina com saída de áudio. [Teste de integração](PlayerKit/Tests/PlayerKitTests/WiiCatalogIntegrationTests.swift) · [Amostras sintéticas](PlayerKit/Tests/PlayerKitTests/WiiDecoderTests.swift)

Para validar AST, obtenha **Download original music files** na página de *Super Mario Galaxy* e guarde o ZIP em um diretório temporário. O teste importa o ZIP, reabre a Biblioteca, verifica a contagem e compara o PCM antes e depois do ponto de repetição em arquivos estéreo e de quatro canais. Separe espaço para o ZIP e para a Biblioteca temporária. [Pacote original no Zophar](https://www.zophar.net/music/nintendo-wii/super-mario-galaxy)

```sh
MSW_GALAXY_TEST_ARCHIVE='/caminho/para/galaxy.zip' \
  swift test --package-path PlayerKit --scratch-path /tmp/msw-swift-build \
  --filter realGalaxyArchiveImportsAllASTTracksAndKeepsTheirLoopBehavior
```

### Evidência registrada

| Verificação | Resultado |
| --- | --- |
| Suíte padrão do pacote | Em uma cópia da `main` com apenas arquivos versionados, 42 testes passaram com cobertura e os três cenários opcionais foram pulados. |
| Regressão ampliada anterior | 45 testes passaram com os dois ZIPs de referência Wii e AVAudioEngine. Sete testes de AST e ZIP passaram com Address Sanitizer. |
| GitHub Actions | No [PR #1](https://github.com/Cristiano-Perogil/magic-square-wave-app/pull/1), os quatro checks obrigatórios e o resumo passaram. O comentário automático está na aba Conversation. [Execução do PR](https://github.com/Cristiano-Perogil/magic-square-wave-app/actions/runs/46290834185) |
| Compilação do app | A versão com AST compilou para iPhone sem assinatura e compilou o app e o XCTest para simulador, no Xcode 27.2. |
| Transporte no simulador | Os dois casos de reprodução passaram no iPhone 18 Pro simulado com iOS 27.2. Cobrem o botão aleatório, troca de faixa, pausa e retomada no player e no miniplayer, além da abertura do alerta de remoção. |
| Catálogo ao vivo | A regressão anterior verificou paginação SNES e 92 faixas de Chrono Trigger. Para Wii, `CatalogTransfer` reportou progresso no ZIP de 159 MiB de New Super Mario Bros. Wii. A importação e a reabertura confirmaram 88 BRSTM e 2 BNS, sem avisos. |
| Super Mario Galaxy | O ZIP original de aproximadamente 889 MB importou 96 AST e 1 BNS, sem avisos. A reabertura confirmou os arquivos. A regressão comparou PCM no ponto exato de repetição em duas faixas e confirmou o fim de uma AST sem loop. |
| Loop, fim e Configurações | A regressão passou nos decodificadores SPC, NSF, NSFE e Wii. No iPhone 18 Pro simulado, o BNS sem loop terminou com o player disponível e foi reproduzido novamente. O switch preservou o valor após relançar o app, e a integração de capas abriu em uma subpágina. |
| Áudio Wii | O PCM de `athletic_lr.n.32.brstm` se repetiu exatamente a partir do ponto de loop. O teste do AVAudioEngine em macOS alternou 32 kHz e 44,1 kHz e confirmou o fim de um BNS curto. |
| Interface do Catálogo | Três cenários passaram no iPhone 18 Pro simulado com iOS 27.2. O detalhe abriu pela lista do Wii e pelas buscas local e global. A troca de abas manteve tanto o álbum quanto a subpágina de avisos. O teste do modelo confirmou uma única requisição do detalhe mesmo quando a tarefa da View foi cancelada. |
| iPhone físico e SteamGridDB | O usuário confirmou a instalação, a reprodução de Wii anterior ao suporte a AST e a busca manual de capas. |
| Verificações pendentes | Reprodução AST em iPhone físico, retomada após interrupção de download, acessibilidade em aparelho, interrupções de áudio e atualização automática da capa em cada superfície do iOS. |
