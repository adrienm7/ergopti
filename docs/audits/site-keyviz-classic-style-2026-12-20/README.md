<!-- docs/audits/site-keyviz-classic-style-2026-12-20/README.md -->

# Keyboard display: the first site's look restored

Maintainer request of 2026-12-20: the site's keyboard drawings (`@ergopti/keyviz`) get back the look they had on dev
commit `a2dea9b9fb` (2026-11-20), keeping the new `.keylayout` data source. Screenshots: Chromium, 1440 px wide,
1000 px high; the target served by `vite dev` at `a2dea9b9fb` (after `npm ci`), the restored look by `npm run dev`
(its `predev` runs `build-site-static`), dev before the change from a `npm run build` of `244bbd1c19`.

## The images

| File                                       | What it shows                                                               |
| ------------------------------------------ | --------------------------------------------------------------------------- |
| `0-side-by-side.png`                       | `/ergopti`: target, dev before the change, restored                         |
| `1-target-a2dea9b9fb-ergopti-1440.png`     | `/ergopti` at `a2dea9b9fb`, the look to restore                             |
| `2-before-dev-244bbd1c19-ergopti-1440.png` | `/ergopti` on dev before the change                                         |
| `3-after-restored-ergopti-1440.png`        | `/ergopti` restored                                                         |
| `4-keys-zoom-2x.png`                       | the keys at twice the size: colours, relief, type                           |
| `5-high-contrast.png`                      | the accessibility menu's high contrast: dev's contrast look, kept behind it |
| `6-presentation-target.png`                | `/ergopti/presentation`, every drawing, at `a2dea9b9fb`                     |
| `7-presentation-restored.png`              | `/ergopti/presentation`, every drawing, restored                            |

## What returned

- The per-finger rainbow (left pinky green 115°, ring olive 60°, middle brown 35°, index red 0°; right index purple
  315°, middle blue 270°, ring 225°, pinky cyan 180°), translucent keys (100 % saturation, 70 % lightness, 35 %
  opacity), the key relief (a saturated edge 20 points darker under the key, a soft drop shadow, a light border).
- The thin white Noto Sans type (weight 300) at 0.4 of a key, words at 0.3, the space bar caption and AltGr at 0.28.
- Black Tab, Caps Lock (🔒), Shift, Backspace, Enter, bottom row and space bar; the ISO bottom row reads Ctrl, Win,
  Alt, « Ergopti v2.2 » (7 units), AltGr, Ctrl, Option.
- The frame (translucent grey, dark border, white glow, padding a fiftieth of the keyboard), the key sizes (a
  sixteenth of 40vw + 25vh on the presentation boards, of 50vw on the reference board) and the option bar 5vh under
  the frame.
- The frequency heat map from cyan (rare) to red (frequent) over white-tinted keys, Ergopti's home row in one pink
  hue and the hand-drawn AZERTY row in one blue hue.

Kept from the new display and restyled: the other layers of a key small in its corners, the SVG and PNG downloads
in a bar above the frame in the option bar's style (shown unless a page turns them off: the eight-key home row
figure does), and the legend and table disclosures in one quiet line under the frame.

## Contrast (WCAG 1.4.6, 7:1)

The old palette, restored as the default, puts white type on keys that read below 7:1. Measured on the pixels by
the site accessibility gate's HTML_CodeSniffer check (`G17.Fail.SvgPixels`, French, both schemes), new against dev:
25 texts on `/ergopti`, 88 on `/ergopti/presentation`; nothing else is new (the reflow and clipping a first draft
had were fixed). Every pair stays above 4.5:1 (AA):

| Keys                             | Key colour under the text              | White on it   |
| -------------------------------- | -------------------------------------- | ------------- |
| right pinky (cyan, 180°)         | rgb(41, 115, 150)                      | 5.2 to 5.6:1  |
| left ring (olive, 60°)           | rgb(94, 110, 89)                       | 5.45 to 5.8:1 |
| left pinky (green, 115°)         | rgb(45, 109, 85)                       | 6.1 to 6.6:1  |
| left middle (brown, 35°)         | rgb(94, 88, 91)                        | 6.95 to 7.3:1 |
| frequency heat map, steps 0 to 7 | rgb(54, 119, 130) to rgb(115, 121, 73) | 4.61 to 5.7:1 |

The colours were not darkened. The corner symbols are full white (at 78 % opacity they fell to 3.9:1 on cyan). The
drawings switch to dev's contrast look, every legend at 7:1, when the accessibility menu's high contrast is on
(`data-a11y-contrast="high"`). Whether the default may stay below 7:1 (a baseline entry for these findings) is the
maintainer's decision.
