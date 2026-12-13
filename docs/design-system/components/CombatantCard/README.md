# CombatantCard

Cartão de um combatente em Novo experimento: identidade, campos ajustáveis com o valor da ficha como padrão, defesas e o resumo dos gambits.

- O consumidor fornece o personagem (nome, classe · nível · HP máx.) ou o monstro (nome, “Monstro · CR 1/4 · HP máx. 7”), os valores da ficha e os valores do experimento.
- Campos: HP inicial (1…máx., com “/máx.”), CA, Ataque, Dano (`NdM`), Tipo de dano. Valores em `mono`.
- Monstro: Quantidade (1…20, padrão 1), HP máx., HP inicial e CA, em 4 colunas (`sim-card__stats--monster`), e as defesas. O HP máx. vai do mínimo ao máximo dos dados de vida, com a dica em `mono` embaixo (“2d6 · 2–12”); o HP inicial acompanha o HP máx. enquanto estiver cheio. Colado ao HP máx. (input-group), o botão **Rolar** (`sim-roll-button`): desligado, borda e texto claros e fundo próprio, para parecer botão também no escuro (o `btn-outline-secondary` parece desabilitado lá); ligado, a cor de ajuste com “•”, e os dois campos de HP ficam desligados e esmaecidos (o valor também, porque no escuro o fundo desligado quase não muda). Ligar Rolar conta em “N ajustes”, e “Restaurar ficha” desliga. “Armas” só para leitura (“Cimitarra +4, 1d6 + 2 cortante · Arco Curto …”), ou, para quem tem ataque múltiplo, “Ataque múltiplo: Mordida +3, 1d4 + 1 perfurante + Lança … · …”, só com os ataques múltiplos. Sem Ataque, Dano nem Tipo de dano.
- A Quantidade não é valor da ficha: não conta em “N ajustes” e “Restaurar ficha” não mexe nela.
- Campo diferente da ficha: `is-edited` — rótulo em `primary-text-emphasis` com “ •”, borda `primary`. O cabeçalho mostra a pílula “N ajustes” e “Restaurar ficha”.
- Personagem com recursos limitados: “Recursos no início”, uma linha por recurso (usos por nome, depois espaços de magia por nível). O nome alinhado à direita, colado no controle `− [n] +` e no “/máx.”; o campo é estreito e centralizado, perto do máximo. Sem bolinhas (não escalam: Ki chega a 20). Conta em “N ajustes” e volta ao máximo com “Restaurar ficha”.
- Defesas num `details` com resumo (“nenhuma”, “R fogo · I veneno”) que abre os `DefenseChip`s.
- Gambits: resumo de leitura (`GambitSummary` curto) ou “Ação aleatória”, mais o link “Editar gambits” (só personagem; as regras do monstro vêm do seed). O experimento grava uma cópia ao ser criado.
- Fundo `tertiary-bg`, borda esquerda de 3 px na cor do lado. Abaixo de 768 px os campos ficam em 2 colunas (o último, Tipo de dano ou a CA do monstro, em largura total).
