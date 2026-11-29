# Magic Square Waves

<img src="MagicSquareWaves/Assets.xcassets/AppIcon.appiconset/MoonHeadphones.png" width="96" height="96" alt="Lua crescente verde-água usando fones de ouvido">

Magic Square Waves é um player para iPhone dedicado a trilhas de videogames em formatos de música de console. O app organiza arquivos locais em uma biblioteca, reproduz SPC de Super Nintendo e NSF/NSFE de NES/Famicom e oferece um catálogo para localizar e baixar trilhas públicas do Zophar.

## O que o app oferece

- Biblioteca offline organizada por jogo, com as faixas agrupadas por coleção.
- Importação de SPC avulso e de ZIP com SPC, NSF ou NSFE pelo app Arquivos. Um ZIP íntegro com faixas inválidas importa as válidas e informa os erros.
- Miniplayer com pausa, retomada e próxima faixa. A tela Agora Reproduzindo inclui faixa anterior e modo aleatório, com controles de mídia também na tela bloqueada e na Central de Controle.
- Catálogo do Zophar com grade de consoles, busca global e listas paginadas. SNES e NES vêm habilitados. Os downloads mostram progresso e permitem retomar quando o iOS oferece dados de retomada.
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

## Capas do SteamGridDB

Em **Configurações → Capas do SteamGridDB**, abra a página da API do SteamGridDB, gere uma chave pessoal e cole-a no campo seguro do app. A chave fica no Chaves do iOS. [Página da API](https://www.steamgriddb.com/profile/preferences/api)

O app prioriza a busca dos álbuns recém-adicionados e tenta preencher capas que faltam na biblioteca. Use **… → Buscar capa** na página do álbum. Quando a correspondência for incerta, a busca mostra sugestões com miniaturas. **Cancelar integração** remove a chave e preserva as capas já baixadas.

## Biblioteca inicial e arquivos de música

O diretório `Super Mario World (EMU)` é reservado para uma coleção local de arquivos SPC que pode ser carregada na primeira abertura. Os SPCs dessa coleção ficam fora do repositório. Para usar uma cópia que você tenha direito de utilizar, coloque seus arquivos nessa pasta antes de compilar. Uma instalação nova sem esses arquivos inicia com a biblioteca vazia e permite importar pelo próprio app.

O catálogo consulta o Zophar para metadados e downloads. A disponibilidade e os termos dos materiais publicados no catálogo são determinados pelo respectivo site.

## Estrutura

- `MagicSquareWaves/`: telas SwiftUI e modelo de apresentação do app.
- `PlayerKit/Sources/PlayerDomain/`: modelos de domínio.
- `PlayerKit/Sources/PlayerStorage/`: importação, validação e persistência local.
- `PlayerKit/Sources/PlayerAudio/`: reprodução de áudio.
- `PlayerKit/Sources/PlayerCatalog/`: catálogo Zophar e cliente da API de capas do SteamGridDB.
- `PlayerKit/Tests/` e `PlayerUITests/`: testes do pacote e da interface.
- [SDD_Player_VGM.md](SDD_Player_VGM.md) reúne arquitetura, padrões de interface, guia para novos formatos, amostras locais e comandos de verificação.

## Licenças

Os componentes de terceiros mantêm os avisos de licença em seus diretórios de origem. Consulte esses arquivos antes de redistribuir o código ou incluí-lo em outro produto.
