# Proteção da main

O ruleset ativo **Check Code Quality** se aplica à branch padrão `main`. Ele exige pull request, branch atualizada com a base e os checks **Feature branch**, **SwiftLint**, **Dependency review** e **Unit tests**. O ruleset bloqueia exclusões e force pushes e tem zero aprovações obrigatórias no fluxo padrão. A lista de bypass está vazia.

## Workflows

- **PR checks** roda na abertura, reabertura, edição e atualização de PRs para `main`. O gatilho aceita qualquer branch de origem para que **Feature branch** possa reprovar nomes que não comecem por `feature/`. **Checks summary** lista o resultado dos jobs e os arquivos alterados na execução do Actions. [Workflow de validação](workflows/pr-checks.yml)
- **PR checks comment** roda após a conclusão de **PR checks**. Vincula o SHA e o repositório de origem a um único PR aberto e cria ou atualiza o comentário, com link para a execução e estatísticas por arquivo. Está na branch padrão e usa `pull-requests: write` sem executar código do PR. Falhas de publicação aparecem nesse workflow. [Workflow de comentário](workflows/pr-comment.yml)

Os quatro checks obrigatórios passaram no PR de implantação, que também recebeu o comentário automático. [PR #1](https://github.com/Cristiano-Perogil/magic-square-wave-app/pull/1) · [Execução](https://github.com/Cristiano-Perogil/magic-square-wave-app/actions/runs/46290834185) · [Comentário](https://github.com/Cristiano-Perogil/magic-square-wave-app/pull/1#issuecomment-7259585173)

## Cobertura e análise

- **Unit tests** roda a suíte padrão de `PlayerKit` com `--enable-code-coverage`. As amostras SPC são sintéticas. Os testes de interface e as integrações opcionais com áudio real têm execução própria. [Comandos do SDD](../SDD_Player_VGM.md#comandos-e-critério-de-aceite)
- **SwiftLint** usa as regras padrão e os limites locais para `type_body_length` e `large_tuple`. Erros reprovam o check. A versão vem do Homebrew no runner. [Configuração do SwiftLint](../.swiftlint.yml)
- **Dependency review** reprova vulnerabilidades conhecidas a partir de `low` nas mudanças de dependências reconhecidas pelo GitHub. A revisão das bibliotecas C/C++ incorporadas ao repositório é feita separadamente. Em repositórios privados, confira os pré-requisitos do plano e do grafo de dependências em **Settings → Code security**.
- O ruleset configura **GitHub Code Quality** para bloquear achados com severidade de erro. A regra de cobertura tem mínimo de 90% das linhas e queda máxima configurada em 100 pontos percentuais. O YAML gera a cobertura no runner. Aplicar o limite aos PRs depende do envio de um relatório ao Code Quality, etapa ausente no workflow atual. [Como o GitHub aplica limites de cobertura](https://docs.github.com/en/code-security/how-tos/maintain-quality-code/restrict-code-coverage)

## Manutenção

Em **Settings → Rulesets**, edite o ruleset existente para alinhar os checks obrigatórios quando o nome de um job mudar. Mantenha **Checks summary** e **PR checks comment** como relatórios. Ao alterar permissões ou gatilhos, confira em um PR de `feature/` os checks e o comentário na aba Conversation. Para validar a regra de nomenclatura, confira que o check **Feature branch** registra uma falha em um PR de outra branch.
