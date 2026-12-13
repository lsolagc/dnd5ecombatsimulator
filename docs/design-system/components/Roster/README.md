# Roster

Elenco gravado de um lado na tela Experimento: nome, classe · nível (monstro: “Monstro · CR 1/4”), linha de combate, defesas e gambits da cópia.

- Linha de combate em `stat-line` (`mono`): “HP 40/40 · CA 18 · +6 · 2d6 cortante”; a do monstro, sem ataque nem dano: “HP 7/7 · CA 15” (com o HP máx. informado no experimento), ou, com HP rolado, “HP 2d6 por cópia (2–12) · CA 15”.
- Monstro com mais de uma cópia: uma linha só, “Goblin ×4”. A contagem do lado soma as cópias.
- Defesas como `sim-tag`. Gambits: modo “Gambits” ou “Aleatório”; a lista em ordem (`GambitSummary`) fica colapsada por padrão quando o lado tem 4+ linhas.
- Recursos do personagem: só o ajustado vira `sim-tag` na cor de ajuste (“Superiority Dice 0/4”). O botão “Ver recursos ▾” (borda, fundo e cursor de botão; o `btn-outline-secondary` some no escuro) abre um `popover` nativo ancorado logo abaixo dele, com a tabela Recurso / Início / Máx. É uma camada flutuante: leva sombra e, no escuro, a superfície `secondary-bg`, a exceção ao “sem sombras”.
- Borda esquerda de 3 px na cor do lado.
