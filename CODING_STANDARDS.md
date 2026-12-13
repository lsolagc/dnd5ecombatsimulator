# Padrões de código

Lido na revisão (`mattpocock-skills:code-review`). Regras de estilo que uma ferramenta já impõe ficam com ela
(Rubocop Omakase, `.rubocop.yml`).

## Comentários

O código mostra o que faz e o [bundle OKF](.okf/index.md) documenta o comportamento. Um comentário só existe
para um porquê que nenhum dos dois carrega: um contorno com o seu limite e o caminho para tirá-lo, ou uma
restrição que o código não deixa ver.

Na revisão, cada comentário novo ou alterado no diff responde a uma pergunta: ele diz um porquê que o código e o
OKF não dizem? Se ele descreve o que o código faz, o achado é movê-lo para o conceito OKF da área (ou apagá-lo,
se o OKF já cobre). Comentários antigos fora do diff ficam para uma limpeza à parte.
