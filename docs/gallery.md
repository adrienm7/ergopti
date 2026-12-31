<!-- docs/gallery.md -->

# Ergoptia in action

Moved from the root README (2026-12-20).

## The Ergopti layout

An open-source keyboard layout designed to minimize finger travel and same-finger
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

<!-- features:begin (npm run codegen:user-features) -->

| Feature                                                                                                                                                                                                    | Windows         | macOS           | Linux           | Android         | iOS             |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------- | --------------- | --------------- | --------------- | --------------- |
| [**Hundreds of layouts**](../apps/ergoptia/docs/features.md#phone-layouts)<br>The keyboard types with AZERTY, BÉPO, QWERTY, Ergopti or any other layout of the library.                                    | In another form | In another form | In another form | Yes             | Yes             |
| [**A word drawn with one finger**](../apps/ergoptia/docs/features.md#swipe-typing)<br>One finger slides from letter to letter without lifting, and the word is written.                                    | No              | No              | No              | Yes             | Yes             |
| [**Text expansion**](../apps/ergoptia/docs/features.md#text-expansion)<br>A few letters and the ★ key write a whole phrase, in any program.                                                                | Yes             | Yes             | Yes             | In another form | In another form |
| [**Your own abbreviations**](../apps/ergoptia/docs/features.md#personal-hotstrings)<br>Select a text, add it, and a few letters write it from then on.                                                     | Yes             | Yes             | Yes             | In another form | In another form |
| [**Abbreviations on the phone**](../apps/ergoptia/docs/features.md#phone-hotstrings)<br>A few letters and the ★ key write the whole word, and the bar shows it first.                                      | In another form | In another form | In another form | Yes             | Yes             |
| [**Suggested words**](../apps/ergoptia/docs/features.md#word-suggestions)<br>The bar offers the end of the word, then the next one.                                                                        | In another form | In another form | In another form | Yes             | Yes             |
| [**Emojis with their search**](../apps/ergoptia/docs/features.md#emojis)<br>Every emoji is there, found by a word and ranked by use.                                                                       | Yes             | Yes             | Yes             | Yes             | Yes             |
| [**What was copied before**](../apps/ergoptia/docs/features.md#clipboard-history)<br>Copied texts and pictures stay at hand, to paste them again.                                                          | Yes             | Yes             | Yes             | Yes             | Yes             |
| [**Typos corrected offline**](../apps/ergoptia/docs/features.md#offline-dictionary)<br>A dictionary on the computer fixes typing mistakes and offers the end of a word.                                    | Yes             | Yes             | Yes             | In another form | In another form |
| [**French accents and hyphens**](../apps/ergoptia/docs/features.md#french-corrections)<br>Missing accents, ligatures, hyphens and apostrophes of French are fixed as you type.                             | Yes             | Yes             | Yes             | Yes             | Yes             |
| [**Correction as you type**](../apps/ergoptia/docs/features.md#phone-correction)<br>Space ends the word and corrects it, and the bar shows the correction first.                                           | In another form | In another form | In another form | Yes             | Yes             |
| [**Arrows under the fingers**](../apps/ergoptia/docs/features.md#navigation-layer)<br>While one key is held, the letters move the cursor, select text and arrange windows.                                 | Yes             | Yes             | Yes             | In another form | No              |
| [**One key, two jobs**](../apps/ergoptia/docs/features.md#tap-hold-keys)<br>A key does one thing when tapped, and another when held.                                                                       | Yes             | Yes             | Yes             | In another form | No              |
| [**Move and arrange windows**](../apps/ergoptia/docs/features.md#window-actions)<br>A key or a gesture puts a window to one side, in a corner or on the other screen.                                      | Yes             | Yes             | Yes             | Not possible    | Not possible    |
| [**Touchpad gestures**](../apps/ergoptia/docs/features.md#touchpad-gestures)<br>A tap or a swipe with two to five fingers runs the action of your choice.                                                  | Yes             | Yes             | Yes             | In another form | In another form |
| [**Shortcuts of your own**](../apps/ergoptia/docs/features.md#keyboard-shortcuts)<br>Any action of the app can be given to a shortcut.                                                                     | Yes             | Yes             | Yes             | In another form | Not possible    |
| [**AI that finishes the sentence**](../apps/ergoptia/docs/features.md#ai-suggestions)<br>After a short pause, a model on the computer suggests the next words.                                             | Yes             | Yes             | Yes             | Not yet         | Not yet         |
| [**Typing statistics**](../apps/ergoptia/docs/features.md#typing-statistics)<br>The speed and the mistakes are measured, on the device only.                                                               | Yes             | Yes             | Yes             | Yes             | Yes             |
| [**Any layout, without installing it**](../apps/ergoptia/docs/features.md#layout-emulation)<br>Ergopti, BÉPO, Colemak or another layout types at once, over the one of the system.                         | Yes             | Yes             | Yes             | In another form | In another form |
| [**One half for each hand**](../apps/ergoptia/docs/features.md#split-keyboard)<br>The keyboard splits so that the thumbs reach every letter: on a phone held upright too, when its keys stay large enough. | No              | No              | No              | Yes             | Yes             |
| [**A real keyboard too**](../apps/ergoptia/docs/features.md#real-keyboard)<br>A Bluetooth or USB keyboard types with the same layout.                                                                      | In another form | In another form | In another form | Yes             | Not possible    |
| [**Themes and colors**](../apps/ergoptia/docs/features.md#keyboard-themes)<br>Ready themes, light or dark, change every color at once.                                                                     | No              | No              | No              | Yes             | Yes             |
| [**The app in 21 languages**](../apps/ergoptia/docs/features.md#interface-languages)<br>Menus, windows and messages speak the language of the system, or another one.                                      | Yes             | Yes             | Yes             | Not yet         | Not yet         |

[All 135 features](../apps/ergoptia/docs/features.md), system by system.

<!-- features:end -->

The three drivers share a single source of truth (`apps/ergoptia/src/common/`)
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
