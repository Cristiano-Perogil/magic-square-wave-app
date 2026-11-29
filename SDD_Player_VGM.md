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

## Produto e estado atual

App pessoal nativo para iPhone, com interface em português e reprodução pela Biblioteca offline. O mínimo é **iOS 26.0**. O iPhone de referência informado usa **iOS 27.2**. A ferramenta usada nos builds e testes registrados é **Xcode 27.2**. O escopo atual de uso é local, sem publicação na App Store. MP3, AAC e ROMs completas ficam fora do escopo.

| Área | Estado atual |
| --- | --- |
| Biblioteca | Importa SPC avulso e ZIP com SPC, NSF ou NSFE pelo app Arquivos. Organiza por jogo e coleção, exibe metadados e permite remover faixas ou álbuns. |
| Catálogo | O Zophar fornece listas paginadas por console, busca global, detalhes e pacotes originais para SNES e NES. |
| Configurações | Integração opcional com o SteamGridDB para buscar e baixar capas. A aba Playlists é uma tela inicial sem gerenciamento de playlists. |
| Reprodução | Em primeiro e segundo plano, com miniplayer, Agora Reproduzindo, tela bloqueada e Central de Controle. Troca de faixa manual e modo aleatório. |
| Formatos adicionais | VGM/VGZ de Sega e USF/miniUSF de Nintendo 64 seguem como extensões. É possível habilitar a listagem desses consoles no JSON enquanto a importação estiver indisponível. |

Se houver SPCs no bundle em [Super Mario World (EMU)](<Super Mario World (EMU)>), a primeira abertura importa essa coleção uma vez. Com a amostra local completa de 66 faixas, **Overworld** fica pré-selecionada sem iniciar o áudio ou mostrar o miniplayer. Um clone do repositório inclui apenas o diretório reservado e inicia com a biblioteca vazia.

## Arquitetura

O repositório tem um app SwiftUI no Xcode e um pacote Swift local. O app usa Swift 6. O manifesto de `PlayerKit` usa Swift Tools 6.2, C++17 e plataformas iOS 26 e macOS 26. macOS é usado para testar o pacote. A composição cria uma única instância de `LibraryStore`, compartilhada pelo player e pelo catálogo. [Projeto Xcode](<Magic Square Waves.xcodeproj/project.pbxproj>) · [Manifesto](PlayerKit/Package.swift) · [Composição](MagicSquareWaves/MyApp.swift)

| Camada | Responsabilidade e dependências atuais |
| --- | --- |
| App SwiftUI | `ContentView` organiza abas e fluxos. `PlayerViewModel` é `@MainActor @Observable` e coordena a Biblioteca, a fila de capas, o player e os controles do sistema. As telas do Catálogo recebem `CatalogClient`. |
| `PlayerDomain` | Tipos de valor `Track`, `ImportReport` e `AlbumMetadata`, em Swift puro. [Domínio](PlayerKit/Sources/PlayerDomain/Track.swift) |
| `PlayerStorage` | O actor `LibraryStore` serializa acesso a disco e SwiftData, staging, importação, deduplicação e migração. Usa `PlayerDomain`, `SPCDecoder` e `CMiniz`. [Biblioteca](PlayerKit/Sources/PlayerStorage/LibraryStore.swift) |
| `SPCDecoder` | Adaptador Swift que valida SPC, NSF e NSFE, possui a instância de `CGME` e gera PCM. O nome do alvo é histórico. [Decodificador](PlayerKit/Sources/SPCDecoder/SPCDecoder.swift) |
| `PlayerAudio` | O actor `AudioPlayback` possui a instância do decodificador em uso, o `AVAudioEngine` e seus buffers. Hoje depende de `SPCDecoder`. [Áudio](PlayerKit/Sources/PlayerAudio/AudioPlayback.swift) |
| `PlayerCatalog` | `CatalogClient` expõe dados e estado do Zophar via `ZopharSource` e `CatalogTransfer`. O actor `SteamGridDB` encapsula a API de capas e `ArtworkMatch` decide a correspondência. [Fachada](PlayerKit/Sources/PlayerCatalog/CatalogClient.swift) · [Capas](PlayerKit/Sources/PlayerCatalog/SteamGridDB.swift) |
| C e C++ locais | `CGME` contém o subconjunto do Game Music Emu para SPC, NSF e NSFE. `CMiniz` lê ZIP. Os headers públicos ficam junto ao alvo que possui a ponte. [Alvos e dependências](PlayerKit/Package.swift) |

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
| Biblioteca | Grade adaptável por jogo, com uma coluna em tamanhos de acessibilidade do Dynamic Type. Mantenha **Importar** na barra e os estados de carregamento, biblioteca vazia e relatório de importação. |
| Álbum da Biblioteca | Centralize a arte, o título com semântica de cabeçalho e os metadados, inclusive quando ocupam várias linhas. Agrupe as faixas por coleção. O menu **…** traz **Remover álbum**, com ícone vermelho, e **Buscar capa** quando a integração estiver ativa e faltar arte. O gesto lateral permite remover uma faixa. Use um alerta nativo para confirmar. Quando o álbum deixa de existir, volte à Biblioteca. |
| Miniplayer | Acessório inferior das abas enquanto houver uma sessão de faixa iniciada, inclusive em pausa. Use `playerTrack` para a visibilidade e `isPlaying` para o símbolo Reproduzir/Pausar. O controle de abrir Agora Reproduzindo é separado dos de reprodução e próxima faixa. Desative o acessório quando a sessão termina ou a faixa é removida. |
| Agora Reproduzindo | Folha sem rolagem, com fechar à esquerda, arte, faixa, jogo, tempo decorrido, controles e modo aleatório. Na horizontal, arte e controles ficam lado a lado. O título ocupa uma linha com movimento contínuo e respeita Reduzir Movimento. Foco no título ao abrir e retorno ao miniplayer ao fechar, quando presente. A pausa mantém a folha aberta. |
| Catálogo | Nota inicial de atribuição e grade dos consoles habilitados. Cada console abre sua lista paginada. A busca da tela inicial consulta todos os consoles habilitados. Exiba título, console e formato, com ano, título alternativo e desenvolvedora quando disponíveis. |
| Detalhe de jogo no Catálogo | Navegação empilhada com voltar padrão no topo. Mostre metadados e lista de faixas. Use `safeAreaInset` no rodapé com ações na vertical. **Adicionar à biblioteca** usa `.glassProminent` e **Fechar** usa `.glass`. O botão primário informa o estado, incluindo **Na biblioteca**, **Retomar download** ou **Tentar novamente**, conforme o caso. Fechar a tela deixa a transferência em andamento. |
| Playlists e Configurações | Playlists permanece como tela inicial. Configure o SteamGridDB apenas na aba Configurações, com link direto para a página da API, campo seguro e ação **Cancelar integração** após salvar. |

Use textos orientados à ação, rótulos e valores acessíveis para controles por ícone e indicadores de estado que funcionem também sem cor. Oculte a arte decorativa do VoiceOver. Preserve os identificadores dos testes de interface ao mexer nos controles, como `mini-player-transport`, `open-now-playing`, `now-playing-transport`, `playback-elapsed`, `catalog-add-to-library` e `catalog-close-album`. [Abas e Biblioteca](MagicSquareWaves/ContentView.swift) · [Agora Reproduzindo](MagicSquareWaves/NowPlayingView.swift) · [Lista do Catálogo](MagicSquareWaves/CatalogView.swift) · [Detalhe do Catálogo](MagicSquareWaves/CatalogAlbumView.swift)

`AlbumCover` usa a capa local quando disponível e `ConsoleCover` como alternativa. A arte padrão do app fica em `AppIcon.appiconset`, com uma imagem opaca de 1024 × 1024 e `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` nos dois perfis do target. [Ícone](MagicSquareWaves/Assets.xcassets/AppIcon.appiconset/MoonHeadphones.png) · [Componentes nativos de SwiftUI](https://developer.apple.com/videos/play/wwdc2025/323/)

## Importação e persistência

| Entrada normal | Caminho |
| --- | --- |
| App Arquivos | `ContentView.fileImporter` → `PlayerViewModel.importFiles` → `LibraryStore.importFile`. O seletor oferece SPC e ZIP. `LibraryStore` também aceita NSF e NSFE avulsos quando chamado diretamente. |
| Catálogo | `CatalogClient.download` ou `resume` → `CatalogTransfer` → `LibraryStore.importCatalogArchive`. Preserve o ID externo e grave título, nome alternativo, lançamento, fabricante e plataforma quando fornecidos. |
| Coleção inicial | `PlayerViewModel.load` → `LibraryStore.seedIfNeeded` com os SPC do bundle. O marcador local registra quando a coleção inicial foi importada. |

As entradas convergem para a mesma validação de faixas e a mesma gravação. A importação por URL coordena leitura com `NSFileCoordinator`, usa acesso de segurança quando fornecido pelo seletor e limita a cópia para staging. A extensão é normalizada para minúsculas. O decodificador confirma o conteúdo e gera um pequeno bloco de PCM antes de a faixa ser admitida. [Tipos de documento](PlayerInfo.plist) · [Implementação da importação](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

- **Mídia.** `SPCDecoder` valida SPC pela assinatura `SNES-SPC700 Sound File Data` e pelo tamanho mínimo de `0x10180` bytes. Para NSF e NSFE, valida as assinaturas `NESM` seguida de `0x1A` e `NSFE`, respectivamente, e deixa o GME confirmar a estrutura e o índice. O máximo é 4 MiB por arquivo de mídia. `LibraryStore` também confere se a assinatura corresponde à extensão.
- **ZIP.** `ZIPTracks` usa miniz 3.1.0 para validar cabeçalhos, estrutura, caminhos e CRC antes do commit. Um ZIP íntegro com mídia inválida ou áudio indisponível preserva as faixas válidas e lista avisos. Acessórios desconhecidos são ignorados. Um ZIP inseguro, corrompido ou acima dos limites falha por inteiro. Compactados aninhados, links simbólicos, caminhos fora do conjunto e nomes de entrada que colidem após normalização Unicode e de caixa são rejeitados. Um `.vgz` identificado como gzip é relatado como áudio indisponível. O aceite exige pelo menos uma faixa válida.
- **Limites.** 32 MiB por ZIP, 64 MiB expandidos, 8 MiB por entrada e 512 entradas. Mantenha manifesto versionado, schema e validação no código coerentes. [Manifesto de limites](PlayerKit/Sources/PlayerStorage/Resources/ImportLimits.json) · [Schema](PlayerKit/Sources/PlayerStorage/Resources/ImportLimits.schema.json) · [Validador ZIP](PlayerKit/Sources/PlayerStorage/ZIPTracks.swift) · [miniz 3.1.0](https://github.com/richgel999/miniz/releases/tag/3.1.0)
- **Metadados.** Use tags válidas antes de nomes de fallback. Título ausente usa o nome do arquivo sem extensão para SPC ou **Faixa N** para NSF e NSFE, com contagem a partir de 1. Jogo ausente usa o nome da coleção ou **Sem jogo identificado**. A coleção usa o nome do ZIP local ou o título do catálogo. Exiba nomes externos como texto e derive nomes de armazenamento da identidade interna.

O padrão atual usa `Application Support/MagicSquareWaves`, com `Library.store`, arquivos `Tracks/<sha256>.<extensão>` e staging temporário em `Staging/<UUID>/Import`. Para SPC, o digest identifica tanto o arquivo quanto a faixa. Para NSF e NSFE, o ID lógico é `<sha256>-<índice a partir de zero>`, e as faixas do mesmo arquivo compartilham a mídia. Reimportar os mesmos bytes deduplica o arquivo e as faixas. A gravação combina escrita atômica e um save SwiftData. Se o lote falhar, reverta o contexto e remova os arquivos novos criados nessa tentativa. Preserve a limpeza de staging e de arquivos órfãos na abertura. [Armazenamento e commit](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

`LibrarySchema` 1.0.0 tem `TrackRecord`. `CatalogLibrarySchema` 1.1.0 conserva esse registro e acrescenta `CatalogRecord` com ID externo, IDs das faixas e avisos. `LibraryMigrations` usa migração leve. O commit vincula o álbum inclusive quando um digest já existe. O Catálogo só reconhece o álbum instalado quando seus registros e arquivos estão presentes. A coleção inicial é ligada ao ID conhecido de Super Mario World. Para o próximo esquema, preserve os IDs já usados e acrescente a verificação da migração a partir da versão anterior. [Esquemas e migração](PlayerKit/Sources/PlayerStorage/LibraryStore.swift) · [Teste de migração](PlayerKit/Tests/PlayerKitTests/CatalogTests.swift)

Os metadados do catálogo ficam em `AlbumMetadata/<sha256-do-ID-externo>.json`. `LibraryStore.snapshot()` reúne faixas, metadados e associações de capa em uma chamada ao actor. Mantenha novos campos de metadados compatíveis com os arquivos já gravados.

### Remoção

O app encerra a sessão se a faixa removida for a seleção atual e atualiza a fila e a Biblioteca. O armazenamento move a mídia sem referências para `PendingRemoval` antes do save. Se o save falhar, restaura os arquivos e reverte o contexto. Ao abrir a Biblioteca, reconcilia o diretório com os registros persistidos. Preserve a mídia NSF/NSFE enquanto houver outra faixa que a usa. Quando a última faixa do álbum for removida, limpe os metadados e a capa, e permita que o Catálogo adicione o álbum novamente. Se só parte do álbum sair, mantenha o vínculo necessário para reconhecer que a instalação está incompleta. [Remoção e recuperação](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

## Catálogo

`CatalogConsoles.json` é lido na inicialização e tem versão e schema. As chaves predefinidas são `snes`, `nes`, `megaDrive`, `masterSystem` e `nintendo64`. `snes` e `nes` vêm com `true`. Visibilidade no catálogo e capacidade de importação são decisões independentes. A importação fica habilitada para o console com formato e contêiner validados. Configuração inválida aparece como erro do catálogo e deixa a Biblioteca offline disponível. [Configuração](PlayerKit/Sources/PlayerCatalog/Resources/CatalogConsoles.json) · [Schema](PlayerKit/Sources/PlayerCatalog/Resources/CatalogConsoles.schema.json) · [Consoles e formatos](PlayerKit/Sources/PlayerCatalog/CatalogModels.swift)

### Padrão de leitura do provedor

1. Em `ZopharSource`, consulte o índice por console ou a busca nativa do site com `search`, `search_consoleid` e `page`. Leia `gamelist` e o link de próxima página. Diferencie zero resultados de uma página inesperada.
2. Use `zophar:<caminho-da-página>` como ID. Preserve o caminho fornecido pelo site e o console correto. Títulos repetidos, inclusive no mesmo console, são permitidos.
3. Leia o detalhe ao abrir o jogo. `music_info` fornece metadados, `tracklist` lista as faixas e `mass_download` contém a opção **Download original music files**. Use um ZIP original do host autorizado. Os links individuais de MP3 servem à página do provedor.
4. Faça parsing com libxml2 e XPath em `HTMLDocument`. Converta o resultado para os modelos do módulo e libere a árvore. Mantenha a sessão efêmera, sem cache persistente de HTML, cookies ou credenciais. Carregue uma página por vez, sem varredura ampla. Cancele buscas superadas e troque a página atual após a resposta da busca em curso.

A leitura limita cada HTML a 2 MiB. As sessões têm 30 s para requisição, 120 s para o recurso e limite de duas conexões por host. A política de destino valida HTTPS, host, caminho, redirecionamento e resposta. As páginas usam `www.zophar.net/music/` e os ZIPs originais usam `fi.zophar.net/soundfiles/`. Mantenha os seletores e o mapeamento no provedor. Uma mudança de HTML deve ter uma amostra sintética que reproduza a estrutura em teste. [Leitor e seletores](PlayerKit/Sources/PlayerCatalog/ZopharSource.swift) · [Política de rede](PlayerKit/Sources/PlayerCatalog/CatalogNetwork.swift) · [Acervo Zophar](https://www.zophar.net/music)

### Padrão de download

O fluxo é **Pronto → Baixando → Importando → Disponível offline**, com estado **Interrompido** em caso de erro. Use `URLSessionDownloadDelegate` para progresso real. Com total conhecido, mostre porcentagem e bytes. Com total desconhecido, mostre indicador indeterminado e bytes recebidos. A transferência valida o destino e os limites, move o arquivo temporário antes do retorno do delegado e envia o ZIP ao importador. Remova o ZIP temporário ao concluir a tentativa. Atualize a Biblioteca após o commit.

O app admite uma transferência ativa por vez. A última interrupção pode guardar dados de retomada em memória durante a execução, associados ao mesmo ID e URL do pacote. Quando o iOS fornece esses dados, exponha **Retomar download**. Nos demais casos, exponha **Tentar novamente**. Fechar o detalhe preserva o andamento. A Biblioteca fornece o estado instalado mesmo após relançar. [Estado e coordenação](PlayerKit/Sources/PlayerCatalog/CatalogClient.swift) · [Download e progresso no iOS](https://developer.apple.com/documentation/foundation/urlsessiondownloadtask) · [Retomada no iOS](https://developer.apple.com/documentation/foundation/pausing-and-resuming-downloads)

## Capas do SteamGridDB

O SteamGridDB fornece arte independente das trilhas do Zophar. A configuração usa uma chave pessoal, armazenada no Chaves do iOS em `ArtworkCredentials`. Nunca coloque credenciais em código, amostras, relatórios ou logs. Cancelar a integração remove a chave, interrompe novas consultas e preserva as capas já salvas. [Configurações e Chaves](MagicSquareWaves/ArtworkSettingsView.swift)

1. Depois da atualização da Biblioteca, `PlayerViewModel` enfileira álbuns sem capa e prioriza os recém-adicionados. Ao abrir o app ou salvar uma chave, também considera álbuns existentes. A fila automática processa um por vez e registra as tentativas da sessão em memória para evitar repetir a mesma consulta a cada atualização.
2. `ArtworkMatch` usa título e nome alternativo, normaliza grafia, pontuação, artigos e numerais de forma geral, e usa plataforma e ano quando há informação correspondente no candidato. Uma forma abreviada com prefixo possessivo exige metadados que sustentem o vínculo. Empates seguem para escolha manual. Preserve essa regra para todos os jogos e use títulos específicos apenas como amostras de teste.
3. **Buscar capa** mostra sugestões ordenadas quando a decisão automática é insuficiente. A miniatura aparece conforme a linha entra na tela. Ela é mantida em memória e, quando disponível, a escolha usa a mesma imagem que foi apresentada.
4. O actor `SteamGridDB` consulta `/search/autocomplete/{título}` e `/grids/game/{id}` na API v2. As imagens vêm dos hosts HTTPS permitidos do provedor, sem o token da API e sem redirecionamentos. Aceite imagens estáticas quadradas de 512 ou 1024 pixels. Respostas JSON e miniaturas têm limite de 512 KiB, e o download da imagem original tem limite de 8 MiB.
5. A capa aceita vira um JPEG de até 512 pixels em `Artwork/<sha256-da-identidade-do-álbum>.jpg`. A identidade usa o ID do catálogo ou, para mídia local, jogo, coleção e plataforma. O armazenamento confere se o álbum ainda existe antes de gravar. A Biblioteca e o player reutilizam o arquivo offline. Uma falha de capa deixa a mídia disponível com a arte do console.

[API do SteamGridDB](https://www.steamgriddb.com/api/v2) · [Cliente HTTP](PlayerKit/Sources/PlayerCatalog/SteamGridDB.swift) · [Correspondência](PlayerKit/Sources/PlayerCatalog/ArtworkMatch.swift) · [Fila e apresentação](MagicSquareWaves/PlayerViewModel.swift)

## Áudio e decodificação

SNES e NES/Famicom usam **Game Music Emu 0.6.5**, compilado do código local em `CGME`, com `USE_GME_SPC`, `USE_GME_NSF`, `USE_GME_NSFE` e configuração little-endian. Preserve os avisos e textos de licença da cópia local, incluindo LGPL 2.1 e GPL 2. Os patches em `Music_Emu.cpp` e `Music_Emu.h` dão 64 bits aos contadores de amostras e deixam o fade desativado até configuração explícita. [Seleção de motores](PlayerKit/Sources/CGME/gme_types.h) · [Licença](PlayerKit/Sources/CGME/LICENSE.LGPL-2.1) · [Release do Game Music Emu](https://github.com/libgme/game-music-emu/releases/tag/0.6.5)

`SPCDecoder` abre os bytes, valida o formato e inicia o índice informado, com 0 como padrão. Desliga a duração automática e a detecção de silêncio como fim. Retorna PCM estéreo intercalado de 16 bits a 32 kHz. `AudioPlayback` converte para Float planar e agenda quatro buffers prealocados, cada um com 2.048 frames, por `AVAudioPlayerNode` dentro de `AVAudioEngine`. Mantenha leitura, decodificação e alocação fora da rotina de renderização em tempo real. [Adaptador](PlayerKit/Sources/SPCDecoder/SPCDecoder.swift) · [Saída de áudio](PlayerKit/Sources/PlayerAudio/AudioPlayback.swift)

- **Loop.** Deixe o próprio formato ou a emulação tocar a introdução uma vez e continuar no trecho de loop. Preserve a posição ao pausar e retomar. Uma tag de duração é informativa. Mantenha a emulação contínua, inclusive durante silêncio que o motor não consegue classificar.
- **Fim e erro.** Se o motor confirmar o fim natural, aguarde o último buffer, encerre a reprodução e mantenha a faixa selecionada. A fila avança por ação do usuário. Erro de decodificação encerra a tentativa e gera mensagem acessível.
- **Troca de faixa ou de motor.** Invalide os callbacks da faixa anterior, pare o nó, descarte o decodificador antigo e inicie a nova faixa. `AudioPlayback` protege preenchimento e fim por geração. `PlayerViewModel` confere seu token antes de publicar seleção e tempo. Mantenha o estado visual da reprodução durante a preparação e recuse comandos concorrentes no modelo para evitar que os botões pisquem. Se outro motor exigir um formato PCM diferente, reconecte o grafo fora da renderização. [Estado de transporte](MagicSquareWaves/PlayerViewModel.swift) · [API do Game Music Emu](https://github.com/libgme/game-music-emu/blob/0.6.5/gme.txt)
- **Fila e modo aleatório.** A fila é uma sequência de faixas em memória. Próxima fica indisponível ao fim da fila. Anterior volta ao início da faixa após três segundos ou vai à faixa anterior antes desse ponto, se houver uma. O modo aleatório na tela do álbum inicia uma fila embaralhada. O controle do player preserva a faixa atual e reorganiza as restantes da coleção.

### Áudio em segundo plano e controles do iOS

A sessão usa `AVAudioSession.Category.playback` e o bundle declara `UIBackgroundModes` com `audio`. Sair do primeiro plano preserva a reprodução, e voltar atualiza o tempo da interface. Encaminhe os comandos remotos de reproduzir, pausar, avançar e voltar pelo mesmo modelo usado pelos botões locais. [Declaração de segundo plano](PlayerInfo.plist) · [Sessão de áudio](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playback)

`MPNowPlayingInfoCenter` recebe título, nome do jogo como álbum, tempo, taxa de reprodução e, quando houver capa local legível, `MPMediaItemPropertyArtwork`. Use `MPMediaItemArtwork` com retorno adequado ao tamanho solicitado. Publique de novo se a capa chegar ou mudar durante a sessão, atualizando o tempo quando a faixa estiver tocando. Gere os metadados a partir da faixa corrente para evitar reaproveitar a capa da faixa anterior. [Integração do player](MagicSquareWaves/PlayerViewModel.swift) · [Arte no MediaPlayer](https://developer.apple.com/documentation/mediaplayer/mpmediaitemartwork)

## Guia para novos formatos

| Console | Formato e condição de entrega |
| --- | --- |
| Super Nintendo | SPC implementado e verificado no escopo atual, com GME 0.6.5 e ZIP validado. É a regressão de referência ao estender o player. |
| NES / Famicom | NSF e NSFE implementados com GME, incluindo seleção por índice, armazenamento compartilhado e importação por ZIP. A regressão permanente usa NSF. Ao alterar o núcleo NES, preserve a enumeração, os metadados e a ordem das faixas e valide também um NSFE representativo. [Build de referência do GME](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/CMakeLists.txt#L133) · [NSF](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Nsf_Emu.cpp#L110) · [NSFE](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Nsfe_Emu.cpp#L88) |
| Mega Drive / Genesis e Master System | VGM e VGZ com GME como candidato inicial. Confirme o conjunto de chips da amostra e a variante compilada do YM2612 quando aplicável. Valide por console e conjunto de chips. VGZ é gzip que contém VGM. Limite a expansão e valide a assinatura `Vgm ` e a estrutura do resultado antes de encaminhar ao motor. Use amostras VGM e VGZ equivalentes e verifique áudio, identificação e erro explícito para chips indisponíveis. [Implementação VGM no GME](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Vgm_Emu.cpp) · [Opções de build e chips](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/CMakeLists.txt#L45) |
| Nintendo 64 | USF e miniUSF com USFLIB. Comece com uma prova separada de `lazyusf2` com PSFlib ou núcleo equivalente, fixando revisão, licença e requisitos de build ao escolher. Use os callbacks de arquivo do parser para resolver bibliotecas exclusivamente no conjunto importado, preservando caminhos relativos validados. Um conjunto incompleto deve apresentar o erro e ficar fora da biblioteca reproduzível. Verifique USF avulso, miniUSF completo, biblioteca ausente, referências externas e ciclos. [lazyusf2](https://gitlab.com/kode54/lazyusf2) · [PSFlib](https://github.com/kode54/psflib) |
| Console candidato futuro | Game Boy com GBS continua como proposta. Inclua outros consoles somente após definição de escopo e aceite equivalente. |

### Sequência de implementação

1. **Prove a decodificação.** Fixe a revisão e a origem do motor. Prepare amostras de entrada bem definidas e valide assinatura, metadados, faixa, PCM, loop e fim conforme aplicável. Cheque build para simulador e iPhone antes de integrar um núcleo nativo novo.
2. **Centralize a escolha.** Hoje `LibraryStore` e `AudioPlayback` compartilham `SPCDecoder` para os formatos do GME. Ao introduzir um segundo motor, coloque a escolha compartilhada em `PlayerKit`. A entrada é mídia local validada. O resultado descreve formato, capacidades verificadas, metadados, índice de faixa interna e PCM. Deixe a View lidar com capacidades e estados.
3. **Modele arquivo e faixa.** Preserve a distinção entre digest do arquivo e ID lógico adotada para NSF/NSFE. Mantenha a identidade dos registros existentes e sua associação com o Catálogo e referências futuras de playlists. Se precisar alterar `Track.storageName` ou a persistência, teste a migração com uma Biblioteca instalada.
4. **Ligue os dois caminhos.** Atualize os tipos de documento e o seletor, a política de ZIP, a validação de mídia e a seleção no áudio. Para pacotes que incluem bibliotecas auxiliares, valide o conjunto antes de publicar faixas. Derive agrupamento por jogo dos metadados e preserve o console como atributo próprio.
5. **Ative o que foi comprovado.** Somente marque um formato ou combinação como reproduzível depois de importar, decodificar e reproduzir PCM real, reabrir offline e testar a troca relevante. Separe o sinal de visibilidade no catálogo da capacidade do player. Atualize a matriz com a parte efetivamente verificada.

### Entregas futuras

- **M1** prevê VGM e VGZ, busca local da Biblioteca, histórico, gerenciamento da fila e playlists em pastas. Valide interrupções de áudio e desconexão de fones em aparelho. Playlists devem guardar IDs estáveis das faixas. Remover uma entrada de playlist preserva a mídia.
- **M2** integra Nintendo 64 após a prova de núcleo e do conjunto USF/miniUSF. Registre versões, licenças, consumo e resultados no simulador e no dispositivo.
- **Catálogo e artes** já têm catálogo e download de pacotes SNES/NES e capas via SteamGridDB. Cancelamento explícito e download de trilhas em segundo plano seguem como extensões. Preserve a importação compartilhada e a Biblioteca offline ao fazer essas mudanças.

## Testes e arquivos de referência

### Amostras e resultados esperados

Use amostras sintéticas ou autorizadas, pequenas e reproduzíveis. Para cada amostra nova, registre junto ao teste a origem, o formato real, o que a amostra exercita e o resultado esperado. Se houver pacote ou conjunto de dependências, registre a lista esperada de caminhos relativos. A extensão sozinha é insuficiente para definir o caso.

| Caso | Amostra e verificação |
| --- | --- |
| SPC real com loop | `Super Mario World (EMU)/11a Overworld.spc`. Gere PCM não silencioso, ultrapasse a duração da tag e verifique que a faixa continua sem voltar ao bloco de abertura. |
| Jingle com silêncio | `Super Mario World (EMU)/01 Nintendo Logo.spc`. Verifique que o motor mantém silêncio quando o fim não é identificado e a aplicação pode pausar ou trocar de faixa. |
| SPC avulso sem tags | Derive uma fixture temporária de SPC válido limpando as tags de título e jogo conforme o teste existente. Confirme fallback e deduplicação. |
| ZIP válido e ZIP com avisos | Gere ZIP em memória com miniz, com uma ou mais faixas e nomes determinísticos. Acrescente entrada SPC truncada, áudio indisponível e acessório quando o caso pedir. Confira quantidades, avisos, vínculos de álbum e reabertura. |
| ZIP ou arquivo inválido | Exercite arquivo vazio, truncado, extensão divergente, entrada acima dos limites, pacote aninhado, caminho inválido e CRC inconsistente. Confira a ausência de publicação parcial. |
| NSF com várias faixas | Use `PlayerKit/Tests/PlayerKitTests/Fixtures/game-music-emu-test.nsf`, amostra do GME 0.6.5. O teste altera a contagem no cabeçalho em memória, verifica PCM e reabertura e confirma que a mídia fica até a última faixa ser removida. |
| Exclusão de álbum | Importe um ZIP em um armazenamento temporário, associe uma capa e reabra. Remova as faixas separadamente e verifique a preservação da capa até a última faixa, a limpeza da mídia e dos metadados e a rejeição de uma gravação tardia. |
| HTML do Catálogo | Use HTML sintético no teste do parser. Cubra paginação, página sem resultados, títulos repetidos, filtro por console, metadados do álbum e escolha do ZIP original. |
| Busca de capas | Use respostas JSON simuladas com nomes e anos distintos. Cubra normalização geral, títulos alternativos, conflitos de console e ano, e empates que exigem escolha manual. |
| Migração e falha de gravação | Gere uma Biblioteca antiga em diretório temporário. Abra com o esquema atual e verifique arquivos, IDs e referências. Force uma falha de cópia no meio do lote, confira a reversão e repita após recuperar a condição. |

Os testes fixos estão em [PlayerKitTests.swift](PlayerKit/Tests/PlayerKitTests/PlayerKitTests.swift) e [CatalogTests.swift](PlayerKit/Tests/PlayerKitTests/CatalogTests.swift). Eles usam Swift Testing com `@Test`, `#expect` e `#require`. O helper `withLibrary` cria um diretório temporário único para cada caso e remove os arquivos no final. Mantenha dados sintéticos gerados em memória ou nesse diretório. Se precisar de novas amostras permanentes do pacote, agrupe por formato em `Fixtures/<formato>/`, use nomes descritivos como `two-tracks.nsf` e declare o recurso de teste no manifesto. Preserve os nomes originais das amostras já empacotadas.

A suíte completa do pacote e o teste de interface de reprodução dependem da coleção local `Super Mario World (EMU)`. A suíte verifica a coleção completa de 66 SPCs. Em um clone sem os SPCs, use o subconjunto indicado abaixo para testar catálogo, capas, migração e NSF. Mantenha as amostras locais fora do Git.

### Matriz para a seleção e a troca

Ao acrescentar um caso ao `switch` de formatos, mantenha uma tabela de casos de teste com console, extensão, conteúdo, contêiner, índice e resultado. Cada caso deve produzir um resultado claro, como importado, indisponível ou inválido. Compare as duas portas de entrada do importador quando a mesma mídia puder chegar por Arquivos e pelo Catálogo.

| Entrada de referência | Decisão esperada |
| --- | --- |
| SPC válido avulso, índice interno 0 | Importa e seleciona o motor SPC. O mesmo conteúdo em um ZIP usa a mesma validação de faixa. |
| Arquivo com extensão `.spc` e conteúdo de texto | Inválido. A seleção por extensão é apenas a entrada da validação. |
| ZIP íntegro com SPC, NSF ou NSFE válidos | Importa todas as faixas válidas. Cada faixa interna de NSF ou NSFE recebe um índice e compartilha o arquivo com as demais. |
| ZIP íntegro com SPC válido e NSF inválido | Importa o SPC e registra o erro da entrada NSF. |

- Para **NSF/NSFE**, cubra índice válido e fora da faixa, duas faixas diferentes no mesmo arquivo, reimportação e retorno à faixa anterior.
- Para **VGM/VGZ**, cubra mídia equivalente nos dois formatos, gzip inválido ou acima do limite, identidade do console distinta da extensão e conjunto de chips indisponível.
- Para **USF/miniUSF**, cubra conjunto completo e incompleto e confirme que a mídia só aparece na Biblioteca após a resolução local.
- Para **transporte**, teste A → B → A, pausa e retomada, troca rápida durante buffers pendentes e conclusão obsoleta. A última faixa aceita permanece selecionada e só o motor atual publica posição, fim ou erro. Se houver novo formato de PCM, confira a troca nos dois sentidos. Após adicionar um motor, rode também a regressão do SPC real.

### Níveis de verificação

- **Pacote.** Swift Testing para modelos, parser, importação, persistência, migrações e PCM. Mantenha a suíte padrão reproduzível offline e rode Address Sanitizer ao alterar código nativo, formatos ou parsing.
- **Interface.** XCTest com `accessibilityIdentifier` para ações, esperas por estado e assertivas explícitas sobre o transporte. O [teste de reprodução](PlayerUITests/PlaybackTests.swift) verifica miniplayer oculto na abertura, troca de faixa, pausa e retomada nas duas telas e abertura do alerta de remoção. Para verificar reabertura, mantenha um teste de persistência independente do tempo de inicialização da automação.
- **Fonte ao vivo.** Execute verificações pontuais separadas dos testes determinísticos. Registre provedor, páginas, álbum, progresso, resultado da importação e reabertura. Use uma biblioteca temporária e limpe os arquivos de trabalho.
- **iPhone.** Teste importação pelo app Arquivos, localização da faixa, reprodução, retorno de foco e rótulos com VoiceOver, Dynamic Type, contraste escuro e Reduzir Transparência. Para mídia em segundo plano, confira título, tempo, comandos e capa na tela bloqueada e na Central de Controle. Troque para um álbum sem capa e confirme que a imagem anterior sai. Verifique também interrupção do sistema e desconexão de fones. Registre versão do iOS e modelo.

## Comandos e critério de aceite

Execute na raiz. Se o terminal apontar para as Command Line Tools, selecione o Xcode para o comando ou para a sessão com `DEVELOPER_DIR`. Use caminhos graváveis para produtos intermediários. Os exemplos abaixo usam o Xcode instalado em `/Applications/Xcode.app`.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version

# Subconjunto para um clone sem a coleção SPC local
swift test --package-path PlayerKit --scratch-path /tmp/msw-swift-build \
  --filter 'artwork|catalog|existingLibraryMigrates|nesTracksShare|removalPreservesSharedNES'

# Suíte completa com a coleção SPC local
swift test --package-path PlayerKit --scratch-path /tmp/msw-swift-build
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

Use o UUID retornado por `simctl`. O build genérico de iPhone verifica compilação e ligação. Para instalar em aparelho, selecione a equipe de assinatura e o dispositivo no Xcode. Para relançar o app no simulador, use o `PRODUCT_BUNDLE_IDENTIFIER` do target **Magic Square Waves**. O target **PlayerUITests** tem um identificador próprio. [Configuração do target](<Magic Square Waves.xcodeproj/project.pbxproj>)

### Revisão antes de concluir

- Confira as entradas normais do fluxo. Uma mudança de importação compartilhada vale para Arquivos, Catálogo e coleção inicial naquilo que cada entrada suporta.
- Confira atualização e reabertura com dados anteriores, IDs persistidos e deduplicação. Se houver falha no meio, verifique a reversão e uma nova tentativa.
- Para entrada externa, preserve validação de tipo e assinatura, limites, confinamento de caminhos e tratamento de erros. O código nativo roda no mesmo processo. Valide os bytes antes de chamar a biblioteca C, fixe versões e revise avisos de segurança ao atualizar dependências.
- Verifique a camada de cada regra. Mantenha seletores de HTML e transporte no provedor, ponte C atrás de adaptadores Swift, disco dentro do armazenamento e widgets compostos de estado tipado. Mantenha configurações e schemas correspondentes.
- Rode a validação proporcional à mudança. Um teste com mock confirma apresentação. Decodificação real com uma amostra confirma o motor. Um build genérico confirma compilação. Teste no dispositivo confirma comportamento físico. Registre cada resultado com essa distinção. Mantenha o aceite pendente quando faltar evidência do comportamento anunciado.

### Evidência registrada

| Verificação | Resultado |
| --- | --- |
| Suíte do pacote | 16 testes passaram com a coleção local, incluindo correspondência de capas com respostas simuladas, PCM, NSF com arquivo compartilhado, exclusão, ZIP e migração. A execução anterior com Address Sanitizer cobria 10 testes na v0.4. |
| Compilação do app | O build para simulador passou com a publicação da capa no MediaPlayer e o novo ícone. O Xcode confirmou `AppIcon` como ícone principal do bundle. |
| Transporte no simulador | O XCTest passou no iPhone 18 Pro simulado com iOS 27.2 na revisão anterior do miniplayer. Após ajustar a visibilidade durante a pausa, o teste atualizado compilou com `build-for-testing` e ainda não foi executado. |
| Catálogo ao vivo | Duas páginas de SNES com 200 entradas cada, busca vazia e busca por Chrono Trigger. A transferência reportou progresso e a Biblioteca temporária, ao reabrir, continha 92 faixas e o ID do álbum. |
| Interface do Catálogo | Pendente. O XCTest falhou na inicialização antes de abrir o app em dois simuladores. A segunda tentativa registrou timeout de carregamento de acessibilidade. |
| iPhone físico e SteamGridDB | O usuário confirmou a instalação em iPhone e o funcionamento da busca manual de capas. A busca automática com o filtro atual e a exibição da capa em cada superfície do iOS ainda não têm verificação detalhada registrada. |
| Verificações pendentes | Retomada após interrupção de download, acessibilidade em aparelho, interrupções de áudio e desconexão de fones. |
