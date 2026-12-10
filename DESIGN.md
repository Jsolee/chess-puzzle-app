# Scachs design system

Implementation: `Scachs/Design/Theme.swift` and `Scachs/Design/Components.swift`. `brand/` still holds the old identity and is not used by the app. Directions: Dev-Brain ADR 280 (1.2), 281 (1.3) and 290 (1.4).

- **Direction (1.4):** a cave at night, with Opal as the single reference for how finished it should feel. The pieces are cut stones, rendered in Blender; what you press is Liquid Glass; all the colour comes from the stones and from the verdict of a move. No feature was dropped from 1.3.
- **Colour:** neutral black `#030306` (the cave renders fade into it), cards of smoked glass (`.glassCard()`), text `#F4F6FA`, muted `#9AA1B1`, accent ice `#BBD3F5`, primary buttons white. The saturated colour belongs to the stones and to move verdicts.
- **The cave:** `Cave` / `CaveStage` put a stone on a rendered crag lit in its colour (`tools/gems/scene.py`, one JPEG per stone). Avui, the vitrine, the review summary, the celebrations and the launch share it.
- **Three places, little scrolling:** Avui, Entrena and Partides in a small glass pill where only the current one is named. Profile opens from Avui. Avui, Entrena and the review summary fit one screen; counts, phases and sharing live behind the review's details button.
- **Avui:** the cave, your last game (accuracy ring, opponent, result; one tap to its review, or to bringing your games in) and one button that always leads to the next thing: the daily puzzle, a moment from your game, more puzzles.
- **Entrena:** the puzzle door, the daily puzzle with its week, lessons and themes, then three small tiles: three puzzles on your weak spot, blindfold, the Sunday game. Your opening record lives in Partides, with your games.
- **Pieces on the board:** a bolder eight-facet cut than the display stones (`--board` in `gems.py`), a contact shadow, and a thin rim: dark around white, pale around black.
- **Events:** a finished stone gets a full-screen celebration with sound, haptics and a share card; a new day fills in front of you.
- **Light:** `FieldBackground(light:)` tints the room from above: the next gem on Avui, the result in a review's summary, the class of the move while walking through it.
- **Type:** the system face only, bold for names, mapped to text styles so it grows with Dynamic Type. Nothing under 11 pt. Grenze Gotisch and Ysabeau survive only on the drawn chart.
- **Art:** everything comes from `tools/gems/` (`render.sh`, then `export.py` into `Scachs/Resources/Art`; `icon.py` for the app icon). Pieces share one crop per set, with every foot on the same line.
- **Gems:** six, one per piece, earned by days trained in any way (3, 7, 14, 30, 50, 64) and never lost. The one being forged fills with colour from its foot (`GemView`). Tilt the phone and the stone turns.
- **Boards:** Cristall (default) and Esmalt are free; Fusta needs an analysis streak of 3 days, Marbre of 10 (`PieceSet`); one day off doesn't break it. A day counts once you've stopped on six positions of a game. Once reached, a board stays.
- **Review:** two accuracy rings face to face, the game as a landscape of light with a stone on each moment, the moments as cards, and while walking through, the graph as the header. Move classes are cut stones (`MoveClassBadge`); brilliant and great moves throw glints.
- **Buttons:** one white capsule for the thing to do (`.plaque`), glass capsules for the rest, tools in a floating glass `Dock`. The tab bar is a pill of glass. In the review dock the tools are icons only, named for VoiceOver.
- **Haptics** (`Haptics.swift`): every button knocks low as it goes down (`press`, `CardButtonStyle`), tabs and segments tick. Moments you watch get shapes, not knocks: `charge` swells while you hold to cut, `shatter` when the stone opens, `fill` while colour rises, `count` while a review's figures roll up, `verdict` once you stop on a brilliant, best or bad move, `mate`.
- **Outside the app:** a gem widget (Home and Lock Screen), one optional daily notice with the stone's picture, only on days not yet trained (`Reminder.swift`), and the review summary as a picture to share (`ShareCard`).
- **Web:** `web/index.html`, at scachs.pages.dev (Cloudflare Pages): the first screen is a rough stone you hold to cut, in any of the twelve minerals; then a mate in one played with that set, the 72 figures, and real captures. Nothing loops on its own.
- **Motion:** three tokens in `Motion` (press, state, reward). The signatures are the gem's slow sway and the reflex wave. `Reduce Motion` stills the sway, the tilt and the glints.
- **No period theme:** nothing medieval, no maps, heraldry, wax or blackletter. Icons are SF Symbols.
- **Themes:** 45 puzzle themes in five groups, each a crystal that grows: bare rock, a first shard, the whole cluster (`ThemesView`, art in `cluster-*.webp`).
- **Openings:** results per opening as won, drawn and lost bars, with your best and your hardest (`OpeningsRecordView`).
- **Style:** the profile names your kind of player with its stone and six trait bars (`TemperamentBlock`).
- **Lessons:** a path of nodes joined by light; a learnt lesson is a green stone.
- **Boards:** Cristall and Ceràmica free, Fusta and Marbre earned.
