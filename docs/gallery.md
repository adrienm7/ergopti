<!-- docs/gallery.md -->

# Ergoptia in action

Moved from the root README (2026-12-20).

## The Ergopti layout

An open-source keyboard layout designed to minimise finger travel and same-finger
bigrams while remaining immediately usable — numbers stay on the top row, and the
most common shortcuts (<kbd>Ctrl</kbd>+<kbd>A/C/V/X/Z</kbd>) stay on the left hand.

![Base layer](../apps/site/src/web/static/img/ergopti_visuel.jpg)

|                        |                                                                              |
| ---------------------- | ---------------------------------------------------------------------------- |
| **Languages**          | French · English · Code                                                      |
| **Platforms**          | Windows · macOS · Linux                                                      |
| **Numbers**            | Direct access on the top row                                                 |
| **AltGr layer**        | Programming symbols, logically placed                                        |
| **Special characters** | Full French typographic support (accented capitals, ligatures, punctuation…) |

**AltGr layer** — programming symbols grouped for memorability:

![AltGr layer](../apps/site/src/web/static/img/ergopti_altgr.jpg)

**Ctrl layer** — standard shortcuts preserved on the left side:

![Ctrl layer](../apps/site/src/web/static/img/ergopti_ctrl.jpg)

## The Ergoptia suite

> **Ergopti+ is now Ergoptia.** Since 1.2.0 the application has its new name
> and its layout editor is Ergopti Lab; an installed copy updates itself to
> Ergoptia and keeps its settings. The keyboard layouts keep their names.

Ergoptia is the companion software — a complete typing-automation layer that runs
on **any** layout (AZERTY, QWERTY, Bépo, …). The Ergopti layout unlocks extra
bonuses, but is entirely optional. Everything is **free, open-source and
local-first, with no account and no telemetry**: typing data never leaves the
machine unless you choose a remote AI API instead of a local model. The app's
[network connections](network-connections.md) are all listed.

![Base layer +](../apps/site/src/web/static/img/ergopti_plus.jpg)

| Feature                  |                                                                                                                                             |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------- |
| **Hotstrings**           | ~3 000 ready-made corrections and expansions, plus your own — with the magic <kbd>★</kbd> key (`pex★` → `par exemple`, `el★e` → `elle`)     |
| **Local AI predictions** | Sentence completion and correction via Ollama or MLX (Apple Silicon), 110-model curated catalogue; optional remote APIs with encrypted keys |
| **Tap-holds**            | 7 default dual-role keys (tap = action, hold = modifier) + a home-row navigation layer                                                      |
| **Trackpad gestures**    | 36 gesture slots + 3 continuous axes on macOS (10 slots on Windows)                                                                         |
| **Typing metrics**       | Local SQLite dashboards (WPM over time, delegated keystrokes, n-grams, heatmaps) + a floating live WPM widget                               |
| **Fully configurable**   | 335 settings, 21 interface languages, every feature optional and toggleable from the menu                                                   |

The three drivers share a single source of truth (`apps/ergoptia/src/_shared/`)
for hotstrings, the LLM catalogue, locales, menus and webview UIs — so Windows,
macOS and Linux behave the same by construction.

## Clips

Each clip is rendered from the driver's own windows and data by the
[`apps/video/`](../apps/video/README.md#storyboard) project, so it shows the current UI.

<table>
<tr>
<td width="50%"><b>Works on every system</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/three-os.gif" alt="Hotstrings firing on Windows, macOS and Linux"></td>
<td width="50%"><b>The tray menu</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/menu.gif" alt="Every feature in the tray menu"></td>
</tr>
<tr>
<td width="50%"><b>Tap-holds</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/tap-holds.gif" alt="One key with a tap action and a hold action"></td>
<td width="50%"><b>Navigation layer</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/nav-layer.gif" alt="Arrows, words and selections on the home row"></td>
</tr>
<tr>
<td width="50%"><b>Shortcuts</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/shortcuts.gif" alt="Win + letter shortcuts, each re-assignable"></td>
<td width="50%"><b>Wrap any selection</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/shortcut-wrap.gif" alt="Typing a bracket or a quote wraps the selected text"></td>
</tr>
<tr>
<td width="50%"><b>Trackpad gestures</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/gestures.gif" alt="Three-finger tap and swipe gestures"></td>
<td width="50%"><b>Your own hotstrings</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/personal-hotstrings.gif" alt="Creating a hotstring in the editor, then using it"></td>
</tr>
<tr>
<td width="50%"><b>A few keys, a whole phrase</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/extreme-hotstrings.gif" alt="Short abbreviations and an AI prediction writing a sentence"></td>
<td width="50%"><b>Typing metrics</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/metrics.gif" alt="The typing metrics dashboard: savings, speed, words, shortcuts"></td>
</tr>
<tr>
<td width="50%"><b>Screen time</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/screen-time.gif" alt="Time spent per application"></td>
<td width="50%"><b>AI predictions</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/ai-predictions.gif" alt="A prediction tooltip fixing and completing a sentence"></td>
</tr>
<tr>
<td width="50%"><b>AI in every app</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/ai-everywhere.gif" alt="Predictions in a terminal, an IDE, a browser, Teams and WhatsApp"></td>
<td width="50%"><b>Local models or an API</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/ai-local.gif" alt="The model catalogue window"></td>
</tr>
<tr>
<td width="50%"><b>Rewrite, translate, ask</b><br><img src="../apps/site/src/web/static/media/ergopti_plus/ai-actions.gif" alt="AI actions on a selected sentence"></td>
<td></td>
</tr>
</table>
