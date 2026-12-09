# Scachs design system

Implementation: `Scachs/Design/Theme.swift` and `Scachs/Design/Components.swift`. Brand rules: `brand/BRAND.md`. Directions: Dev-Brain ADR 280 (1.2), 281 (1.3) and 290 (1.4).

- **Direction (1.4):** a cave at night, with Opal as the single reference for how finished it should feel. The pieces are cut stones, rendered in Blender; what you press is Liquid Glass; all the colour comes from the stones and from the verdict of a move. No feature was dropped from 1.3.
- **Colour:** neutral black `#030306` (the cave renders fade into it), cards of smoked glass (`.glassCard()`), text `#F4F6FA`, muted `#9AA1B1`, accent ice `#BBD3F5`, primary buttons white. The saturated colour belongs to the stones and to move verdicts.
- **The cave:** `Cave` / `CaveStage` put a stone on a rendered crag lit in its colour (`tools/gems/scene.py`, one JPEG per stone). Avui, the vitrine, the review summary, the celebrations and the launch share it.
- **Avui:** the cave, three figures (streak or days, puzzle rating, recent accuracy) and one button that always leads to the next thing.
- **Events:** a finished stone gets a full-screen celebration with sound, haptics and a share card; a new day fills in front of you.
- **Light:** `FieldBackground(light:)` tints the room from above: the next gem on Avui, the result in a review's summary, the class of the move while walking through it.
- **Type:** the system face only, bold for names, mapped to text styles so it grows with Dynamic Type. Nothing under 11 pt. Grenze Gotisch and Ysabeau survive only on the drawn chart.
- **Art:** everything comes from `tools/gems/` (`render.sh`, then `export.py` into `Scachs/Resources/Art`; `icon.py` for the app icon). Pieces share one crop per set, with every foot on the same line.
- **Gems:** six, one per piece, earned by days trained in any way (3, 7, 14, 30, 50, 64) and never lost. The one being forged fills with colour from its foot (`GemView`).
- **Boards:** Cristall (default) and Esmalt are free; Fusta needs an analysis streak of 3 days, Marbre of 10 (`PieceSet`); one day off doesn't break it. A day counts once you've stopped on six positions of a game. Once reached, a board stays.
- **Review:** two accuracy rings face to face, the game as a landscape of light with a stone on each moment, the moments as cards, and while walking through, the graph as the header. Move classes are cut stones (`MoveClassBadge`); brilliant and great moves throw glints.
- **Buttons:** one white capsule for the thing to do (`.plaque`), glass capsules for the rest, tools in a floating glass `Dock`. The tab bar floats on glass.
- **Motion:** three tokens in `Motion` (press, state, reward). The signatures are the gem's slow sway and the reflex wave. `Reduce Motion` stills the sway, the tilt and the glints.
- **Heraldry and wax:** the profile's crest is an enamelled shield beside the temperament's name and blazon. A finished lesson is a red wax seal with its Roman numeral.
- **The ink map:** Avui shows La carta as a small gold-ink map (coast, wood, hills, a range, a river, a dotted road to a tower), lit as far as you've explored (`InkChart`).
- **The Atlas:** the one exception to the field: a vellum portolan sheet, full-bleed like the board, painted per pixel (`AtlasPainter`). Its washes are pigments, not accents: green where you do well, ochre where it's even, vermilion where it costs you.
- **La carta** (`Scachs/Puzzles/Chart/`): the second sheet of vellum, sister to the Atlas. Every puzzle theme is a land in one of five realms; a land is fog until three puzzles chart it, and gets a gold flag once a dozen blind puzzles there go better than your rating expects. Flags never come down (`chartHeld`), and navigator ranks climb with the flags held. The beasts are enamel in gold wire like the pieces; `Reduce Motion` stills them.
