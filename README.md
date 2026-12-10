# Scachs

Review your own games, solve puzzles your size and learn with short lessons. A native iOS app with Stockfish running on the device: no subscription, no ads, no account.

<p align="center">
  <img src="AppStore/screenshots/en/01.jpg" width="24%" alt="Scachs: learn from your own games">
  <img src="AppStore/screenshots/en/02.jpg" width="24%" alt="Your games, reviewed">
  <img src="AppStore/screenshots/en/04.jpg" width="24%" alt="A gem that fills every day you train">
  <img src="AppStore/screenshots/en/07.jpg" width="24%" alt="45 puzzle themes as growing crystals">
</p>

## What's in it

**Your games.** Bring them from chess.com or Lichess with just your username, or share a PGN, a link or a screenshot. Stockfish reviews them on the iPhone: accuracy, an evaluation graph, and every move labelled with the reason. Try variations, replay the moment you missed, and see which openings win for you.

**Puzzles.** A hundred thousand positions from real games, chosen to your strength. The ones you miss come back later. 45 themes grow as you master them.

**Lessons and openings.** 70 lessons of three to five minutes, and twenty openings drawn as a tree and learnt from memory.

**The collection.** Training fills a rough stone; cutting it gives one of 72 figures, six pieces in each of twelve minerals, never lost. A mineral you have whole can be played with on the board. A streak of analysing games earns the wood and marble boards.

**And also** a daily puzzle, blindfold play with earbuds, a classic game every Sunday, widgets and a share extension. In Catalan, Spanish and English.

## The look

Cut-glass pieces on a crag in a cave at night, rendered in Blender (`tools/gems/`), with Liquid Glass for everything you press. [`DESIGN.md`](DESIGN.md) holds the rules.

## The name

*Scachs* is the word for chess in the Valencian poem *Scachs d'amor* (c.1475), the earliest known record of the modern queen and bishop. Say "skaks".

## Build

Needs Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
scripts/setup.sh
```

Then open `Scachs.xcodeproj`. The Stockfish target always builds optimised.

## Layout

- `Scachs/`: the app. [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) has the map.
- `Engine/`: Stockfish 19 and the C bridge.
- `tools/`: reproducible data builds (puzzles, openings, lessons), the lesson checkers, the art (`gems/`) and the label calibration ([`docs/CALIBRATION.md`](docs/CALIBRATION.md)).
- `web/`: the landing, at https://scachs.pages.dev. Its pictures come from `tools/web_assets.py`; publish with `wrangler pages deploy web --project-name scachs`.
- `brand/`: the identity used up to version 1.3.
- `AppStore/`: store text, screenshots, privacy policy and [`SUBMIT.md`](AppStore/SUBMIT.md). `scripts/testflight.sh` archives and uploads.

## Licence

GPL-3.0-or-later. Stockfish is GPLv3. See [COPYING.md](COPYING.md) for what's under which licence, including the name and logo. Puzzles and opening names come from the Lichess database (CC0).

Not affiliated with chess.com or Lichess. Move labels are computed by this app with its own model and may differ from other services.
