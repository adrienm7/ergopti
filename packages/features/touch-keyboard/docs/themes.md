# Themes and their pictures

`theme-designs.cjs` (`tools/codegen/touch-keyboard/themes/`) names each theme; `build-themes.cjs` draws the pictures and
writes `themes.json` and `scenes/`. Run it after a change: `npm run test:js` refuses files that differ from the designs.

## Why text and not images

Each system replays the text once with its own drawing calls, at the size of its screen, and keeps the result: nothing is
blurred, and the 79 pictures weigh about 0.2 MB compressed for both shapes of a keyboard. iOS carries them, since a
keyboard there may have no network. Android downloads them in one file published beside the app, once a page shows them or
a theme with a picture is worn; a theme has its colors alone until then.

## The format

A file holds two pictures with an empty line between them: 1000 × 700 for a tall keyboard, 1000 × 360 for a wide one.
Each is scaled to cover the keyboard, centered. One line draws one thing, its first letter says what:

| Line                           | Meaning                                                                     |
| ------------------------------ | --------------------------------------------------------------------------- |
| `C rrggbb a`                   | The paint is one color; `a` is its opacity in percent                       |
| `L x1 y1 x2 y2 (at rrggbb a)…` | The paint is a gradient from a point to another; `at` is a place in percent |
| `R x y r (at rrggbb a)…`       | The paint is a gradient from a center outward                               |
| `B`                            | Paints the whole picture                                                    |
| `F path`                       | Fills a path                                                                |
| `S width path`                 | Draws a path as a line with round ends and corners                          |
| `O (x y r)…`                   | Fills dots                                                                  |
| `D name` … `E`                 | Defines a symbol, drawn around 0,0                                          |
| `U name (x y size angle)…`     | Places it: the size in percent, the angle in degrees, clockwise             |

A path has the letters `M`, `L`, `Q`, `C` and `Z`, each once per piece, with absolute numbers. A symbol starts with the
paint of the line that places it, and what it paints ends with it.

## Contrast

Every point of a picture is a mix of the colors laid on it, so its darkest and its brightest channels are known without
drawing. The gate proves that keys of at most 90 % opacity make every letter read at 7:1 and every sign at 4.5:1 over both
ends. On the phone, a key is as opaque as the darkest and the brightest point behind that very key ask for, and no more:
the picture shows where it is calm. A photo of the person gets the same rule. Both phones answer the cases of
`tests/android/unit/key_opacity_vectors.json`. A sign without a key of its own gets the color of the background, as faint
as reading allows; the bar hides the picture alike from end to end; and who asks the system for less transparency gets
whole keys.

## Palettes

The colors of others are under a free license, read at its source; `palettes` in `themes.json` holds the notices, which
the applications show.
