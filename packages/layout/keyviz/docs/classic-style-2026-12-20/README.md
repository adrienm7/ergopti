<!-- packages/layout/keyviz/docs/classic-style-2026-12-20/README.md -->

# Keyboard display: the first site's look restored

Maintainer request of 2026-12-20: the site's keyboard drawings (`@ergopti/keyviz`) get back the look they had on dev
commit `a2dea9b9fb` (2026-11-20), keeping the new `.keylayout` data source. Screenshots: Chromium, 1440 px wide,
1000 px high; the target served by `vite dev` at `a2dea9b9fb` (after `npm ci`), the restored look by `npm run dev`
(its `predev` runs `build-site-static`), dev before the change from a `npm run build` of `244bbd1c19`.

## The images

| File                                       | What it shows                                                                              |
| ------------------------------------------ | ------------------------------------------------------------------------------------------ |
| `0-side-by-side.png`                       | `/ergopti`: target, dev before the change, restored                                        |
| `1-target-a2dea9b9fb-ergopti-1440.png`     | `/ergopti` at `a2dea9b9fb`, the look to restore                                            |
| `2-before-dev-244bbd1c19-ergopti-1440.png` | `/ergopti` on dev before the change                                                        |
| `3-after-restored-ergopti-1440.png`        | `/ergopti` restored                                                                        |
| `4-keys-zoom-2x.png`                       | the keys at twice the size, target and restored: the adjustment                            |
| `5-presentation-target.png`                | `/ergopti/presentation`, every drawing, at `a2dea9b9fb`                                    |
| `6-presentation-restored.png`              | `/ergopti/presentation`, every drawing, restored                                           |
| `7-board-2x-old-over-new.png`              | the presentation board at 2x, target above, restored below                                 |
| `8-dead-key-variants-2x.png`               | the three dead-key marks on the same board at 2x, to choose one, and a Bépo dead-key board |
| `9-ergol-stacked-pairs-2x.png`             | Ergo-L's keycap and dead-key boards at 2x: its stacked pairs                               |
| `10-dead-key-gallery-2x.png`               | the fifteen dead-key marks: a neighbour, the ¨ and ^ dead keys of Ergopti v2.2 at 2x       |
| `11-dead-key-best-three-2x.png`            | the whole Ergopti v2.2 board with the three proposed marks: `glow`, `dogear`, `engraved`   |
| `12-dead-key-hatched-board-2x.png`         | the whole Ergopti v2.2 board with the chosen mark: each dead output hatches its half       |
| `13-dead-key-hatched-close-up-2x.png`      | a half-hatched and a wholly hatched dead key beside a normal key, at 2x                    |

## What returned

- The per-finger rainbow (left pinky green 115°, ring olive 60°, middle brown 35°, index red 0°; right index purple
  315°, middle blue 270°, ring 225°, pinky cyan 180°), translucent keys (35 % opacity), the key relief (a saturated
  edge 20 points darker under the key, a soft drop shadow, a light border), one palette for every visitor.
- The thin white Noto Sans type (weight 300) at 0.4 of a key, words at 0.3, the space bar caption and AltGr at 0.28.
- Black Tab, Caps Lock (🔒), Shift, Backspace, Enter, bottom row and space bar; the ISO bottom row reads Ctrl, Win,
  Alt, « Ergopti v2.2 » (7 units), AltGr, Ctrl, Option.
- The frame (translucent grey, dark border, white glow, padding a fiftieth of the keyboard), the key sizes (a
  sixteenth of 40vw + 25vh on the presentation boards, of 50vw on the reference board) and the option bar 5vh under
  the frame.
- The frequency heat map from cyan (rare) to red (frequent) over white-tinted keys, Ergopti's home row in one pink
  hue and the hand-drawn AZERTY row in one blue hue.

A Shift output that is not simply the base's capital is stacked over it, as the first site printed its punctuation
(maintainer, 2026-12-20; no corner legend). Kept from the new display and restyled: the SVG and PNG downloads in a bar above the frame in the option bar's style (shown unless a page
turns them off: the eight-key home row figure does), and the legend and table disclosures in one quiet line under
the frame.

## Style diff against the first site

Measured with Playwright at 1440 × 1000 on `/ergopti` (Ergopti 2.2, Visuel), `getComputedStyle` and
`getBoundingClientRect`, in CSS pixels; for the SVG keys the radius and font size are the drawn ones (attribute ×
scale). « Before » is the branch at `a3f8496943`, « after » this fix. Positions are relative to the frame (keys) or to
the key (labels). The fonts loaded on both pages (`document.fonts`): Noto Sans 100–900 and Noto Sans Symbols 100–900;
`document.fonts.check('300 20px "Noto Sans"')` is true on both, so the characters were never a fallback font.

| Metric                                            | First site `a2dea9b9fb`                   | Before                                  | After                                   |
| ------------------------------------------------- | ----------------------------------------- | --------------------------------------- | --------------------------------------- |
| Frame size                                        | 796.4 × 293.1                             | 808.4 × 297.6                           | 796.5 × 293.1                           |
| Frame padding, radius, border                     | 16.52, 16.52, 1 px                        | 16, 16, 1 px                            | 16.52 (12.39 + SVG margin), 16.52, 1 px |
| First key inside the frame                        | 20.1, 20.1                                | 23.7, 23.7                              | 20.1, 20.1                              |
| Key size (1 unit)                                 | 46.5 × 46.5                               | 46 × 46                                 | 46.5 × 46.5                             |
| Key corner radius                                 | 3.30                                      | 6.13                                    | 3.30                                    |
| Row width (Backspace, Enter, right Shift, Option) | 14.75 units (1.75, 1.25 over 1, 2.5, 1.5) | 15 units (2, 1.5 over 1.25, 2.75, 1.75) | 14.75 units, the first site's widths    |
| Character: font, size, weight                     | Noto Sans, 20.65, 300                     | Noto Sans, 20.43, 300                   | Noto Sans, 20.65, 300                   |
| Character line box under the key's top            | 8.2                                       | 7.3                                     | 8.4                                     |
| Tab, Backspace, Enter symbols: weight             | 300                                       | 400                                     | 300 (Shift 700)                         |
| Backspace symbol size                             | 17.55 (0.85)                              | 20.43                                   | 17.55                                   |
| Ctrl, Win, Alt: size, weight, line box            | 15.49, 400, 11.8                          | 15.32, 400, 11.3                        | 15.49, 400, 11.6                        |
| AltGr, Option: size                               | 14.46 (0.7)                               | 15.32                                   | 14.46                                   |
| Space bar caption: size, weight, line box         | 14.46, 400, 13.5                          | 14.30, 400, 11.8                        | 14.45, 400, 13.2                        |
| Option bar under the frame                        | 49.9 (5vh)                                | 56.0                                    | 50.0                                    |
| Option bar buttons: font, size, line              | system-ui stack, 13.5, 20.25              | (unchanged)                             | (unchanged)                             |
| Download buttons: font, size, line                | — (none)                                  | Noto Sans, 13.5, normal                 | system-ui stack, 13.5, 20.25            |

The causes: keyviz's own key radius (0.12 of a key) and a rim that centred the legends 1.7 px high; the SVG's 0.08-key
margin squeezed into the first site's width, shrinking every key and character by 1.1 %; keyviz's 15-unit ISO
widths; function symbols set regular; the frame padding of keyviz.css winning over the site's; the download buttons
in keyviz's font. The classic look now draws flat keys with the first site's corners (`CLASSIC_DRAWING`) and line
box (`CLASSIC_LINE_SHIFT`), its legend sizes (`CLASSIC_TYPE_SCALE.legends`) and weights, and the site's ISO takes the
first site's widths. `tests/common/unit/classic.test.js`, `tests/web/unit/classic_style.test.js` and the browser
walk's `exerciseBoardMetrics` pin them in key units. What still differs is data, not style: a dead key's corner mark,
and the keys the `.keylayout` gives a Shift output the first site did not print (below).

## Stacked Shift outputs

The first site printed three punctuation keys as a stacked pair: « : » over « . », « ; » over « , », « ? » over « ' »,
at 0.7 of a character (14.46 px at 1440 × 1000), weight 500, line height 1. The classic look stacks every key whose
Shift output is not simply the base's capital, its no-break space left unmarked, and draws no corner legend; a Shift
output that only adds a no-break space leaves the base alone (« % »).

| Stacked pair, in the key (x, y of the glyph box; size; weight) | First site `a2dea9b9fb`             | Restored                           |
| -------------------------------------------------------------- | ----------------------------------- | ---------------------------------- |
| « : » over « . »                                               | 21.3, 5.8 / 21.3, 20.2; 14.455; 500 | 21.3, 5.8 / 21.3, 20.2; 14.45; 500 |
| « ; » over « , »                                               | 21.3, 5.8 / 21.3, 20.2; 14.455; 500 | 21.3, 5.8 / 21.3, 20.2; 14.45; 500 |
| « ? » over « ' »                                               | 20.0, 5.8 / 21.5, 20.2; 14.455; 500 | 20.0, 5.8 / 21.5, 20.2; 14.45; 500 |

By the same rule the `.keylayout` stacks four keys the first site printed single, from its own display data: « € »
over « $ », « º » over « = », « ! » over the « ^ » dead key, and a Shift output over the « ¨ » dead key. A curated
exception list would bring the first site's choice back for them, if wanted.

## Contrast: the adjusted colours (WCAG 1.4.6, 7:1)

White type on the old palette read under 7:1 on the lighter hues. The type is already white, and the gate measures
it on the pixels under the glyphs with the text and its shadow taken out, so neither a lighter label nor a shadow
or an outline could reach 7:1. Only the key's face changed, in its own hue, and only on the colours that failed: the
smallest change of its saturation and lightness that brings the colour a visitor sees (the face over the board) to
about 7.5:1, darkening that colour in perceptual lightness only (OKLab, hue and chroma kept). The edge, the border,
the opacity and every colour already at 7:1 keep the old values.

Face: `hsla(hue, saturation, lightness, opacity)` in keyviz.css and siteKeyboard.css. Seen: the median colour on the
site. Before: the gate's lowest reading (`G17.Fail.SvgPixels`) or the lowest key measured on the pixels. After: the
lowest key measured on the pixels; the gate reads no failure on `/ergopti` and `/ergopti/presentation`. At the worst
pixel of every key face (legends hidden as the gate hides them, the face scanned edge to edge), the lowest readings
are 7.33:1 (frequency step 3), 7.36:1 (left ring, right pinky), 7.38:1 (left middle) and 7.51:1 (left pinky); a dead
key's legends read as its neighbours' (`/ergopti`, 2x, white ink against the pixels within two pixels of it: the
¨ key 7.56:1 and the ^ key 7.45:1 half or wholly hatched, their neighbour 7.45:1). The accessibility menu's high contrast still
gives keyviz's contrast look.

| Colour                   | Face before → after                        | Seen before → after | White before → after |
| ------------------------ | ------------------------------------------ | ------------------- | -------------------- |
| left middle (brown, 35°) | hsl(35, 100%, 70%) → hsl(35, 92%, 67.3%)   | #5e5041 → #5c4d3f   | 6.95 → 7.58:1        |
| left ring (olive, 60°)   | hsl(60, 100%, 70%) → hsl(60, 61%, 51%)     | #5e6746 → #4d5635   | 5.45 → 7.46:1        |
| left pinky (green, 115°) | hsl(115, 100%, 70%) → hsl(115, 71%, 58.4%) | #2d6848 → #215d3d   | 6.11 → 7.53:1        |
| right pinky (cyan, 180°) | hsl(180, 100%, 70%) → hsl(180, 90%, 39.5%) | #296f94 → #09597c   | 5.21 → 7.45:1        |
| no colours (teal, 190°)  | hsl(190, 100%, 70%) → hsl(190, 87%, 65.5%) | #295c74 → #255870   | 7.10 → 7.55:1        |
| frequency, other keys    | hsl(0, 0%, 100%) → hsl(0, 0%, 79.6%)       | #5e6575 → #4c5362   | 5.71 → 7.52:1        |
| frequency step 0 (180°)  | hsl(180, 90%, 70%) → hsl(180, 71%, 41.7%)  | #367882 → #125b64   | 4.89 → 7.50:1        |
| frequency step 1 (160°)  | hsl(160, 90%, 70%) → hsl(160, 67%, 43.9%)  | #367870 → #165d55   | 5.01 → 7.49:1        |
| frequency step 2 (140°)  | hsl(140, 90%, 70%) → hsl(140, 62%, 46.5%)  | #36795b → #196043   | 5.19 → 7.45:1        |
| frequency step 3 (120°)  | hsl(120, 90%, 70%) → hsl(120, 61%, 46.8%)  | #367948 → #1a6031   | 5.20 → 7.43:1        |
| frequency step 4 (100°)  | hsl(100, 90%, 70%) → hsl(100, 55%, 47.5%)  | #4a7948 → #305e2f   | 5.09 → 7.47:1        |
| frequency step 5 (80°)   | hsl(80, 90%, 70%) → hsl(80, 60%, 44.3%)    | #5f7949 → #425b2c   | 4.81 → 7.43:1        |
| frequency step 6 (60°)   | hsl(60, 90%, 70%) → hsl(60, 64%, 42%)      | #737949 → #535829   | 4.61 → 7.42:1        |
| frequency step 7 (40°)   | hsl(40, 90%, 70%) → hsl(40, 57%, 53.5%)    | #73654a → #605237   | 5.63 → 7.53:1        |
| frequency step 8 (20°)   | hsl(20, 90%, 70%) → hsl(20, 78%, 65.7%)    | #735048 → #6e4b43   | 6.99 → 7.55:1        |

Unchanged, already at 7:1: left index red 0° (8.60:1), right index purple 315° (8.81:1), right middle 270°
(9.43:1), right ring 225° (8.70:1), Ergopti's home row pink 300° (9.65:1), frequency step 9 red (8.60:1), and the
black function keys (19.8:1). The finger palette moves by 0.009 to 0.077 in OKLab; the frequency heat map, whose
lighter steps sat at 4.6:1, moves more (up to 0.115) and reads as a darker version of the same ramp.

## Key rims

The first site drew each key's rim in its own hue, 20 points darker in HSL, at 70 % opacity: on the light-blue keys
(180°, 190°) that read as a clearly lighter, brighter rim (OKLab lightness +0.09 over the face as it shows), on the
blue, purple and red keys as a rim as dark as the face or darker (−0.06 to +0.02), which the maintainer found ugly.
One rule now gives every hue the light-blue keys' step: the rim is the face as it shows over the board (its
translucent fill mixed over `--keyviz-classic-backdrop`), OKLab lightness +0.09 (`--keyviz-classic-rim-lift`),
chroma ×1.15 (`--keyviz-classic-rim-chroma`), in the face's own hue, drawn opaque. Black and dead keys keep the first
site's grey rim. Measured on the restored board's pixels, every coloured key's rim is 0.088 to 0.140 lighter than its
face (the board under it is a gradient); the browser walk's `exerciseBoardRims` recomputes the rule from the resolved
colours of every key, within 0.01. The rims carry no text; high contrast draws keyviz's contrast look, which keeps
its own shadow.

## Dead-key marks

`8-dead-key-variants-2x.png` draws the same board with each mark (keyviz `deadMark`; the site keeps `corner` until the
maintainer chooses; the others then go):

- A, `corner`: the corner of the dead-key colour, as now.
- B, `banner`: a dark band along the key's foot, under the stacked legends, with the words of `keyviz.dead_key` in
  the page's language (« touche morte », « dead key », « Tottaste »… in the 21 locales). They fit unabridged at about
  5.5 px on a 1440 px screen, small; white on the band reads above 12:1.
- C, `rim`: a dashed white inner rim, and the words in the key's tooltip.

The maintainer found A, B and C weak, so `10-dead-key-gallery-2x.png` adds twelve more, each a `deadMark` value drawn
by one entry of `DEAD_DRAWINGS` in `render.js` and styled in the gallery block of `keyviz.css` (all since removed but
the chosen one, below).

| Mark       | Drawing                                                                                    |
| ---------- | ------------------------------------------------------------------------------------------ |
| `engraved` | a hollow face, darker, with an inner bevel: shadow top left, light bottom right            |
| `glow`     | a soft inner glow in the key's finger hue, blurred inside the cap                          |
| `split`    | the lower right half in the finger's face, the upper left clear                            |
| `lower`    | the lower half in the finger's face, a seam in its light tone                              |
| `dotted`   | a faint dotted circle, the ◌ a combining accent sits on                                    |
| `dogear`   | the top right corner folded over, its flap in the hue, a soft shadow under it              |
| `double`   | a thin inner line and the edge in the hue's light tone                                     |
| `hatched`  | diagonal hatching in the finger's face                                                     |
| `dots`     | a dot grid in the finger's face                                                            |
| `chevron`  | « › › » in the free top right corner: another key comes next                               |
| `frosted`  | a glass face: a light gradient, a shine along the top, a frosted inner edge                |
| `pulse`    | a dot in the hue; on hover or focus a ring breathes (still under `prefers-reduced-motion`) |

Every tint is the finger's face at its keys' 35 % or white at most 17 %, so the legends keep their 7:1. Measured on
the gallery page at 2x as white ink against the pixels within two pixels of it, the legends hidden: every dead key
reads at least as well as its neighbouring normal key (6.8 to 7.0:1 on that page's board, 7.5:1 on the site's), the
clear ones near 11.4 to 16.4:1. The first drafts of `dotted`, `hatched` and `dots` fell to 3.2, 6.3 and 4.1:1, and
were toned down to that bound. The three proposed in `11-dead-key-best-three-2x.png`: `glow`, which reads at a glance
and stays in the finger palette; `dogear`, the most explicit (a corner to turn over); `engraved`, the quietest.

The maintainer chose `hatched`, refined (2026-12-20): a dead output hatches the part of the key its legend sits on.
On a stacked key the upper half is hatched when the Shift output is dead, the lower half when the base output is, the
whole face when both are; the halves split between the two stacked legends (0.484 of the key's height) and fade into
each other over 0.06 of a key, inside the key's rounded outline. A view of one layer (the base alone, Shift alone, a
dead key's outputs) hatches the whole face of a key dead in it. The hatching is the finger's face at its keys' 35 %
over the clear board and the live half keeps that face, so the legends read as on a normal key; a wholly hatched key
keeps the first site's grey edge. The fourteen other marks, `deadMark` and `DEAD_MARKS` are gone; the high-contrast
look hatches in its dead-key colour at 15 % (its dark theme's light type stays near 11:1).

`12-dead-key-hatched-board-2x.png` is the whole Ergopti v2.2 board, `13-dead-key-hatched-close-up-2x.png` a
half-hatched key (the ¨ key: its base dead, its Shift « \_ » not) and a wholly hatched one (the same key in the base
layer view), with a normal neighbour.

A dead key's accessible name says which output is dead, with its layer: « touche morte ¨, Maj \_ » when the base is,
« Maj touche morte ¨ » when Shift is (the view model's `deadKey` label and layer names).

## Stacked marks and their ink

The « ¨ » dead key stacked « _ » over « ¨ »: drawn at the slots' line boxes, the low line's ink sat at the foot of its
slot and the diaeresis's at the top of its own, so the two met small in the middle of the key. A spacing diacritic,
a superscript or subscript, « _ », « ° »… keeps its ink small and high or low in its em box; plain punctuation
(« : » over « . », the first site's own stacks) does not. In a browser, keyviz now measures each stacked glyph's ink
in the legends' font (a canvas, measured again when a web font subset loads) and:

- draws a mark (one symbol, not a letter, digit or plain punctuation, its ink under half an em and off its centre by
  more than 0.15 em) at a character's size, 0.4 of a key, its ink centred on its slot;
- keeps everything else on the first site's line boxes and size;
- shrinks the marks, then both glyphs, down to the smallest legend, until the two inks keep 0.04 of a key between
  them, and keeps both inks 0.04 of a key inside the key.

The site's dead-key views now print as its keycap view does (a letter and its capital show the capital), so « Ĥ »
no longer stacks over « ĥ ». Checked on the real ink at 2x: Ergopti and Bépo in the keycap view and every dead-key
view (the browser walk's `exerciseStackedInk`, which fails on « \_ » over « ¨ » 1.4 px apart without this), and
Ergo-L's 51 stacked pairs (`9-ergol-stacked-pairs-2x.png`): no two inks closer than 0.04 of a key, none outside its
key. Without a browser (tests, server rendering), the renderer keeps the slots.
