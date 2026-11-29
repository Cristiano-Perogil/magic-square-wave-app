# Magic Square Waves

Magic Square Waves é um player para iPhone dedicado a trilhas de videogames em formatos de música de console. O app organiza arquivos locais em uma biblioteca, reproduz SPC de Super Nintendo e NSF/NSFE de NES/Famicom e oferece um catálogo para localizar e baixar trilhas públicas do Zophar.

## O que o app oferece

- Biblioteca local organizada por jogo e álbum.
- Importação de SPC, NSF, NSFE e arquivos ZIP pelo app Arquivos, com validação e relatório de itens inválidos.
- Player com controles de faixa anterior/próxima, reprodução aleatória e identificação de faixas já presentes na biblioteca.
- Catálogo com consoles habilitados por configuração, busca global e carregamento paginado de jogos.
- Downloads retomáveis com estado e progresso apresentados pela interface.
- Remoção de faixas e álbuns da biblioteca, incluindo a limpeza dos arquivos associados.

## Requisitos

- Xcode 27.2 ou posterior.
- iOS 26 ou posterior.

## Abrir e executar

1. Abra `Magic Square Waves.xcodeproj` no Xcode.
2. Selecione o esquema **Magic Square Waves** e um simulador ou iPhone.
3. Compile e execute o app.

O projeto usa o pacote Swift local `PlayerKit`, incluído neste repositório. Não é necessário instalar dependências externas para compilar.

## Biblioteca inicial e arquivos de música

O diretório `Super Mario World (EMU)` é reservado para uma coleção local de arquivos SPC que pode ser carregada na primeira abertura. Arquivos de música não são distribuídos neste repositório. Para usar uma coleção que você tenha direito de utilizar, coloque seus arquivos SPC nessa pasta antes de compilar. Sem arquivos nessa pasta, o app inicia com a biblioteca vazia e permite importar arquivos pelo próprio app.

O catálogo consulta o Zophar para metadados e downloads. A disponibilidade e os termos dos materiais publicados no catálogo são determinados pelo respectivo site.

## Estrutura

- `MagicSquareWaves/`: telas SwiftUI e modelo de apresentação do app.
- `PlayerKit/Sources/PlayerDomain/`: modelos de domínio.
- `PlayerKit/Sources/PlayerStorage/`: importação, validação e persistência local.
- `PlayerKit/Sources/PlayerAudio/`: reprodução de áudio.
- `PlayerKit/Sources/PlayerCatalog/`: catálogo e integração com a fonte pública.
- `PlayerKit/Tests/` e `PlayerUITests/`: testes do pacote e da interface.
- `SDD_Player_VGM.md`: especificação de arquitetura, interface, codificação e testes.

## Licenças

Os componentes de terceiros mantêm os avisos de licença em seus diretórios de origem. Consulte esses arquivos antes de redistribuir o código ou incluí-lo em outro produto.
