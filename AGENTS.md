# Contexto do Projeto

D&D Combat Simulator: projeto Rails 8 (ERB + Bootstrap, PostgreSQL) para modelar personagens de D&D 5e
e simular combates entre equipes, medindo taxa de vitória, duração e impacto de mecânicas.

## Leitura obrigatória antes de qualquer tarefa

- [README.md](README.md) — visão geral, stack e setup.
- [.okf/index.md](.okf/index.md) — bundle de conhecimento (OKF), ponto de entrada.
- [.okf/architecture/overview.md](.okf/architecture/overview.md) — arquitetura geral.

## Pontos críticos de arquitetura

- `Combat::Simulator` é o orquestrador de combate oficial e único (o antigo `EncounterService` foi
  removido em 2026-10-11), com `Combat::GambitPolicy` (escolha por gambits) e `Combat::TurnExecutor` (o turno
  de um ator). Ver [.okf/architecture/combat-simulator.md](.okf/architecture/combat-simulator.md).
- Mecânica nova (habilidades, magias, efeitos) entra pelo pipeline `Combat::*` (ações, resolução de
  efeitos, execução estruturada), chamado pelo simulador.
  Ver [.okf/architecture/combat-effect-pipeline.md](.okf/architecture/combat-effect-pipeline.md).

## Design system
- Antes de mexer em views ou estilos, leia docs/design-system/README.md.
- Tokens: docs/design-system/tokens.json.
- Guia de cada componente: docs/design-system/components/<Nome>/README.md. O preview.html de cada um
  é a referência visual; o bundle.css é só para os previews (no app, use Bootstrap 5.3 + application.scss).

## Comandos

```bash
bundle install && yarn install
bin/rails db:create db:migrate
./bin/dev                    # servidor local

bin/rails test               # suíte completa
bin/rails test test/models
bin/rails test test/services
bin/rails test test/integration

bundle exec rubocop          # lint (Omakase Ruby style)
```

## Convenções

- Estilo Ruby: Rubocop Omakase (`.rubocop.yml`), não introduzir regras próprias sem necessidade.
- Preferir alterações cirúrgicas; não tocar em código não relacionado à tarefa.
- Atualizar `.okf/` (bundle OKF) quando a mudança afetar arquitetura documentada.

## Garantias por hooks (Claude Code)

Hooks fora do modelo verificam o trabalho: fim de turno e `git commit` com código não verificado rodam rubocop e
`bin/rails test` de verdade, e vermelho bloqueia. Cada hook, onde rodam, o escape e o hook do Copilot:
[docs/agents/hooks.md](docs/agents/hooks.md).

- **Testes à mão:** com o container `app` no ar, `docker compose exec -T app bin/rails test`; sem ele,
  `bash -ic 'bin/rails test'` (as credenciais do banco de teste só existem na shell interativa).
- **Testes de sistema** ficam fora de `bin/rails test` e dos gates: rode `bin/rails test test/system` quando a
  mudança tocar views, JavaScript ou CSS.

## Agent skills

### Issue tracker

Issues e specs ficam no GitHub Issues, via `gh`. Ver `docs/agents/issue-tracker.md`.

### Triage labels

Os cinco nomes padrão (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`).
Ver `docs/agents/triage-labels.md`.

### Domain docs

Single-context. Onde uma skill disser `GLOSSARY.md`, use `.okf/ubiquitous-language.md`; onde disser ADR ou
`docs/adr/`, use um conceito `type: Decision` em `.okf/architecture/`. Não crie `GLOSSARY.md` nem `docs/adr/`.
Ver `docs/agents/domain.md`.

### Code review

Quando uma skill `mattpocock-skills:*` mandar chamar `code-review`, chame `mattpocock-skills:code-review`, não
o `code-review` nativo do Claude Code.

## Para inicializadores de IA específicos

Este arquivo é a fonte única de contexto. Arquivos como `CLAUDE.md` ou
`.github/copilot-instructions.md` devem apenas apontar para este `AGENTS.md`
em vez de duplicar conteúdo.
