# Proteção da main

O workflow executa em todo PR para `main`: o check **Feature branch** reprova origens fora de `feature/`. É necessário executá-lo também para branches inválidas; filtrá-las no gatilho deixaria o check obrigatório pendente. Os demais jobs também executam. O resumo de resultados e arquivos alterados aparece na execução do Actions e em um comentário atualizado no PR, inclusive em caso de falha. O comentário lista arquivos e estatísticas, não descreve semanticamente as alterações.

## Configuração no GitHub

Depois de publicar estes arquivos e executar um PR, um administrador deve:

1. Em **Settings → Code security**, habilitar o dependency graph e, se necessário, GitHub Advanced Security para usar dependency review em repositório privado. Verifique a disponibilidade no plano do repositório.
2. Em **Settings → Branches**, crie uma regra para `main`. Exija PR e desative a exigência de aprovações e de aprovação de code owners. Aplique a regra também a administradores e bloqueie force pushes e exclusões.
3. Exija os checks **Feature branch**, **SwiftLint**, **Dependency review** e **Unit tests**, e exija que a branch esteja atualizada antes do merge. Escolha os checks produzidos por GitHub Actions. Eles aparecem após a primeira execução. Não exija o job de comentário para liberar o merge.
4. Em **Settings → Actions → General**, confirme que Actions está habilitado. O workflow de comentário usa `pull-requests: write` e deve existir na branch padrão para que o evento `workflow_run` o execute. Depois de integrar os arquivos, abra ou atualize um PR e confira o comentário na aba Conversation. PRs anteriores podem precisar de uma nova execução dos checks.
5. Teste um PR de `feature/` e um de outra branch: confirme que os checks são exigidos, que a branch inválida é bloqueada e que push direto não é permitido. Revise permissões de bypass para evitar que os checks sejam ignorados.

O comentário é criado por um workflow separado, após a conclusão dos checks, sem executar código do PR com permissões de escrita. Ele associa o resultado ao commit atual do PR; execuções antigas e associações ambíguas são ignoradas. Falhas ao publicar o comentário aparecem em Actions, no workflow **PR checks comment**.

## Limites dos checks

Todos os testes de `PlayerKit` precisam passar. A coleta de cobertura fica habilitada, mas não há exigência de 100% de cobertura; testes de interface não estão incluídos. SwiftLint usa suas regras padrão e falha em erros, não em avisos. Dependency review verifica vulnerabilidades conhecidas em mudanças de dependências detectadas pelo GitHub; não audita todo o código nem bibliotecas C/C++ incorporadas ao repositório. Configure também alertas de segurança e revisão periódica dessas bibliotecas. A instalação do SwiftLint via Homebrew depende da versão disponível no runner.


Para validar a proteção, abra um PR de uma branch `feature/` com uma alteração de teste e confira os quatro checks e o comentário automático antes do merge.
