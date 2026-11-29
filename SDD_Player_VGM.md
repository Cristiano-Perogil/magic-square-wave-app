# SDD v0.4 — Magic Square Waves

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
| Decodificação, loop ou troca de faixa | [Áudio e decodificação](#áudio-e-decodificação) |
| Incluir um console ou motor | [Guia para novos formatos](#guia-para-novos-formatos) |
| Preparar amostras e validar uma entrega | [Testes e arquivos de referência](#testes-e-arquivos-de-referência) |

## Produto e estado atual

App pessoal nativo para iPhone, com interface em português e reprodução pela Biblioteca offline. O mínimo é **iOS 26.0**. O iPhone de referência informado usa **iOS 27.2**. A ferramenta usada nos builds e testes registrados é **Xcode 27.2**. O escopo atual de uso é local, sem publicação na App Store. MP3, AAC e ROMs completas ficam fora do escopo.

| Área | Estado atual |
| --- | --- |
| Biblioteca | Importa SPC avulso e ZIP com SPC pelo app Arquivos. Exibe a coleção local e permite tocar, pausar e retomar. |
| Catálogo | Zophar’s Domain ativo para uso individual. Consulta por console, busca paginada, detalhes e download de ZIP com SPC sob ação do usuário. |
| Playlists e Configurações | Abas com estados iniciais. |
| Reprodução | Em primeiro plano, com miniplayer e Agora Reproduzindo. A troca de faixa é manual. |
| Formatos adicionais | NES, Sega e Nintendo 64 são os próximos trabalhos descritos neste documento. O catálogo pode exibir esses consoles quando habilitados no JSON. |

A primeira abertura importa as **66 faixas** de [Super Mario World (EMU)](<Super Mario World (EMU)>). **Overworld** fica selecionada e aguarda o comando Reproduzir. Esse caso é a referência para verificar a reabertura da Biblioteca.

## Arquitetura

O repositório tem um app SwiftUI no Xcode e um pacote Swift local. O app usa Swift 6. O manifesto de `PlayerKit` usa Swift Tools 6.2, C++17 e plataformas iOS 26 e macOS 26. macOS é usado para testar o pacote. A composição cria uma única instância de `LibraryStore`, compartilhada pelo player e pelo catálogo. [Projeto Xcode](<Magic Square Waves.xcodeproj/project.pbxproj>) · [Manifesto](PlayerKit/Package.swift) · [Composição](MagicSquareWaves/MyApp.swift)

| Camada | Responsabilidade e dependências atuais |
| --- | --- |
| App SwiftUI | `ContentView` organiza abas e fluxos. `PlayerViewModel` é `@MainActor @Observable` e coordena a Biblioteca e o player. As telas do Catálogo recebem `CatalogClient`. |
| `PlayerDomain` | Tipos de valor `Track` e `ImportReport`, em Swift puro. [Domínio](PlayerKit/Sources/PlayerDomain/Track.swift) |
| `PlayerStorage` | O actor `LibraryStore` serializa acesso a disco e SwiftData, staging, importação, deduplicação e migração. Usa `PlayerDomain`, `SPCDecoder` e `CMiniz`. [Biblioteca](PlayerKit/Sources/PlayerStorage/LibraryStore.swift) |
| `SPCDecoder` | Adaptador Swift que valida SPC, possui a instância de `CGME` e gera PCM. [Decodificador](PlayerKit/Sources/SPCDecoder/SPCDecoder.swift) |
| `PlayerAudio` | O actor `AudioPlayback` possui a instância do decodificador em uso, o `AVAudioEngine` e seus buffers. Hoje depende de `SPCDecoder`. [Áudio](PlayerKit/Sources/PlayerAudio/AudioPlayback.swift) |
| `PlayerCatalog` | `CatalogClient` é `@MainActor @Observable` e expõe dados e estado do catálogo. Internamente usa `ZopharSource`, `CatalogTransfer` e `LibraryStore`. [Fachada](PlayerKit/Sources/PlayerCatalog/CatalogClient.swift) |
| C e C++ locais | `CGME` contém o subconjunto do Game Music Emu para SPC. `CMiniz` lê ZIP. Os headers públicos ficam junto ao alvo que possui a ponte. [Alvos e dependências](PlayerKit/Package.swift) |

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
| Biblioteca | Grade adaptável por jogo. Em tamanhos de acessibilidade do Dynamic Type, use uma coluna. Abra as faixas do jogo agrupadas por coleção. Mantenha a ação **Importar** na barra e feedback de carregamento, vazio e relatório de importação. |
| Miniplayer | Acessório inferior das abas quando há faixa selecionada. Mostra capa de fallback, faixa e jogo quando houver espaço. A área de abrir Agora Reproduzindo e a ação Reproduzir/Pausar são controles separados. |
| Agora Reproduzindo | Folha com arte, faixa, jogo, tempo decorrido e controle de transporte. Para SPC, mostra **Reprodução contínua**. Posicione o foco no título ao abrir e devolva o foco ao miniplayer ao fechar. Avanço na linha do tempo exige uma capacidade de busca verificada. |
| Catálogo | Nota inicial de atribuição ligada à fonte. Lista de consoles com SF Symbols e estado selecionado. Busca nativa no console ativo. Exiba título, console e formato, além de ano, título alternativo e desenvolvedora quando disponíveis. Use paginação e estados de carregamento, vazio, erro e nova tentativa. |
| Detalhe de jogo no Catálogo | Navegação empilhada com voltar padrão no topo. Mostre metadados e lista de faixas. Use `safeAreaInset` no rodapé com ações na vertical. **Adicionar à biblioteca** usa `.glassProminent` e **Fechar** usa `.glass`. O botão primário informa o estado, incluindo **Na biblioteca**, **Retomar download** ou **Tentar novamente**, conforme o caso. Fechar a tela deixa a transferência em andamento. |
| Playlists e Configurações | Preserve os estados iniciais até que a funcionalidade correspondente esteja disponível. |

Use textos orientados à ação, rótulos e valores acessíveis para controles por ícone e indicadores de estado que funcionem também sem cor. Oculte a arte decorativa do VoiceOver. Preserve os identificadores dos testes de interface ao mexer nos controles, como `mini-player-transport`, `open-now-playing`, `now-playing-transport`, `playback-elapsed`, `catalog-add-to-library` e `catalog-close-album`. [Abas e Biblioteca](MagicSquareWaves/ContentView.swift) · [Agora Reproduzindo](MagicSquareWaves/NowPlayingView.swift) · [Lista do Catálogo](MagicSquareWaves/CatalogView.swift) · [Detalhe do Catálogo](MagicSquareWaves/CatalogAlbumView.swift)

A ordem de arte para uma futura integração é capa do álbum, capa do jogo e ilustração do console. Hoje o player usa `ConsoleCover` baseado em SF Symbols. Mantenha a fonte de artes independente da fonte de trilhas. [Componentes nativos de SwiftUI](https://developer.apple.com/videos/play/wwdc2025/323/)

## Importação e persistência

| Entrada normal | Caminho |
| --- | --- |
| App Arquivos | `ContentView.fileImporter` → `PlayerViewModel.importFiles` → `LibraryStore.importFile`. O tipo importado de SPC está em `PlayerInfo.plist`. |
| Catálogo | `CatalogClient.download` ou `resume` → `CatalogTransfer` → `LibraryStore.importCatalogArchive`. O ID e o título chegam da fachada do catálogo. |
| Coleção inicial | `PlayerViewModel.load` → `LibraryStore.seedIfNeeded` com os SPC do bundle. O marcador local registra quando a coleção inicial foi importada. |

As entradas convergem para a mesma validação de faixas e a mesma gravação. A importação por URL coordena leitura com `NSFileCoordinator`, usa acesso de segurança quando fornecido pelo seletor e limita a cópia para staging. A extensão é normalizada para minúsculas. O decodificador confirma o conteúdo e gera um pequeno bloco de PCM antes de a faixa ser admitida. [Tipos de documento](PlayerInfo.plist) · [Implementação da importação](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

- **SPC avulso.** `SPCDecoder` confere a assinatura `SNES-SPC700 Sound File Data` e aceita de `0x10180` bytes até 4 MiB.
- **ZIP.** `ZIPTracks` usa miniz 3.1.0 para validar cabeçalhos, estrutura, caminhos e CRC antes do commit. Um ZIP íntegro com SPC inválido ou áudio indisponível preserva as faixas válidas e lista avisos. Acessórios desconhecidos são ignorados. Um ZIP inseguro, corrompido ou acima dos limites falha por inteiro. Compactados aninhados, links simbólicos, caminhos fora do conjunto e nomes de entrada que colidem após normalização Unicode e de caixa são rejeitados. Um `.vgz` identificado como gzip é relatado como áudio indisponível. O aceite exige pelo menos uma faixa válida.
- **Limites.** 32 MiB por ZIP, 64 MiB expandidos, 8 MiB por entrada e 512 entradas. Mantenha manifesto versionado, schema e validação no código coerentes. [Manifesto de limites](PlayerKit/Sources/PlayerStorage/Resources/ImportLimits.json) · [Schema](PlayerKit/Sources/PlayerStorage/Resources/ImportLimits.schema.json) · [Validador ZIP](PlayerKit/Sources/PlayerStorage/ZIPTracks.swift) · [miniz 3.1.0](https://github.com/richgel999/miniz/releases/tag/3.1.0)
- **Metadados.** Use tags válidas antes de nomes de fallback. Título ausente usa nome do arquivo sem extensão. Jogo ausente usa o nome da coleção, quando disponível, ou **Sem jogo identificado** para SPC avulso. A coleção usa o nome do ZIP local ou o título fornecido pelo catálogo. Exiba nomes externos como texto e derive nomes de armazenamento da identidade interna.

O padrão atual usa `Application Support/MagicSquareWaves`, com `Library.store`, arquivos `Tracks/<sha256>.spc` e staging temporário em `Staging/<UUID>/Import`. No SPC atual, o digest identifica tanto o arquivo quanto a faixa. Reimportar os mesmos bytes mantém uma só cópia. A gravação combina arquivos com escrita atômica e um save SwiftData. Se o lote falhar, reverta o contexto e remova os arquivos novos criados nessa tentativa. Preserve a limpeza de staging e de arquivos órfãos na abertura. [Armazenamento e commit](PlayerKit/Sources/PlayerStorage/LibraryStore.swift)

`LibrarySchema` 1.0.0 tem `TrackRecord`. `CatalogLibrarySchema` 1.1.0 conserva esse registro e acrescenta `CatalogRecord` com ID externo, IDs das faixas e avisos. `LibraryMigrations` usa migração leve. O commit vincula o álbum inclusive quando um digest já existe. O Catálogo só reconhece o álbum instalado quando seus registros e arquivos estão presentes. A coleção inicial é ligada ao ID conhecido de Super Mario World. Para o próximo esquema, preserve os IDs já usados e acrescente a verificação da migração a partir da versão anterior. [Esquemas e migração](PlayerKit/Sources/PlayerStorage/LibraryStore.swift) · [Teste de migração](PlayerKit/Tests/PlayerKitTests/CatalogTests.swift)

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

## Áudio e decodificação

O SNES usa **Game Music Emu 0.6.5**, compilado do código local em `CGME`, com `USE_GME_SPC` e configuração little-endian. Preserve os avisos e textos de licença da cópia local, incluindo LGPL 2.1 e GPL 2. Os patches em `Music_Emu.cpp` e `Music_Emu.h` dão 64 bits aos contadores de amostras e deixam o fade desativado até configuração explícita. [Seleção de motores](PlayerKit/Sources/CGME/gme_types.h) · [Licença](PlayerKit/Sources/CGME/LICENSE.LGPL-2.1) · [Release do Game Music Emu](https://github.com/libgme/game-music-emu/releases/tag/0.6.5)

`SPCDecoder` abre os bytes validados, inicia a faixa interna 0 e desliga a duração automática e a detecção de silêncio como fim. Retorna PCM estéreo intercalado de 16 bits a 32 kHz. `AudioPlayback` converte para Float planar e agenda quatro buffers prealocados, cada um com 2.048 frames, por `AVAudioPlayerNode` dentro de `AVAudioEngine`. Mantenha leitura, decodificação e alocação fora da rotina de renderização em tempo real. No iOS, a sessão de áudio usa `.playback`. [Adaptador SPC](PlayerKit/Sources/SPCDecoder/SPCDecoder.swift) · [Saída de áudio](PlayerKit/Sources/PlayerAudio/AudioPlayback.swift) · [Sessão de áudio](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playback)

- **Loop.** Deixe o próprio formato ou a emulação tocar a introdução uma vez e continuar no trecho de loop. Preserve a posição ao pausar e retomar. Uma tag de duração é informativa. Mantenha a emulação contínua, inclusive durante silêncio que o motor não consegue classificar.
- **Fim e erro.** Se o motor confirmar o fim natural, aguarde o último buffer, encerre a reprodução e mantenha a faixa selecionada. A fila avança por ação do usuário. Erro de decodificação encerra a tentativa e gera mensagem acessível.
- **Troca de faixa ou de motor.** Invalide os callbacks da faixa anterior, pare o nó, descarte o decodificador antigo e inicie a nova faixa. `AudioPlayback` protege preenchimento e fim por geração. `PlayerViewModel` confere seu token antes de atualizar seleção e tempo. Ao estender motores, respeite o formato PCM já negociado ou reconecte o grafo fora da renderização quando o formato precisar mudar. [Estado de transporte](MagicSquareWaves/PlayerViewModel.swift) · [API do Game Music Emu](https://github.com/libgme/game-music-emu/blob/0.6.5/gme.txt)

## Guia para novos formatos

| Console | Formato e condição de entrega |
| --- | --- |
| Super Nintendo | SPC implementado e verificado no escopo atual, com GME 0.6.5 e ZIP validado. É a regressão de referência ao estender o player. |
| NES / Famicom | NSF e NSFE com GME. Consulte o CMake e os includes dos adaptadores na revisão fixada para incluir as fontes NES comuns e o adaptador NSFE. Confira `NESM` seguido de `0x1A` em NSF e `NSFE` em NSFE antes de validar a estrutura completa. Verifique enumeração de faixas internas e seleção por índice. Exercite pelo menos duas faixas do mesmo arquivo e mantenha a ordem e os nomes que a fonte disponibilizar. [Build de referência do GME](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/CMakeLists.txt#L133) · [NSF](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Nsf_Emu.cpp#L110) · [NSFE](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Nsfe_Emu.cpp#L88) |
| Mega Drive / Genesis e Master System | VGM e VGZ com GME como candidato inicial. Confirme o conjunto de chips da amostra e a variante compilada do YM2612 quando aplicável. Valide por console e conjunto de chips. VGZ é gzip que contém VGM. Limite a expansão e valide a assinatura `Vgm ` e a estrutura do resultado antes de encaminhar ao motor. Use amostras VGM e VGZ equivalentes e verifique áudio, identificação e erro explícito para chips indisponíveis. [Implementação VGM no GME](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/Vgm_Emu.cpp) · [Opções de build e chips](https://github.com/libgme/game-music-emu/blob/0.6.5/gme/CMakeLists.txt#L45) |
| Nintendo 64 | USF e miniUSF com USFLIB. Comece com uma prova separada de `lazyusf2` com PSFlib ou núcleo equivalente, fixando revisão, licença e requisitos de build ao escolher. Use os callbacks de arquivo do parser para resolver bibliotecas exclusivamente no conjunto importado, preservando caminhos relativos validados. Um conjunto incompleto deve apresentar o erro e ficar fora da biblioteca reproduzível. Verifique USF avulso, miniUSF completo, biblioteca ausente, referências externas e ciclos. [lazyusf2](https://gitlab.com/kode54/lazyusf2) · [PSFlib](https://github.com/kode54/psflib) |
| Console candidato futuro | Game Boy com GBS continua como proposta. Inclua outros consoles somente após definição de escopo e aceite equivalente. |

### Sequência de implementação

1. **Prove a decodificação.** Fixe a revisão e a origem do motor. Prepare amostras de entrada bem definidas e valide assinatura, metadados, faixa, PCM, loop e fim conforme aplicável. Cheque build para simulador e iPhone antes de integrar um núcleo nativo novo.
2. **Centralize a escolha.** Hoje `LibraryStore` e `AudioPlayback` usam `SPCDecoder` diretamente. Ao integrar o segundo formato, extraia a escolha compartilhada dentro de `PlayerKit`. A entrada é mídia local validada. O resultado descreve formato, capacidades verificadas, metadados, índice de faixa interna e PCM. Preserve o adaptador SPC. Deixe a View lidar com capacidades e estados.
3. **Modele arquivo e faixa.** Antes de aceitar um arquivo com várias faixas internas, separe o digest do arquivo do ID lógico da faixa. Use uma identidade estável que inclua o índice quando necessário. Mantenha a associação anterior de SPC com catálogo e com referências futuras de playlists. Migre `Track.storageName` e os registros juntos quando a extensão deixar de ser exclusivamente SPC.
4. **Ligue os dois caminhos.** Atualize os tipos de documento e o seletor, a política de ZIP, a validação de mídia e a seleção no áudio. Para pacotes que incluem bibliotecas auxiliares, valide o conjunto antes de publicar faixas. Derive agrupamento por jogo dos metadados e preserve o console como atributo próprio.
5. **Ative o que foi comprovado.** Somente marque um formato ou combinação como reproduzível depois de importar, decodificar e reproduzir PCM real, reabrir offline e testar a troca relevante. Separe o sinal de visibilidade no catálogo da capacidade do player. Atualize a matriz com a parte efetivamente verificada.

### Entregas futuras

- **M1** traz NSF, NSFE, VGM e VGZ, busca local da Biblioteca, histórico, fila e playlists em pastas. Inclui prova de interrupções, desconexão de fones e reprodução em segundo plano com os controles do sistema. Playlists guardam IDs estáveis das faixas. Remover uma entrada preserva a mídia.
- **M2** integra Nintendo 64 após a prova de núcleo e do conjunto USF/miniUSF. Registre versões, licenças, consumo e resultados no simulador e no dispositivo.
- **Catálogo e artes** já têm a primeira entrega de catálogo e download para SPC. Cancelamento explícito, download em segundo plano e capas remotas ficam como extensões. Preserve a importação compartilhada e a Biblioteca offline ao fazer essas mudanças.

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
| HTML do Catálogo | Use HTML sintético no teste do parser. Cubra paginação, página sem resultados, títulos repetidos, filtro por console, metadados do álbum e escolha do ZIP original. |
| Migração e falha de gravação | Gere uma Biblioteca antiga em diretório temporário. Abra com o esquema atual e verifique arquivos, IDs e referências. Force uma falha de cópia no meio do lote, confira a reversão e repita após recuperar a condição. |

Os testes fixos estão em [PlayerKitTests.swift](PlayerKit/Tests/PlayerKitTests/PlayerKitTests.swift) e [CatalogTests.swift](PlayerKit/Tests/PlayerKitTests/CatalogTests.swift). Eles usam Swift Testing com `@Test`, `#expect` e `#require`. O helper `withLibrary` cria um diretório temporário único para cada caso e remove os arquivos no final. Mantenha dados sintéticos gerados em memória ou nesse diretório. Se precisar de novas amostras permanentes do pacote, agrupe por formato em `Fixtures/<formato>/`, use nomes descritivos como `two-tracks.nsf` e declare o recurso de teste no manifesto. Preserve os nomes originais das amostras já empacotadas.

### Matriz para a seleção e a troca

Ao acrescentar um caso ao `switch` de formatos, mantenha uma tabela de casos de teste com console, extensão, conteúdo, contêiner, índice e resultado. Cada caso deve produzir um resultado claro, como importado, indisponível ou inválido. Compare as duas portas de entrada do importador quando a mesma mídia puder chegar por Arquivos e pelo Catálogo.

| Entrada de referência | Decisão esperada |
| --- | --- |
| SPC válido avulso, índice interno 0 | Importa e seleciona o motor SPC. O mesmo conteúdo em um ZIP usa a mesma validação de faixa. |
| Arquivo com extensão `.spc` e conteúdo de texto | Inválido. A seleção por extensão é apenas a entrada da validação. |
| ZIP íntegro com SPC válido e NSF, na versão atual | Importa o SPC e informa formato indisponível para a entrada NSF. |

- Para **NSF/NSFE**, cubra índice válido e fora da faixa, duas faixas diferentes no mesmo arquivo, reimportação e retorno à faixa anterior.
- Para **VGM/VGZ**, cubra mídia equivalente nos dois formatos, gzip inválido ou acima do limite, identidade do console distinta da extensão e conjunto de chips indisponível.
- Para **USF/miniUSF**, cubra conjunto completo e incompleto e confirme que a mídia só aparece na Biblioteca após a resolução local.
- Para **transporte**, teste A → B → A, pausa e retomada, troca rápida durante buffers pendentes e conclusão obsoleta. A última faixa aceita permanece selecionada e só o motor atual publica posição, fim ou erro. Se houver novo formato de PCM, confira a troca nos dois sentidos. Após adicionar um motor, rode também a regressão do SPC real.

### Níveis de verificação

- **Pacote.** Swift Testing para modelos, parser, importação, persistência, migrações e PCM. Mantenha a suíte padrão reproduzível offline e rode Address Sanitizer ao alterar código nativo, formatos ou parsing.
- **Interface.** XCTest com `accessibilityIdentifier` para ações, esperas por estado e assertivas explícitas sobre o transporte. [Teste de reprodução](PlayerUITests/PlaybackTests.swift) cobre abrir, tocar, pausar, retomar e fechar. Para verificar reabertura, mantenha um teste de persistência independente do tempo de inicialização da automação.
- **Fonte ao vivo.** Execute verificações pontuais separadas dos testes determinísticos. Registre provedor, páginas, álbum, progresso, resultado da importação e reabertura. Use uma biblioteca temporária e limpe os arquivos de trabalho.
- **iPhone.** Teste importação pelo app Arquivos, localização da faixa, reprodução, retorno de foco e rótulos com VoiceOver, Dynamic Type, contraste escuro e Reduzir Transparência. Para entregas de áudio em segundo plano, valide interrupção do sistema, desconexão de fones, bloqueio de tela e comandos externos. Registre versão do iOS e modelo.

## Comandos e critério de aceite

Execute na raiz. Se o terminal apontar para as Command Line Tools, selecione o Xcode para o comando ou para a sessão com `DEVELOPER_DIR`. Use caminhos graváveis para produtos intermediários. Os exemplos abaixo usam o Xcode instalado em `/Applications/Xcode.app`.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version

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

Use o UUID retornado por `simctl`. O build genérico de iPhone verifica compilação e ligação. Instalar em aparelho requer assinatura. Para relançamento direto no simulador, o bundle ID atual do app é `devplaceholder.E96CJ5SC.Magic-Square-Waves`. [Configuração do target](<Magic Square Waves.xcodeproj/project.pbxproj>)

### Revisão antes de concluir

- Confira as entradas normais do fluxo. Uma mudança de importação compartilhada vale para Arquivos, Catálogo e coleção inicial naquilo que cada entrada suporta.
- Confira atualização e reabertura com dados anteriores, IDs persistidos e deduplicação. Se houver falha no meio, verifique a reversão e uma nova tentativa.
- Para entrada externa, preserve validação de tipo e assinatura, limites, confinamento de caminhos e tratamento de erros. O código nativo roda no mesmo processo. Valide os bytes antes de chamar a biblioteca C, fixe versões e revise avisos de segurança ao atualizar dependências.
- Verifique a camada de cada regra. Mantenha seletores de HTML e transporte no provedor, ponte C atrás de adaptadores Swift, disco dentro do armazenamento e widgets compostos de estado tipado. Mantenha configurações e schemas correspondentes.
- Rode a validação proporcional à mudança. Um teste com mock confirma apresentação. Decodificação real com uma amostra confirma o motor. Um build genérico confirma compilação. Teste no dispositivo confirma comportamento físico. Registre cada resultado com essa distinção. Mantenha o aceite pendente quando faltar evidência do comportamento anunciado.

### Evidência registrada até a v0.4

| Verificação | Resultado |
| --- | --- |
| Suíte do pacote e Address Sanitizer | Dez testes passaram com Xcode 27.2, incluindo SPC real, ZIP e CRC, reversão, deduplicação, associação de álbum, parser e migração. |
| Compilação do app | Builds para iPhone arm64 e simulador passaram. |
| Reprodução do M0 no simulador | XCTest passou no iPhone 18 Pro simulado com iOS 27.2 para reprodução, pausa, retomada e retorno ao miniplayer. Um relançamento direto mostrou a Biblioteca com as 66 faixas. A tentativa de combinar reprodução e relançamento no mesmo teste atingiu o limite de espera na tela inicial. |
| Catálogo ao vivo | Duas páginas de SNES com 200 entradas cada, busca vazia e busca por Chrono Trigger. A transferência reportou progresso e a Biblioteca temporária, ao reabrir, continha 92 faixas e o ID do álbum. |
| Interface do Catálogo | Pendente. O XCTest falhou na inicialização antes de abrir o app em dois simuladores. A segunda tentativa registrou timeout de carregamento de acessibilidade. |
| Testes no iPhone físico | Pendentes para importação pelo app Arquivos, reprodução e acessibilidade. A sessão de validação detectou apenas simuladores. A retomada de um download interrompido permanece como cenário de validação de rede. |

## Atualização NES

O catálogo exibe consoles em grade e abre jogos em uma página por console. A busca consulta todos os consoles habilitados. NSF e NSFE usam o Game Music Emu e compartilham o arquivo entre faixas internas identificadas pelo digest e índice. O teste NSF usa uma cópia do arquivo de teste do Game Music Emu 0.6.5, com a contagem de faixas alterada em memória para validar a persistência e seleção por índice.
