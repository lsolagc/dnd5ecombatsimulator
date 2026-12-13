# Hooks deste repositório

Referência humana e de agente para as garantias que rodam fora do modelo. O resumo que todo agente lê está em
[AGENTS.md](../../AGENTS.md) (Garantias por hooks).

## Claude Code

Definidos em [.claude/settings.json](../../.claude/settings.json), scripts em [.claude/hooks/](../../.claude/hooks/).
Ao contrário das skills, executam fora do modelo:

- **Verificação obrigatória** (`Stop` e `SubagentStop` do `task-build`): se o código (`app/ lib/ db/
  config/ test/ bin/ Gemfile*`) mudou no turno e esse estado nunca foi verificado, o hook roda rubocop
  (arquivos `.rb` alterados) e `bin/rails test` de verdade. Vermelho bloqueia **uma vez** por estado,
  com o trecho da falha. Falha de infraestrutura (banco indisponível) não bloqueia, mas avisa.
- **Commit sem evidência** (`PreToolUse` em Bash): qualquer `git ... commit` (inclusive `git -C`,
  `git -c` e `bash -c`) roda a verificação e é negado se não estiver verde.
- **Aprovação antes do build** (`PreToolUse` em `Agent`): o spawn do `task-build` exige a seção
  "Decisões para Veto" no briefing e pergunta ao usuário (`ask`) antes de começar.
- **Revisor que executa** (`SubagentStop` do agente `task-review`, `.claude/agents/task-review.md`): só
  encerra com relatório completo, execução real da suíte, sabotagem comprovada (ou "Sem invariantes:
  <razão>") e o código restaurado. Bloqueia no máximo 2 vezes por revisor.
- **`/okf maintain` automático** (`Stop`): depois de um turno com código novo e verde, pede uma volta
  extra para sincronizar `.okf/` (versão Claude Code do hook do Copilot, com estado próprio). O
  dispatcher único (`stop-dispatch.sh`) roda o gate antes, para não pedir o okf com a suíte vermelha.
- **Retomada** (`SessionStart` em `compact|resume`): reinjeta as garantias e se o estado atual está verificado.
- A evidência (assinatura de conteúdo, comandos, contagem de testes) fica em
  `.git/claude-verify/evidence.json`. Os hooks só negam ou bloqueiam, nunca reescrevem comandos
  (rtk e caveman já reescrevem Bash e reescritas paralelas não são determinísticas).
- **Onde os gates rodam:** se o container `app` do `compose.yaml` está no ar montando este checkout,
  rubocop e `bin/rails test` rodam nele (`docker exec`), com Ruby e banco de teste próprios; agentes
  rodam à mão com `docker compose exec app bin/rails test`. Num worktree o caminho é outro, então
  os gates caem no host.
- **Credenciais do banco de teste (host):** `DND_TEST_USER`/`DND_TEST_PASS` só existem em shell
  interativa (`~/.bashrc`). Sem o container, os hooks usam `bash -ic` quando as variáveis não estão
  no ambiente; agentes que rodam `bin/rails test` à mão devem fazer o mesmo (`bash -ic 'bin/rails test'`).
- **Escape:** iniciar o Claude Code com `CLAUDE_GATE_OFF=1` desliga os dois gates.
- Contornos aceitos (não vale complexidade para fechá-los): editar os scripts por `sed` no Bash,
  `git commit-tree`, alias de git e `--no-verify`. Editar `.claude/hooks/` e `.claude/settings.json`
  pelas ferramentas Edit/Write é negado por `permissions.deny`.

`bin/rails test` deixa os testes de sistema (`test/system`) de fora, então os gates não os rodam; o CI roda
(`bin/rails test test:system`).

## GitHub Copilot

Um hook `agentStop` ([.github/hooks/okf-maintain.json](../../.github/hooks/okf-maintain.json))
força um turno extra pedindo `/okf maintain` quando o turno termina com alterações de código não
commitadas fora de `.okf/`. **Esse hook não roda no Claude Code** (formato de outra ferramenta).
