---
type: article
slug: how-to-choose-a-keyboard-layout
locale: en
title: Which keyboard layout should you choose?
summary: Choose a keyboard layout by what you type (English, French, both, or code). Look too at where you type it (your own computer or shared ones), which shortcuts you need, and your keyboard. Then compare a few candidates on the same text and settings, and pick the one whose trade-offs suit you.
description: A neutral guide to choosing a keyboard layout by language, shortcuts, OS support, shared computers, hardware, goals and fair comparisons.
category: layouts
sources:
  - title: Windows keyboard layouts
    url: https://learn.microsoft.com/en-us/globalization/windows-keyboard-layouts
    publisher: Microsoft Learn
    accessed: 2026-12-22
  - title: Manage the input and display language settings in Windows
    url: https://support.microsoft.com/en-us/windows/manage-the-input-and-display-language-settings-in-windows-12a10cb4-8626-9b77-0ccb-5013e0c7c7a2
    publisher: Microsoft Support
    accessed: 2026-12-22
  - title: Keyboard shortcuts in Windows
    url: https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
    publisher: Microsoft Support
    accessed: 2026-12-21
  - title: Write in another language on Mac
    url: https://support.apple.com/guide/mac-help/use-input-sources-to-type-in-other-languages-mchlp1406/mac
    publisher: Apple Support
    accessed: 2026-12-22
  - title: Mac keyboard shortcuts
    url: https://support.apple.com/en-us/102650
    publisher: Apple Support
    accessed: 2026-12-21
  - title: X Keyboard Configuration Database
    url: https://www.freedesktop.org/wiki/Software/XKeyboardConfig/
    publisher: freedesktop.org
    accessed: 2026-12-21
  - title: QMK Firmware documentation
    url: https://docs.qmk.fm/
    publisher: QMK
    accessed: 2026-12-21
  - title: Colemak
    url: https://colemak.com/
    publisher: colemak.com
    accessed: 2026-12-22
  - title: Colemak Mod-DH
    url: https://colemakmods.github.io/mod-dh/
    publisher: Colemak Mods
    accessed: 2026-12-22
  - title: The Workman Keyboard Layout Philosophy
    url: https://workmanlayout.org/
    publisher: OJ Bucao
    accessed: 2026-12-21
  - title: Disposition de clavier bépo
    url: https://bepo.fr/wiki/Accueil
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Ergo-L
    url: https://ergol.org/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Optimot
    url: https://optimot.fr/
    publisher: Patrick Jamet
    accessed: 2026-12-22
  - title: Analysis of Alternative Keyboards Using Learning Curves (Anderson, Mirka, Joines, Kaber, Human Factors 51(1), 2009)
    url: https://stacks.cdc.gov/view/cdc/216747
    publisher: CDC Stacks
    accessed: 2026-12-22
  - title: 'French keyboard: a voluntary standard to make it easier to enter all characters'
    url: https://www.afnor.org/en/news/electrotechnologies/french-keyboard-voluntary-standard/
    publisher: AFNOR
    accessed: 2026-12-22
  - title: United States-Dvorak keyboard
    url: https://learn.microsoft.com/en-us/globalization/keyboards/kbddv
    publisher: Microsoft Learn
    accessed: 2026-12-22
  - title: 'Analysis of Alternative Keyboards Using Learning Curves, full accepted manuscript (Anderson et al.)'
    url: https://dr.lib.iastate.edu/server/api/core/bitstreams/ec373572-340a-49ba-be66-a29c8bee9d3b/content
    publisher: Iowa State University Digital Repository
    accessed: 2026-12-22
last_reviewed: 2026-12-22
related_terms:
  - keyboard-layout
  - qwerty
  - azerty
  - bepo
  - colemak
  - ergo-l
  - optimot
  - ergopti
  - dead-key
  - row-stagger
  - ortholinear-keyboard
  - corpus
related:
  - article:what-is-keyboard-layout-optimization
  - article:how-to-learn-a-new-keyboard-layout
  - article:typing-metrics-explained
  - article:how-to-type-french-on-a-keyboard
  - article:what-are-ortholinear-and-split-keyboards
  - article:how-to-make-a-custom-keyboard-layout
keywords:
  - which keyboard layout should I choose
  - how to choose a keyboard layout
  - best keyboard layout for French and English
  - alternative to AZERTY
  - alternative to QWERTY
  - Colemak vs Dvorak vs BÉPO
  - keyboard layout for programming
pages:
  - lab-compare
  - lab-try
  - ergotype
  - ergopti
  - ergopti-installation
  - ergoptia
---

Pick a keyboard layout in four steps: list the languages you type, decide
whether you must keep the usual shortcuts and work on shared computers, check
your keyboard and operating system, then compare two or three candidates on
the same text. No layout is best for everyone. The right one is the one whose
trade-offs you can live with.

## Which keyboard layout should I choose?

Start with a short list rather than a ranking. Answer these questions in
order, and drop every layout that fails one.

1. **What do I type most?** English, French, both, or code.
2. **Where do I type?** Only my own computer, or also shared or locked-down
   work machines.
3. **Which shortcuts must stay put?** Many people need Ctrl+Z, X, C and V under
   the left hand.
4. **Which keyboard do I use?** A standard row-staggered board, an ortholinear
   one, a split one, or several.
5. **What do I want?** More comfort, more speed, fewer awkward movements, or
   easier access to accents and symbols.
6. **How much learning can I afford?** Days, weeks or months of slower typing.

Then try the survivors on your own text, as explained below. If you are not
sure what words like "SFB" or "roll" mean, read
[Typing metrics explained](article:typing-metrics-explained) first.

## What are the main keyboard layouts, and who are they for?

Each layout was designed with a language and a goal in mind. The table gives
the designers' stated target and the mark Ergopti Lab computes on two corpora
(QWERTY = 100 on each corpus; higher means less estimated effort with the Lab's
default settings). A mark depends on the weights, so treat it as one view,
not a verdict.

| Layout                        | Designed for                     | Mark, English Wikipedia                           | Mark, French Wikipedia                            |
| ----------------------------- | -------------------------------- | ------------------------------------------------- | ------------------------------------------------- |
| [QWERTY](term:qwerty)         | English (1870s typewriter)       | {{data:analysis.qwerty.mark.en_wikipedia_1m}}     | {{data:analysis.qwerty.mark.fr_wikipedia_1m}}     |
| [AZERTY](term:azerty)         | French                           | {{data:analysis.azerty.mark.en_wikipedia_1m}}     | {{data:analysis.azerty.mark.fr_wikipedia_1m}}     |
| [Dvorak](term:dvorak)         | English                          | {{data:analysis.dvorak.mark.en_wikipedia_1m}}     | {{data:analysis.dvorak.mark.fr_wikipedia_1m}}     |
| [Colemak](term:colemak)       | English, easy switch from QWERTY | {{data:analysis.colemak.mark.en_wikipedia_1m}}    | {{data:analysis.colemak.mark.fr_wikipedia_1m}}    |
| [Colemak-DH](term:colemak-dh) | English, a Colemak mod           | {{data:analysis.colemak_dh.mark.en_wikipedia_1m}} | {{data:analysis.colemak_dh.mark.fr_wikipedia_1m}} |
| [Workman](term:workman)       | English                          | {{data:analysis.workman.mark.en_wikipedia_1m}}    | {{data:analysis.workman.mark.fr_wikipedia_1m}}    |
| [BÉPO](term:bepo)             | French                           | {{data:analysis.bepo.mark.en_wikipedia_1m}}       | {{data:analysis.bepo.mark.fr_wikipedia_1m}}       |
| [Ergo-L](term:ergo-l)         | French, English and code         | {{data:analysis.ergol.mark.en_wikipedia_1m}}      | {{data:analysis.ergol.mark.fr_wikipedia_1m}}      |
| [Optimot](term:optimot)       | French and English               | {{data:analysis.optimot.mark.en_wikipedia_1m}}    | {{data:analysis.optimot.mark.fr_wikipedia_1m}}    |
| [Ergopti](term:ergopti)       | French, English and code         | {{data:analysis.ergopti.mark.en_wikipedia_1m}}    | {{data:analysis.ergopti.mark.fr_wikipedia_1m}}    |

An English-only layout can look good on a French corpus for a bad reason: if
it cannot type `é` or `ç`, those letters are skipped or replaced, and skipped
letters cost nothing. Always check which characters a layout actually types.

## Which layout is best for French and English?

If you write mostly English, the classic alternatives are Dvorak, Colemak,
Colemak-DH and Workman. Colemak's authors say it is designed for touch typing
in English and that only two keys move between hands compared with QWERTY.
Colemak-DH moves D and H out of the hard-to-reach center columns.

If you write mostly French, you need easy access to `é`, `è`, `à`, `ç`, `ê`,
`œ`, the French quotation marks [« »](term:guillemets) and, ideally, the
[narrow no-break space](term:narrow-no-break-space). [BÉPO](term:bepo) is
based on a statistical study of French. In 2019, AFNOR's NF Z71-300, the
French keyboard standard, included it as one of its two layouts, next to a new
[AZERTY](term:afnor-azerty).

If you write both, look at layouts designed for the pair:
[Ergo-L](term:ergo-l) (French, English and code), [Optimot](term:optimot)
(French and English) and [Ergopti](term:ergopti) (French, English and code).
Each balances the two languages differently. A bilingual layout always accepts
a little more effort in each language than a layout built for only one.

If you write code, check where brackets, braces, `=`, `;` and the backslash
go. Some layouts put them on an [AltGr](term:altgr) layer close to the home
row; others keep them on the number row. Ergopti, for instance, keeps digits
on the number row without Shift and puts programming symbols on its AltGr
layer with memorable positions (AltGr + P gives `+`, for "plus").

To type French accents on any layout, see
[How to type French on a keyboard](article:how-to-type-french-on-a-keyboard).

## Will my keyboard shortcuts still work?

On Windows, Undo, Cut, Copy and Paste are Ctrl+Z, Ctrl+X, Ctrl+C and Ctrl+V;
on a Mac they use Command with the same letters. On QWERTY these four letters
sit together on the bottom-left row, so one hand can press them while the
other holds the mouse. On AZERTY, Z moves to the top row but X, C and V stay.

Changing layout moves the letters, so by default it moves the shortcuts too.
Layouts deal with this in three ways:

- **Keep the letters in place.** Colemak keeps Z, X, C and V where QWERTY has
  them, its site says.
- **Move them and accept it.** On Dvorak, C, V and Z go to the right hand.
- **Keep the left hand, not the same keys.** Ergopti keeps Ctrl+X, C, V and Z on
  the left hand: they are pressed on the keys that type Ê, É, À and È.

Software can also help. A [key-remapping](term:key-remapping) tool or a
programmable keyboard ([QMK](term:qmk), [ZMK](term:zmk)) can send the QWERTY
shortcut whatever the layout.

## Can I install it on every computer I use?

Most systems include several layouts. Windows lists, among others, Colemak,
"French (Standard, BÉPO)" and "United States-Dvorak" in its built-in layouts,
and you add one from Language settings. macOS calls layouts "input sources"
and adds them in Keyboard settings. Linux desktops read their layouts from the
X Keyboard Configuration Database ([XKB](term:xkb)), which ships many variants.

For a layout that is not built in, you install a file: a [KLC](term:klc-file)
driver on Windows, a [.keylayout](term:keylayout-file) bundle on macOS, an XKB
file on Linux. That can need administrator rights, which you may not have at
work. Check before you commit:

- Can you install a layout on your work computer?
- Do you often type on other people's machines?
- Do you log in to Windows with a password typed on the sign-in screen? Microsoft
  notes that the layout shown there may differ from the one you use later.

If the answer is "no" or "often", you have options. You can keep your old
layout for those machines; many people who switch keep it (see
[How to learn a new keyboard layout](article:how-to-learn-a-new-keyboard-layout)).
You can use a programmable keyboard that carries the layout in its own
firmware. Or you can use software that emulates the layout over the system
one: [Ergoptia](page:ergoptia), for example, can emulate Ergopti on top of the
current layout without an installer or administrator rights. The installation
steps for Ergopti itself are on the [installation page](page:ergopti-installation).

## Does my keyboard change the choice?

Yes. Most laptops and desktop keyboards are [row-staggered](term:row-stagger):
each row is shifted sideways a little. An [ISO](term:iso-keyboard) board, common
in Europe, has an extra key next to the left Shift that an
[ANSI](term:ansi-keyboard) board lacks.

[Ortholinear](term:ortholinear-keyboard) and
[columnar-staggered](term:columnar-stagger) boards line keys up in columns, and
[split keyboards](term:split-keyboard) often add a
[thumb cluster](term:thumb-cluster). On them, some movements that are awkward
on a laptop become easy, and the other way round. Colemak-DH ships versions for
ISO, ANSI and matrix boards for this reason, and Optimot says it is designed
for traditional boards and six-column ortholinear ones. The article
[What are ortholinear and split keyboards?](article:what-are-ortholinear-and-split-keyboards)
explains the shapes.

When you compare layouts, compare them on the same board. A layout analyzed on
a split board with thumb keys will look better than one analyzed on a laptop,
only because Shift or Enter moved to the thumbs.

## Should I aim for comfort or for speed?

Be honest about the goal.

- **Comfort.** Fewer same-finger pairs, less stretching, less pinky work, more
  letters on the home row. This is what analyzers measure best.
- **Speed.** Faster typing is plausible but not proven. A 2009 study in
  _Human Factors_ reports that Dvorak's own claim of 35% faster typing was
  questioned by later authors. Your technique and practice matter as much as
  the layout.
- **Health.** No layout is a medical treatment. If typing hurts, read
  [Typing ergonomics and RSI](article:typing-ergonomics-and-rsi) and see a
  health professional.

Also count the cost. The same study timed sixteen participants who already
typed on QWERTY on a short passage: about 40 seconds on QWERTY, and still 181
seconds on Dvorak after five practice trials. The drop is real. The authors
conclude that winning the speed back takes considerably longer on Dvorak than
on a split keyboard that keeps the QWERTY letters.

## How do I compare layouts fairly?

A comparison is only fair when everything except the layout stays the same.

1. **Use the same corpus.** Pick a text in your language, or paste your own
   emails, notes or code. A [corpus](term:corpus) of novels says little about
   programming.
2. **Use the same keyboard.** Same format (ISO or ANSI, full size or compact)
   and the same fingering.
3. **Use the same settings.** The same metric weights for every layout.
4. **Check coverage.** Make sure every layout can type every character of the
   text. A missing character must count as a problem, not as a free key.
5. **Look at several metrics.** The overall mark hides details. A layout with
   a great mark may still have one movement you hate.
6. **Type it.** Numbers estimate effort; your hands decide.

The [Comparer](page:lab-compare) of Ergopti Lab follows these rules: one corpus
(or your own text), one board, one set of weights for all layouts, and a clear
mark for layouts that cannot type some letters. [Try a layout](page:lab-try)
lets you type with any layout in the browser before installing it, and
[Ergotype](page:ergotype) lets you practice with it, even if it is not
installed.

## What should you remember?

- Start from what you type: English, French, both, or code.
- Check shortcuts, installation on every computer you use, and your keyboard
  shape before looking at scores.
- Compare candidates on the same text, the same board and the same settings,
  and make sure each one can type every character.
- Comfort gains are well measured; speed gains are uncertain; learning costs
  are real.
- Ergopti is one option for French, English and code; BÉPO, Ergo-L, Optimot,
  Colemak and others may suit you better. Try them before you decide.
