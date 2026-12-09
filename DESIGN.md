# Scachs design system

Implementation: `Scachs/Design/Theme.swift` and `Scachs/Design/Components.swift`. Brand rules: `brand/BRAND.md`. Directions: Dev-Brain ADR 280 (1.2), 281 (1.3) and 290 (1.4).

- **Direction (1.4):** a jeweller's window at night. The pieces are cut stones, rendered in Blender; what you press is Liquid Glass; all the colour comes from the stones and from the verdict of a move. No feature was dropped from 1.3.
- **Colour:** ground `#07070F`, cards of smoked glass (`.glassCard()`), text `#F2F1FA`, muted `#A5A3C0`, accent `#C9C1FF`, primary buttons white `#F4F3FF`. Good `#3FE39A`, warn `#FF7A85`.
- **Light:** `FieldBackground(light:)` tints the room from above: the next gem on Avui, the result in a review's summary, the class of the move while walking through it.
- **Type:** `Theme.title` is Marcellus for names and big moments; `Theme.text` is Ysabeau Office for everything else. Nothing under 11 pt, no blackletter outside the chart, no spaced capitals.
- **Art:** everything comes from `tools/gems/` (`render.sh`, then `export.py` into `Scachs/Resources/Art`; `icon.py` for the app icon). Pieces share one crop per set, with every foot on the same line.
- **Gems:** six, one per piece, earned by days trained in any way (3, 7, 14, 30, 50, 64) and never lost. The one being forged fills with colour from its foot (`GemView`).
- **Boards:** Cristall (default) and Esmalt are free; Fusta needs an analysis streak of 3 days, Marbre of 10 (`PieceSet`); one day off doesn't break it. A day counts once you've stopped on six positions of a game. Once reached, a board stays.
- **Review:** two accuracy rings face to face, the game as a landscape of light with a stone on each moment, the moments as cards, and while walking through, the graph as the header. Move classes are cut stones (`MoveClassBadge`); brilliant and great moves throw glints.
- **Buttons:** one white capsule for the thing to do (`.plaque`), glass capsules for the rest, tools in a floating glass `Dock`. The tab bar floats on glass.
- **Motion:** ease-out, no bounce. The signatures are the gem's slow sway and the reflex wave. `Reduce Motion` stills the sway, the tilt and the glints.
- **Heraldry and wax:** the profile's crest is an enamelled shield beside the temperament's name and blazon. A finished lesson is a red wax seal with its Roman numeral.
- **The ink map:** Avui shows La carta as a small gold-ink map (coast, wood, hills, a range, a river, a dotted road to a tower), lit as far as you've explored (`InkChart`).
- **The Atlas:** the one exception to the field: a vellum portolan sheet, full-bleed like the board, painted per pixel (`AtlasPainter`). Its washes are pigments, not accents: green where you do well, ochre where it's even, vermilion where it costs you.
- **La carta** (`Scachs/Puzzles/Chart/`): the second sheet of vellum, sister to the Atlas. Every puzzle theme is a land in one of five realms; a land is fog until three puzzles chart it, and gets a gold flag once a dozen blind puzzles there go better than your rating expects. Flags never come down (`chartHeld`), and navigator ranks climb with the flags held. The beasts are enamel in gold wire like the pieces; `Reduce Motion` stills them.
