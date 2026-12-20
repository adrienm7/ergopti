<!-- docs/audits/site-keyviz-classic-style-2026-12-20/README.md -->

# Keyboard display: the first site's look restored

Maintainer request of 2026-12-20: the site's keyboard drawings (`@ergopti/keyviz`) get back the look they had on dev
commit `a2dea9b9fb` (2026-11-20), keeping the new `.keylayout` data source. Screenshots: Chromium, 1440 px wide,
1000 px high; the target served by `vite dev` at `a2dea9b9fb` (after `npm ci`), the restored look by `npm run dev`
(its `predev` runs `build-site-static`), dev before the change from a `npm run build` of `244bbd1c19`.

## The images

| File                                       | What it shows                                                   |
| ------------------------------------------ | --------------------------------------------------------------- |
| `0-side-by-side.png`                       | `/ergopti`: target, dev before the change, restored             |
| `1-target-a2dea9b9fb-ergopti-1440.png`     | `/ergopti` at `a2dea9b9fb`, the look to restore                 |
| `2-before-dev-244bbd1c19-ergopti-1440.png` | `/ergopti` on dev before the change                             |
| `3-after-restored-ergopti-1440.png`        | `/ergopti` restored                                             |
| `4-keys-zoom-2x.png`                       | the keys at twice the size, target and restored: the adjustment |
| `5-presentation-target.png`                | `/ergopti/presentation`, every drawing, at `a2dea9b9fb`         |
| `6-presentation-restored.png`              | `/ergopti/presentation`, every drawing, restored                |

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

Kept from the new display and restyled: the other layers of a key small in its corners (full white, quiet by their
size and weight), the SVG and PNG downloads in a bar above the frame in the option bar's style (shown unless a page
turns them off: the eight-key home row figure does), and the legend and table disclosures in one quiet line under
the frame.

## Contrast: the adjusted colours (WCAG 1.4.6, 7:1)

White type on the old palette read under 7:1 on the lighter hues. The type is already white, and the gate measures
it on the pixels under the glyphs with the text and its shadow taken out, so neither a lighter label nor a shadow
or an outline could reach 7:1. Only the key's face changed, in its own hue, and only on the colours that failed: the
smallest change of its saturation and lightness that brings the colour a visitor sees (the face over the board) to
about 7.5:1, darkening that colour in perceptual lightness only (OKLab, hue and chroma kept). The edge, the border,
the opacity and every colour already at 7:1 keep the old values.

Face: `hsla(hue, saturation, lightness, opacity)` in keyviz.css and siteKeyboard.css. Seen: the median colour on the
site. Before: the gate's lowest reading (`G17.Fail.SvgPixels`) or the lowest key measured on the pixels. After: the
lowest key measured on the pixels; the gate reads no failure on `/ergopti` and `/ergopti/presentation`.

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
