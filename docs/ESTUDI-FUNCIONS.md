# Què tenen les altres apps d'escacs que Scachs no tenia

2026-12-10. Recerca feta sobre Chess.com, Lichess, Magnus Trainer, Noctie, Chessable/Chessbook, Duolingo i Maia.

**Límits de l'evidència.** Cap d'aquestes apps publica quant s'usa cada funció. El que hi ha és: quines funcions limiten al pla gratuït, què diuen que els han demanat i ressenyes de botiga. Reddit no era accessible i Lichess només s'ha pogut llegir per extractes i pel codi. El valor i l'esforç són judici propi.

## Taula

| Funció | Què se'n sap | Valor per a qui juga poc | Servidor | Decisió |
|---|---|---|---|---|
| Jugar contra la màquina, amb nivells | La més clara: Lichess diu que jugar sense connexió contra l'ordinador era [el més demanat al mòbil](https://lichess.org/@/Lichess/blog/lichess-mobile-app-update/VGPcQtN3) | Alt | No | **Feta** (els guardians) |
| Pista, enrere i barra d'avantatge dins la partida | Habitual a [Chess.com](https://support.chess.com/en/articles/8614091-how-can-i-play-against-the-chess-com-bots) i [Noctie](https://apps.apple.com/us/app/noctie-chess/id6444289077) | Alt | No | **Feta** |
| Puzzles contrarellotge | Chess.com [limita les partides](https://support.chess.com/en/articles/8608686-how-do-puzzles-work) al pla gratuït; Lichess en té dues variants | Alt: curt i repetible | No (una classificació mundial sí) | **Feta** |
| Repetir els puzzles fallats més endavant | Evidència feble | Mitjà | No | Ja hi era |
| Entrenar obertures de memòria | Només màrqueting ([Chessbook](https://apps.apple.com/us/app/chessbook/id6466343415)) | Mitjà-baix | No | **Feta** sobre les vint lliçons |
| Visió del tauler i coordenades | Ressenyes de [Magnus Trainer](https://apps.apple.com/us/app/magnus-trainer-train-chess/id1097863089) lloen els minijocs | Mitjà | No | **Feta** |
| Dos jugadors en un telèfon, amb rellotge | Cap evidència | Baix-mitjà | No | **Feta**, perquè era barata |
| Rival que juga com una persona (Maia) | [Lichess mòbil l'ha afegit](https://newreleases.io/project/github/lichess-org/mobile/release/v0.28.1) | Mitjà-alt | No | **Pendent**: cal convertir les xarxes per a iOS i comprovar-ne la llicència |
| Partides en línia, amics, lligues | Chess.com diu [6.000 milions de partides el 2025](https://www.chess.com/article/view/year-in-review-2025) | Alt | Sí | **Descartada**: demana servidor, comptes i recollir dades, i l'app promet que no en recull |

## Com s'ha fet cada cosa

**Contrarellotge.** Chess.com: 3 min, 5 min o sense temps, el tercer error acaba la partida, els puzzles es fan més durs i no toca la puntuació de puzzles. S'ha seguit tal qual, amb nom propi. La rampa (600 i 55 punts més per cada encert) és nostra: la seva no és pública. Els fallats tornen als puzzles normals.

**Els guardians.** Dotze, un per mineral, ordenats per la duresa de Mohs i per la peça: del peó de lapislàtzuli al rei de robí. Cada un cerca menys o més posicions, tria entre les línies de Stockfish amb més o menys marge i té un gust propi. Els fluixos fan errors, però a partir del tercer no regalen peces sense més, que és la queixa habitual contra els bots mitjans.

No es diu cap Elo: sense dades de partides no es pot calibrar. L'escala s'ha comprovat fent-los jugar entre ells (`testStrongerGuardiansBeatWeakerOnes`).

Gemmes per victòria, com les corones de Chess.com: tres sense ajuda, dues amb una a tres ajudes, una amb més. La primera victòria contra cada un dona dos punts per a la pedra.

## El que quedaria per més endavant

1. Maia als nivells del mig.
2. Classificacions amb Game Center, sense servidor propi, però cal decidir si encaixa amb «no recollim dades».
3. Posicions de final per jugar contra el motor.
