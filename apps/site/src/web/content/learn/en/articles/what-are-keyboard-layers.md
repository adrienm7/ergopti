---
type: article
slug: what-are-keyboard-layers
locale: en
title: What are keyboard layers?
summary: A layer is a second set of meanings for the same keys. Hold or switch on a layer key and the letters become arrows, numbers or symbols; let go and they are letters again. Shift and AltGr are small layers built into every layout; firmware and apps add bigger ones.
description: 'Keyboard layers explained: shift levels and AltGr, momentary, toggle and one-shot layers, navigation, symbol and number layers, and how to design one.'
category: input
sources:
  - title: Layers
    url: https://docs.qmk.fm/feature_layers
    publisher: QMK
    accessed: 2026-12-21
  - title: One Shot Keys
    url: https://docs.qmk.fm/one_shot_keys
    publisher: QMK
    accessed: 2026-12-21
  - title: Tri Layer
    url: https://docs.qmk.fm/features/tri_layer
    publisher: QMK
    accessed: 2026-12-21
  - title: Layers
    url: https://zmk.dev/docs/keymaps/behaviors/layers
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: Sticky Layer Behavior
    url: https://zmk.dev/docs/keymaps/behaviors/sticky-layer
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: Kanata configuration guide
    url: https://raw.githubusercontent.com/jtroo/kanata/main/docs/config.adoc
    publisher: kanata
    accessed: 2026-12-21
  - title: How to further enhance XKB configuration
    url: https://www.x.org/releases/current/doc/xorg-docs/input/XKB-Enhancing.html
    publisher: X.Org Foundation
    accessed: 2026-12-21
  - title: French (Standard, AZERTY) keyboard
    url: https://learn.microsoft.com/en-us/globalization/keyboards/kbdfrna
    publisher: Microsoft
    accessed: 2026-12-21
  - title: Use the Keyboard Viewer on Mac
    url: https://support.apple.com/guide/mac-help/use-the-keyboard-viewer-on-mac-mchlp1015/mac
    publisher: Apple
    accessed: 2026-12-21
last_reviewed: 2026-12-21
related_terms:
  - layer
  - base-layer
  - navigation-layer
  - symbol-layer
  - number-layer
  - shift-level
  - altgr
  - modifier-key
  - layer-tap
  - one-shot-key
  - qmk
  - zmk
  - kanata
  - xkb
related:
  - article:what-are-home-row-mods
  - article:what-are-ortholinear-and-split-keyboards
  - article:how-to-make-a-custom-keyboard-layout
  - article:what-is-a-hotstring
keywords:
  - what are keyboard layers
  - keyboard layer explained
  - navigation layer
  - symbol layer
  - number layer
  - momentary layer vs toggle layer
  - one shot layer
  - qmk layers
  - zmk layers
  - kanata layers
  - arrow keys on home row
  - altgr layer
pages:
  - ergoptia
  - ergoptia-features
  - ergopti
---

A full keyboard has more than a hundred keys. A small one can have forty, or
fewer. Both can type the same things because of layers: the same physical keys
mean different things depending on which layer is active. This article
explains what a layer is, the ways to reach one, the layers people build most,
and where layers can live.

## What is a keyboard layer?

A [layer](term:layer) is a complete set of meanings for the keys. The
[base layer](term:base-layer) is what you get with no key held: the letters of
your [keyboard layout](term:keyboard-layout). Another layer can put arrows,
numbers or symbols on the same keys. A key, often under a thumb, makes that
layer active.

Think of transparent sheets laid over the keyboard. Each sheet writes new
labels on some keys. The top sheet wins; where it has no label, you see the
sheet below. QMK works exactly like that: it checks the active layers from the
top down, and a key marked transparent (`KC_TRNS`) lets the press fall through
to the layer below.

::demo{name="layer-switcher"}

## How are layers different from modifiers and shift levels?

These three ideas are close, and the words are often mixed up.

- A [modifier key](term:modifier-key) such as Ctrl, Alt or the Windows or
  Command key does not change what a key types. It changes what the
  application does with it: Ctrl+C means "copy" because the application reads
  Ctrl and C together.
- A [shift level](term:shift-level) is a column of characters in the layout
  itself. Shift is the simplest one: it turns `a` into `A`. The X.Org
  documentation of [XKB](term:xkb), the Linux keyboard system, calls these
  columns "(shift) levels": the values reached by combinations of Shift and
  other modifiers.
- A layer, in the wider sense used by keyboard enthusiasts, can change every
  key into anything at all: a character, an arrow, a shortcut, a mouse click,
  or a key that switches to yet another layer.

So Shift is a small layer that only covers characters. A navigation layer is
a big one that sends arrow keys and shortcuts.

### Is AltGr a layer?

Yes, in practice. [AltGr](term:altgr), the right Alt key on many European
keyboards, reaches a third and often a fourth shift level. On a French
[AZERTY](term:azerty) keyboard, AltGr gives characters such as `@`, `#`, `€`
and the brackets. Microsoft's page for the French (Standard, AZERTY) keyboard
lets you hover Shift, Caps or AltGr to see each state of the layout. On a Mac,
Option plays a similar role: Apple's Keyboard Viewer guide says that to see
more characters you can type, you "press one or more modifier keys (such as
Option and Shift)". On Linux, XKB reaches the third level with a key bound to
`ISO_Level3_Shift`.

A layout's AltGr level is limited to characters, but it is a layer that every
computer already understands, with no software. That is why some layouts,
[Ergopti](page:ergopti) among them, put programming symbols there.

::demo{name="altgr-layer-demo"}

## How do you switch to a layer?

There are a few standard ways. QMK and ZMK use these names.

### Momentary layer

The layer is active only while you hold the key. Let go and you are back on
the base layer. QMK writes it `MO(layer)`, ZMK `&mo`, and kanata
`layer-while-held`. It is the most common choice, because you can never get
"stuck" in the wrong layer.

### Layer-tap

A [layer-tap](term:layer-tap) key types a normal key when tapped and holds a
layer when held: QMK's `LT(layer, kc)`, ZMK's Layer-Tap. A thumb key can be
Space on a tap and the navigation layer on a hold. It uses the same timing
logic as the tap-hold keys explained in
[What are home row mods?](article:what-are-home-row-mods).

### Toggle layer

Press once to switch the layer on, press again to switch it off: QMK's
`TG(layer)`, ZMK's `&tog`. It suits a layer you use for a long time, such as a
number pad while entering figures. QMK's `TT(layer)` mixes both: it acts as a
momentary key when held and toggles after repeated taps.

### Switch to a layer

QMK's `TO(layer)` and ZMK's `&to` turn on one layer and turn off all the
others except the default one. kanata's `layer-switch` changes the base layer
until another switch. These are useful to change modes: for example, a gaming
layer without tap-hold keys.

### One-shot layer

A [one-shot key](term:one-shot-key) stays active for the next key press only.
QMK says one-shot keys "remain active until the next key is pressed, and then
are released". `OSL(layer)` does that for a layer, and ZMK's sticky layer
`&sl` does too, releasing after 1000 ms by default if you press nothing.
kanata has a `one-shot` action. One-shot layers avoid holding a key, which
some people find easier on the hands.

### Two keys for a third layer

QMK's Tri Layer feature turns on a third "adjust" layer when both its lower
and upper layer keys are held. ZMK offers conditional layers for the same
purpose. It is a way to reach rare functions without a dedicated key.

## What are the most useful layers?

### Navigation layer

A [navigation layer](term:navigation-layer) puts the arrow keys, Home, End,
Page Up and Page Down under the fingers of the home row. You hold the layer
key with one hand and move the cursor with the other, without reaching for the
arrow cluster or the mouse. Many people put the arrows where Vim users know
them (H J K L) or as an inverted T on the right hand. Selection, word jumps
and shortcuts such as undo, cut, copy and paste often share the layer.

### Symbol layer

A [symbol layer](term:symbol-layer) groups brackets, operators and punctuation
that are awkward to reach on the base layer: `{ } [ ] ( ) < > = + - * / \ | &`.
Programmers use it most. A common rule is to keep pairs together, such as `(`
next to `)`, so the fingers learn them as one gesture.

### Number layer

A [number layer](term:number-layer) brings the digits down to the home row,
often in the shape of a phone or calculator keypad under one hand. It removes
the long stretch to the number row and makes a keyboard without a number row
usable.

### Function and media layer

F1 to F12, volume, brightness and media keys rarely need a place of their own.
They fit on a layer reached by a toggle or a two-key combination.

## Why do small keyboards depend on layers?

A [compact keyboard](term:compact-keyboard) drops the number row, the arrow
cluster or the function row to keep every key close to the hands. A
[split keyboard](term:split-keyboard) with a [thumb cluster](term:thumb-cluster)
may have only a few dozen keys. The missing keys move to layers. With a good
layer design, the fingers barely leave the home row, at the cost of learning
where everything went. See
[What are ortholinear and split keyboards?](article:what-are-ortholinear-and-split-keyboards).

## Where can layers live?

### In the keyboard's firmware

[Keyboard firmware](term:keyboard-firmware) such as [QMK](term:qmk) and
[ZMK](term:zmk) runs inside the keyboard. The keyboard sends the final keys to
the computer, so layers work on every operating system without any software.
QMK's `LT` and `LM` keys only reach layers 0 to 15, because of how its
keycodes are stored. You need a keyboard that runs one of these firmwares.

### In the operating system's layout

A layout file, such as a Windows [KLC file](term:klc-file), a macOS
[.keylayout file](term:keylayout-file) or an XKB symbols file on Linux, can
define shift levels: Shift, AltGr or Option, and their combinations. These work
everywhere on that computer, with no extra program. But a layout can only
produce characters and [dead keys](term:dead-key). It cannot send an arrow
key, a shortcut or a click. You can learn more in
[How to make a custom keyboard layout](article:how-to-make-a-custom-keyboard-layout).

### In software on the computer

Remapping software reads each key and rewrites it, so it can add real layers to
any keyboard. [kanata](term:kanata) runs on Windows, macOS and Linux;
[Karabiner-Elements](term:karabiner-elements) runs on macOS;
[AutoHotkey](term:autohotkey) scripts can do it on Windows. The trade-off: the
layer exists only on computers where the software runs.

### What does Ergoptia do?

[Ergoptia](page:ergoptia), the free companion app of the Ergopti layout,
includes a navigation layer on Windows, macOS and Linux {{data:platforms.ergoptia.linux.badge}}. By default you reach
it by holding the left Alt key (the left Command key on macOS); a tap on the
same key gives Backspace. On the physical keys where QWERTY has S and D, the
layer gives up and down arrows; on K and L, left and right; on J and ;, a word
backwards and forwards. The top row selects by character, word and line, and
the bottom row edits whole lines and places windows. On Windows and Linux the
number row sets how many times the next action repeats; on macOS it gives F1
to F12.

The layer is data, not code: Ergoptia ships a recommended preset and you can
change any key. Each system builds it its own way. On Windows the app
registers the layer's keys through AutoHotkey, on macOS it writes a
Karabiner-Elements rule, and on Linux {{data:platforms.ergoptia.linux.badge}} its own
tap-hold engine runs the layer. Ergoptia can also bring Ergopti's AltGr symbol
layer to other layouts, such as AZERTY. The
[Ergoptia features page](page:ergoptia-features) shows the layer for each
system.

## How do you design your own layer?

1. **Start with one layer.** Navigation is usually the one that pays back
   fastest. Add symbols or numbers later.
2. **Choose a reliable layer key.** A thumb key is ideal. Prefer a momentary
   key or a layer-tap on a key you rarely roll over, so the layer never sticks
   on by mistake.
3. **Put the most used keys on the home row.** Arrows and the most frequent
   symbols deserve the strongest fingers. Keep rare items on the top and
   bottom rows.
4. **Use the other hand.** Put the layer key on one hand and its keys on the
   other, so one hand holds while the other moves.
5. **Keep shapes simple.** Arrows in a line or an inverted T, digits like a
   keypad, pairs of brackets side by side. Shapes are easier to remember than
   lists.
6. **Leave keys transparent.** Keys you do not need on the layer can fall
   through to the base layer, so Shift or Ctrl still work while it is active.
7. **Print or show a map.** Until your fingers know it, keep a picture of the
   layer nearby, and change one key at a time.

## What should you remember?

- A layer gives the same keys a second set of meanings; the base layer is your
  normal layout.
- Shift and AltGr are small layers made of characters; a full layer can also
  send arrows, shortcuts and clicks.
- You reach a layer by holding a key (momentary or layer-tap), toggling it,
  switching to it, or using it for one key (one-shot).
- Navigation, symbol and number layers are the most common, and they make
  small keyboards practical.
- Layers live in firmware (QMK, ZMK), in an OS layout (characters only) or in
  software (kanata, Karabiner-Elements, AutoHotkey,
  [Ergoptia](page:ergoptia)).
