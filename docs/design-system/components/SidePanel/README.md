# SidePanel

Painel de um lado do combate: borda superior de 4 px na cor do lado, selo com a letra, título e contagem (as cópias de um monstro somadas: Goblin com quantidade 4 conta “4 combatentes”; com a quantidade vazia ou inválida, conta 1).

- Classe `sim-side--party_one` (A, `side-a`) ou `sim-side--party_two` (B, `side-b`); a cor vem de `--sim-side-color`.
- O consumidor fornece a lista: `CombatantCard`s em Novo experimento, `Roster` em Experimento.
- Vazio: caixa tracejada (`radius-card`) dizendo o que fazer. Seletor “+ Adicionar combatente…” no pé, com os grupos “Personagens” (“Corwin Vale — Guerreiro, nível 4”) e “Monstros” (“Goblin — CR 1/4”); quem já está em um dos lados aparece desabilitado.
- A cor nunca está no texto: título “Lado A”/“Lado B” e a letra no selo.
