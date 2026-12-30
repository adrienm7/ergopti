---
type: article
slug: what-are-ortholinear-and-split-keyboards
locale: en
title: What are ortholinear, column-staggered and split keyboards?
summary: 'Most keyboards shift each row sideways, a habit left over from typewriter levers. Ortholinear boards line keys up in a grid, column-staggered boards follow finger lengths, and split boards separate the hands. Some designs improve wrist posture, but evidence that they prevent pain is limited.'
description: Row stagger vs ortholinear vs columnar stagger, split and tented keyboards, thumb keys, QMK and ZMK, costs, learning, and what the studies say.
category: hardware
sources:
  - title: QWERTY
    url: https://en.wikipedia.org/wiki/QWERTY
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Keyboard layout
    url: https://en.wikipedia.org/wiki/Keyboard_layout
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Improvement in type-writing machines, US patent 207,559 (C. Latham Sholes, 1878)
    url: https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/0207559
    publisher: United States Patent and Trademark Office
    accessed: 2026-12-21
  - title: Ergonomic keyboard
    url: https://en.wikipedia.org/wiki/Ergonomic_keyboard
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Corne keyboard (crkbd) README
    url: https://raw.githubusercontent.com/foostan/crkbd/main/README.md
    publisher: foostan/crkbd on GitHub
    accessed: 2026-12-22
  - title: Split keyboard (QMK)
    url: https://docs.qmk.fm/features/split_keyboard
    publisher: QMK
    accessed: 2026-12-22
  - title: Split keyboards (ZMK)
    url: https://zmk.dev/docs/features/split-keyboards
    publisher: ZMK
    accessed: 2026-12-22
  - title: ZMK Firmware
    url: https://zmk.dev/
    publisher: ZMK
    accessed: 2026-12-22
  - title: 'Computer Workstations eTool: Keyboards'
    url: https://www.osha.gov/etools/computer-workstations/components/keyboards
    publisher: OSHA
    accessed: 2026-12-22
  - title: Baker NA, Cidboy EL (2006), The effect of three alternative keyboard designs on forearm pronation, wrist extension, and ulnar deviation, a meta-analysis (abstract, PMID 16541983)
    url: https://www.ebi.ac.uk/europepmc/webservices/rest/search?query=EXT_ID:16541983&resultType=core&format=json
    publisher: Europe PMC
    accessed: 2026-12-22
  - title: Rempel D et al. (2007), The effect of six keyboard designs on wrist and forearm postures, Applied Ergonomics (abstract, PMID 16806042)
    url: https://www.ebi.ac.uk/europepmc/webservices/rest/search?query=EXT_ID:16806042&resultType=core&format=json
    publisher: Europe PMC
    accessed: 2026-12-22
  - title: Rempel D et al. (2009), The effects of split keyboard geometry on upper body postures, Ergonomics (abstract, PMID 19308823)
    url: https://www.ebi.ac.uk/europepmc/webservices/rest/search?query=EXT_ID:19308823&resultType=core&format=json
    publisher: Europe PMC
    accessed: 2026-12-22
  - title: Tittiranonda P et al. (1999), Effect of four computer keyboards in computer users with upper extremity musculoskeletal disorders (abstract, PMID 10332518)
    url: https://www.ebi.ac.uk/europepmc/webservices/rest/search?query=EXT_ID:10332518&resultType=core&format=json
    publisher: Europe PMC
    accessed: 2026-12-22
  - title: Hoe VC et al. (2018), Ergonomic interventions for preventing work-related musculoskeletal disorders of the upper limb and neck among office workers (abstract, PMID 30350850)
    url: https://www.ebi.ac.uk/europepmc/webservices/rest/search?query=EXT_ID:30350850&resultType=core&format=json
    publisher: Europe PMC
    accessed: 2026-12-22
  - title: Corne (crkbd) layouts in QMK (info.json)
    url: https://raw.githubusercontent.com/qmk/qmk_firmware/master/keyboards/crkbd/info.json
    publisher: QMK on GitHub
    accessed: 2026-12-22
  - title: The Different Keyboard Sizes and Layouts Explained
    url: https://switchandclick.com/keyboard-sizes/
    publisher: Switch and Click
    accessed: 2026-12-22
last_reviewed: 2026-12-22
related_terms:
  - row-stagger
  - ortholinear-keyboard
  - columnar-stagger
  - split-keyboard
  - tenting
  - thumb-cluster
  - compact-keyboard
  - keyboard-firmware
  - qmk
  - zmk
  - layer
  - iso-keyboard
related:
  - article:typing-ergonomics-and-rsi
  - article:what-are-keyboard-layers
  - article:what-are-home-row-mods
  - article:how-to-make-a-custom-keyboard-layout
keywords:
  - ortholinear vs staggered
  - split keyboard
  - columnar stagger
  - what is an ortholinear keyboard
  - are split keyboards better for your wrists
  - Corne keyboard layout
pages:
  - ergopti
  - lab-compare
  - lab-try
---

On a normal keyboard, each row is shifted a little sideways. Ortholinear keyboards put keys in a
straight grid. Column-staggered keyboards shift columns up or down to match finger lengths. Split
keyboards cut the board in two so each hand sits in front of its own shoulder. They can feel better,
but they take time to learn.

## Why are keyboard rows staggered?

Look at a laptop: the Q row starts a bit left of the A row, which starts left of the Z row. This
[row stagger](term:row-stagger) is a leftover from typewriters. In early typewriters such as
Christopher Latham Sholes's, patented in the United States in 1878, each key sat on a lever. The
offset let the levers pass each other. Computer keyboards no longer have levers, but most kept the
shape.

The stagger has a side effect. Your fingers move mostly straight up and down, but the keys above and
below are offset to the side. On a standard [ISO keyboard](term:iso-keyboard), the bottom row is shifted
furthest, so the left hand reaches down a slanted diagonal to keys like Z, X and C.

::demo{name="keyboard-geometry-switcher"}

## What is an ortholinear keyboard?

An [ortholinear keyboard](term:ortholinear-keyboard) puts keys in a plain grid: every row and every
column lines up, like a calculator keypad. Each finger then moves straight up and down its own
column.

What people like:

- the movement is regular, so it is easy to predict where a key is;
- each finger has a clear column, with no diagonal reach to the bottom row.

What people find hard:

- your habits expect the stagger, so you may have to relearn where some keys are;
- many grid boards are small, so some keys move to [layers](term:layer).

## What is a columnar-stagger keyboard?

Your fingers are not the same length. The middle finger reaches further than the pinky. A
[columnar-stagger](term:columnar-stagger) board shifts each column up or down to follow that curve,
while the keys inside a column stay in a straight line.

The [Corne](term:compact-keyboard) is a well-known example. Its maker describes it as "a split
keyboard with 3x6 column staggered keys and 3 thumb keys" on each half. That is 42 keys in all,
far fewer than the hundred or so of a full-size board.

Some boards go further and curve the key wells into a bowl, such as the Kinesis
Advantage or the Glove80. Our article on [the compromises of
Ergopti](article:ergopti-known-compromises-in-key-placement) mentions these concave boards
when it discusses hard-to-reach keys.

## What is a split keyboard, and what is tenting?

A [split keyboard](term:split-keyboard) separates the left-hand and right-hand keys. Some are one
piece with a gap or an angle in the middle. Others are two separate halves joined by a cable or by
radio. You can then place each half in front of each shoulder, so your wrists do not bend outward.

**Tenting** ([tenting](term:tenting)) raises the inner edge of each half, like a tent roof. Hands
then rest more on their side, like a handshake, instead of fully flat. Wikipedia's article on
ergonomic keyboards calls this the "gable or tenting angle".

These ideas are about three wrist and forearm postures:

- [ulnar deviation](term:ulnar-deviation): the wrist bends sideways toward the little finger;
- [wrist extension](term:wrist-extension): the wrist bends upward;
- forearm pronation: the forearm turns so the palm faces down.

## What are thumb clusters?

On a standard keyboard, both thumbs share one space bar. Many split boards give each thumb a small
group of keys, a [thumb cluster](term:thumb-cluster). The thumbs are strong, so these keys often hold
Space, Enter, Backspace, Shift or a layer key. On the Corne there are three per side.

This changes how a layout works. Our article on
[shortcuts](article:keeping-shortcuts-on-the-left) notes that on an ErgoDox-type board,
Shift, Caps Lock and Tab can move under the thumbs, which frees keys on the left side
for shortcuts such as Copy, Paste and Cut. On a standard ISO board, those keys are
already taken, so Ergopti reaches the same goal with [tap-hold](term:tap-hold) keys
instead.

## What do 40% and compact keyboards mean?

A [compact keyboard](term:compact-keyboard) drops keys you can reach another way. Compact sizes have
nicknames: a "60%" board drops the function keys, arrows and number pad; a "40%" board also drops
the number row. The Corne, with its 42 keys, is in this small
class.

The missing keys move to layers. You hold a key, and the letters turn into digits, symbols or arrows,
the way Shift turns them into capitals. Our article on
[keyboard layers](article:what-are-keyboard-layers) explains this, and
[home row mods](article:what-are-home-row-mods) shows how the letter keys themselves can act as
modifiers when held.

## How are these keyboards programmed?

Most custom boards run open-source [keyboard firmware](term:keyboard-firmware):

- **[QMK](term:qmk)** is the long-standing choice for wired boards. For split boards, its
  documentation explains that they "use two controllers—one plugging into USB, and the second
  connected by a serial or an I2C connection".
- **[ZMK](term:zmk)** is "wireless first". In a split board, one half is the central, which
  "receives key position and sensor events" from the other half and talks to the computer, often
  over Bluetooth.

With either one, you write a [keymap](term:keymap) and flash it to the board. Firmware decides which
key code each physical key sends, on each layer. The computer's layout still decides which character
that code becomes, which matters for accents. See
[how to make a custom keyboard layout](article:how-to-make-a-custom-keyboard-layout).

## Are split keyboards better for your wrists?

They can improve some postures. Whether they prevent pain is far less clear.

> This section summarizes research. It is not medical advice. If you have pain that lasts, see a
> health professional.

**Postures.** In a 2007 laboratory study by Rempel and colleagues, 100 people typed on six keyboard
designs. Wrist and forearm postures differed between them. A design with a 12° opening angle, a 14°
gable (tenting) angle and a flat slope "appears to provide the most neutral posture" of those
tested, and people liked it most. A 2009 study by the same group, with 24 touch typists, found that
setting a split keyboard lower reduced shoulder lift, ulnar deviation and pronation, and that a
mid-range opening angle of about 15° "may provide the best balance".

A 2006 meta-analysis by Baker and Cidboy pooled six studies. A split fixed-angle keyboard had a
large effect on ulnar deviation, and an adjustable tented keyboard on pronation and ulnar deviation,
but "none of these keyboards were found to have a significant effect on all three postures".

**Pain.** A 1999 trial by Tittiranonda and colleagues followed 80 computer users who already had
arm or hand disorders for six months. Some alternative keyboards showed "an improving trend in pain
severity", without a matching improvement in clinical findings. A 2018 Cochrane review of
prevention in office workers (Hoe and others) found "no evidence of an effect" for most physical
ergonomic changes.

OSHA's summary fits all of this: alternative keyboards "help maintain neutral wrist postures, but
available research does not provide conclusive evidence that using these keyboards prevents
discomfort and injury". Our article on [typing ergonomics and RSI](article:typing-ergonomics-and-rsi)
covers the wider evidence.

Note that these studies tested split and tented boards, not ortholinear or column-staggered boards
on their own.

## Is a split or ortholinear keyboard worth it?

It is worth trying if your hands feel cramped side by side, or if you want to decide what every key
does and can give yourself time to adapt. Keep a standard keyboard if you move between computers all
day, or if you expect a cure for pain: the studies above do not promise one.

| Question                 | Standard row-staggered       | Ortholinear or column-staggered | Split and tented                    |
| ------------------------ | ---------------------------- | ------------------------------- | ----------------------------------- |
| Learning                 | None if you use one already  | Some keys are in new places     | Each hand must keep to its side     |
| Laptops and shared desks | Built in                     | Extra device to carry           | Two halves to carry and place       |
| Customizing              | Through the operating system | Often programmable firmware     | Often programmable firmware         |
| Posture evidence         | Reference                    | Not tested in the studies above | Some posture benefits, pain unclear |

Switching board and [layout](article:how-to-learn-a-new-keyboard-layout) at the same time doubles
the learning load. Many people change one thing first, then the other.

## How do keyboard layouts adapt to these boards?

A layout made for a standard board does not always fit a smaller one. Ergopti was
designed for a full standard keyboard, with six columns on the left and seven on the
right. Our article on [what Ergopti is not built for](article:what-ergopti-is-not-built-for)
says it is not suited to very compact keyboards that have only five or six columns per
hand. On its seventh column there are only the dead keys ^ and ¨, which are also
available on the Shift + AltGr layer. But Ergopti's analysis notes are blunt: on a board
that lacks keys, the characters on those keys are missing, and "Ergopti has no « z » on
a Corne". On such a board, a user has to move the missing characters to a layer in the
firmware.

Ergopti's analyzer therefore measures layouts on several boards: row-staggered ISO,
ANSI, JIS and ABNT, a plain ortholinear grid, and boards such as the Corne, Planck,
ErgoDox, Moonlander and Kinesis Advantage. Comparing an ISO layout with an ErgoDox one
would be unfair, because the ErgoDox version will score better just from shorter
distances. To compare fairly, choose the same board for every layout in [Ergopti Lab's
comparer](page:lab-compare), or [try a layout](page:lab-try) on the board drawing first.

## What should you remember?

- Row stagger comes from typewriter levers.
- Ortholinear means a straight grid; columnar stagger follows finger lengths; split boards put each
  hand in front of its shoulder; tenting tilts the halves.
- Thumb clusters and layers replace many keys on compact boards such as the Corne.
- QMK and ZMK program these boards; the computer's layout still produces the characters.
- Split and tented designs improve some wrist postures in studies, but evidence that any keyboard
  prevents pain is limited.
- Check that your layout fits the board: [Ergopti](page:ergopti) needs more columns than a Corne has.
