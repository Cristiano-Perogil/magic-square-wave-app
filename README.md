# Magic Square Waves

<img src="MagicSquareWaves/Assets.xcassets/AppIcon.appiconset/MoonHeadphones.png" width="96" height="96" alt="Lua crescente verde-água usando fones de ouvido">

Magic Square Waves é um player para iPhone dedicado a trilhas de videogames em formatos de música de console. O app organiza arquivos locais em uma biblioteca, reproduz SPC de Super Nintendo, NSF/NSFE de NES/Famicom, BRSTM/BNS/AST de Nintendo Wii, PSF/miniPSF/FAG/CD-XA de PlayStation e 2SF/mini2SF de Nintendo DS. O app oferece um catálogo para localizar e baixar trilhas públicas do Zophar.

## O que o app oferece

- Biblioteca offline organizada por jogo, com as faixas agrupadas por coleção.
- Playlists editáveis com capas da galeria e seleção por álbum, jogo ou faixa. A criação com IA está em **beta** e usa os jogos instalados, fontes textuais de gameplay e o modelo local da Apple em aparelhos compatíveis.
- Importação de SPC, AST, PSF, XA e 2SF avulsos e de pacotes ZIP e 7z pelo app Arquivos. Faixas que referenciam bibliotecas auxiliares devem vir no mesmo pacote que elas. Um pacote íntegro com faixas inválidas importa as válidas e informa os erros.
- Loop ativado por padrão em álbuns e playlists. Ao fim natural da faixa, o player permanece disponível. Para tocar a próxima automaticamente, ative **Configurações → Reprodução → Avançar ao fim da faixa**. Nas playlists com IA, atingir a duração programada de um momento leva ao seguinte.
- Miniplayer com pausa, retomada e próxima faixa. A tela Agora Reproduzindo inclui faixa anterior e modo aleatório, com controles de mídia também na tela bloqueada e na Central de Controle.
- Catálogo do Zophar com grade de consoles, busca global e busca por console com paginação. SNES, NES, Wii, PlayStation e Nintendo DS vêm habilitados. O detalhe do álbum permanece aberto ao trocar de aba, sem uma nova consulta ao Zophar.
- Capas quadradas opcionais do SteamGridDB na biblioteca, no player e nos controles do iOS. A capa salva fica disponível offline.
- Remoção de faixas e álbuns com confirmação e limpeza da mídia sem referências.

## Requisitos

- Xcode 27.2 ou posterior.
- iOS 26 ou posterior.

## Abrir e executar

1. Abra `Magic Square Waves.xcodeproj` no Xcode.
2. Selecione o esquema **Magic Square Waves** e um simulador ou iPhone.
3. Compile e execute o app.

O projeto usa o pacote Swift local `PlayerKit`, incluído neste repositório. No iPhone físico, selecione sua equipe em **Signing & Capabilities** para instalar a partir do Xcode. Com uma conta gratuita e **Personal Team**, o perfil vale sete dias a partir da emissão. Quando vencer, execute o app novamente pelo Xcode mantendo o mesmo identificador para atualizar a instalação e preservar a biblioteca. [Orientações da Apple para contas de desenvolvedor](https://developer.apple.com/help/account/basics/about-your-developer-account/)

## Testes e pull requests

Com o Xcode selecionado, execute na raiz o mesmo comando de testes do GitHub Actions. A suíte padrão usa SPCs sintéticos gerados em memória e uma amostra NSF versionada. A coleção local **Super Mario World (EMU)** é opcional para o app e para os testes unitários.

```sh
swift test --package-path PlayerKit --enable-code-coverage
```

Abra PRs de uma branch `feature/…` para `main`. O GitHub exige **Feature branch**, **SwiftLint**, **Dependency review** e **Unit tests**. Os resultados aparecem em Actions e em um comentário no PR aberto. A validação de interface no simulador e os testes com os ZIPs originais do Wii são executados à parte. [Guia da validação no GitHub](.github/CONFIGURACAO.md) · [Testes e amostras](SDD_Player_VGM.md#testes-e-arquivos-de-referência)

## Playlists com IA em beta

Em **Playlists → + → Criar com IA**, descreva a experiência com jogos já presentes na biblioteca. A disponibilidade depende do Foundation Models no aparelho. A pesquisa de guias e do catálogo usa internet e consulta pelo título e plataforma. O modelo opera no dispositivo.

Revise as associações sugeridas, ouça prévias e aceite as faixas desejadas antes de continuar para a edição da playlist. As relações confirmadas ficam salvas por álbum e são removidas junto dele. A ordem e a cobertura dependem das fontes encontradas. A identificação automática das músicas e a cronologia podem ter lacunas ou imprecisões. [Fluxo e limitações](SDD_Player_VGM.md#geração-local)

Com **Loop de faixas** ligado, faixas que se repetem ficam na ocorrência atual da playlist até você avançar. A duração sugerida pela cronologia se aplica aos trechos reproduzidos sem loop.

## Capas do SteamGridDB

Em **Configurações → Capas do SteamGridDB**, abra a página da API do SteamGridDB, gere uma chave pessoal e cole-a no campo seguro do app. A chave fica no Chaves do iOS. [Página da API](https://www.steamgriddb.com/profile/preferences/api)

O app prioriza a busca dos álbuns recém-adicionados e tenta preencher capas que faltam na biblioteca. Use **… → Buscar capa** na página do álbum. Quando a correspondência for incerta, a busca mostra sugestões com miniaturas. **Cancelar integração** remove a chave e preserva as capas já baixadas.

## Biblioteca inicial e arquivos de música

O diretório `Super Mario World (EMU)` é reservado para uma coleção local de arquivos SPC que pode ser carregada na primeira abertura. Os SPCs dessa coleção ficam fora do repositório. Para usar uma cópia que você tenha direito de utilizar, coloque seus arquivos nessa pasta antes de compilar. Uma instalação nova sem esses arquivos inicia com a biblioteca vazia e permite importar pelo próprio app.

O catálogo consulta o Zophar para metadados e downloads em ZIP. Para coleções externas, como o 7z original de Tarzan para PlayStation, use **Biblioteca → Importar**. A disponibilidade e os termos dos materiais publicados no catálogo são determinados pelo respectivo site.

Ao baixar um álbum, o app verifica os títulos antes de adicioná-lo à biblioteca. Usa os metadados internos de SPC, NSFE, PSF e 2SF, os índices de playlists M3U para NSF e as referências cadastradas por edição para títulos ainda pendentes. As faixas sem correspondência mantêm seus nomes originais. [Regras e fontes da normalização](SDD_Player_VGM.md#normalização-de-nomes-de-faixas)

Em qualquer álbum da Biblioteca, abra o menu **…** e selecione **Normalizar nomes das faixas**. A consulta verifica os metadados das faixas instaladas e usa uma referência externa quando houver uma edição compatível. Os títulos confirmados são salvos sem baixar a mídia novamente.

### Trilhas de Nintendo Wii

Toque em **Baixar** no detalhe do álbum. O app aceita ZIPs Wii de até **2 GB** e verifica o armazenamento antes da transferência e da importação. O detalhe mostra o progresso e, quando o iOS oferece dados de retomada, o mesmo botão continua o download. Se alguma faixa falhar na importação, abra **Avisos de importação** no detalhe para ver o motivo.

O suporte a AST PCM16 foi validado com as 96 faixas AST de *Super Mario Galaxy*. Se você já importou o álbum e recebeu avisos de AST indisponível, use **Baixar** novamente no catálogo para adicionar as faixas que faltavam ao álbum existente. A opção **Loop de faixas** em Configurações também vale para AST. [Super Mario Galaxy no Zophar](https://www.zophar.net/music/nintendo-wii/super-mario-galaxy)

## Guia de implementação

Antes de modificar o projeto, consulte as regras de escopo, testes e acessibilidade no [guia para agentes](AGENTS.md). O [documento de arquitetura e implementação](SDD_Player_VGM.md) detalha os fluxos, os exemplos por formato e os comandos de validação.

## Estrutura

- [App](MagicSquareWaves/App) compõe o aplicativo. [Pages](MagicSquareWaves/Pages) contém as telas SwiftUI e os controladores de navegação.
- [Domains](MagicSquareWaves/Domains) organiza views, modelos de apresentação, dados e serviços específicos por seção.
- [Shared](MagicSquareWaves/Shared) reúne os componentes reutilizáveis, os tokens de tipografia e cor e as integrações do sistema.
- `PlayerKit/Sources/PlayerDomain/`: modelos de domínio.
- `PlayerKit/Sources/PlayerStorage/`: importação, validação e persistência local.
- Seleção dos motores, decodificação e tratamento de loops em `PlayerKit/Sources/MediaDecoder/`.
- `PlayerKit/Sources/PlayerAudio/`: reprodução de áudio.
- `PlayerKit/Sources/PlayerCatalog/`: contratos de catálogo e capas, adaptadores para Zophar e SteamGridDB e transferência de pacotes. O [SDD](SDD_Player_VGM.md#catálogo) descreve como conectar outra fonte preservando os IDs locais.
- `PlayerKit/Tests/` e `PlayerUITests/`: testes do pacote e da interface.
- [SDD_Player_VGM.md](SDD_Player_VGM.md) reúne arquitetura, padrões de interface, guia para novos formatos, amostras locais e comandos de verificação.

## Licenças

Os componentes de terceiros mantêm os avisos de licença em seus diretórios de origem. Consulte esses arquivos antes de redistribuir o código ou incluí-lo em outro produto.
