<!-- packages/layout/layouts/docs/research/arensito.md -->

# Arensito

## Summary

Arensito is an English layout by Håkon Hallingstad, whose pages are hosted on
pvv.ntnu.no [1]. It is also called the Hallingstad layout [1][6]. The name
comes from the home-row letters [6]. They started it in autumn 2000 and used
version 1 from 1 January 2001. Version 2, dated 8 August 2001, moved modifiers
and editing keys under the thumbs [2]. It was designed for contoured keyboards
with real thumb clusters, the Kinesis Contoured and the Maltron. The author
says the standard keyboard makes a proper implementation impossible, though they
provide an `.Xmodmap` for one [1]. It has three mostly independent parts: a
letter layer, an AltGr "programming characters" layer, and a special-keys
layer [1]. The pages were last modified in 2004, so it is a historical layout
with a small user base [1][2][9].

## Genesis

- **Trigger.** While working with LaTeX in autumn 2000, Hallingstad found
  QWERTY awkward for special characters and started redesigning their layout
  instead of doing their project [2].
- **Hardware first.** They argue that standard keyboards are not fitted to
  finger physiology. Their keys are staggered without mirror symmetry, and
  they give the thumbs only one key, whereas each thumb could handle about
  four [1]. They switched to a Kinesis in autumn 2001 [1].
- **Influences.** Their comparison page reuses Jim A. Maxwell's QWERTY/Dvorak
  applet and points to Peter Klausler's evolved layout [3]. Their later
  "optimal layout" project planned to use Klausler's evolutionary algorithm
  [4]. The main page links to Maltron as an ideal target keyboard [1].
- **Later projects.** The "optimal" page sketches a multilingual,
  algorithmically optimised successor. It uses a "strain" cost function, a
  five-genre corpus, and language weights of English 58%, Spanish 15%,
  German 9%, Portuguese 8%, French 6%, Italian 3% and Dutch 1%. It never
  reports results [4].

## Goals and design principles

The designer's stated properties for the letter layer [1]:

- Put the eight most used characters under the fingertips.
- Minimise the probability of using the same finger twice in succession.
- Maximise the probability of neighbouring fingers in succession, so that
  digraphs and trigraphs are struck quickly. Distant same-hand pairs such
  as y-d or z-l stay rare.
- Keep the workload off the pinkies: "Both pinkies press a button about 40%
  less than the other fingers."
- Balance the hands [2].

For the other layers [1][2]:

- Programming symbols go on AltGr near the home position. Digits are spread
  over as many fingers as possible, in a consistent order.
- Keys used before or after any character (Space, Backspace, Delete, Enter,
  Tab, Escape) and the modifiers go under the thumbs.

## Key decisions and their rationale

Letter layer from the author's Kinesis `xmodmap` file, given here by
QWERTY-equivalent X keycode positions. On their main page, the `,` and `.`
cells and the two index-stretch top keys are blank [1][5]:

```text
Q L , P @   | F U D K
A R E N B   G S I T O "
Z W . H J   V C Y M X
```

The Deskthority wiki's "simplified" Arensito for standard keyboards has
`.` on the top row and `,` on the bottom row, with `'` and `;` on the
top index-stretch keys. This differs from the author's file [7].

AltGr layer from the main page [1]:

```text
{ } [ ]       _ < > $
; / - 0 :   \ 1 ( ) =
6 7 8 9 +   * 2 3 4 5
```

- **Eight letters a, r, e, n, s, i, t, o on the eight home keys.**
  According to their corpus, these make up about 65% of letters, and the
  ninth, h, is far less common [2]. The name comes from this home row [6].
- **The index fingers take five keys each and the other fingers three.**
  The base layout covers the 26 letters plus "." and "," [2]. Pinkies
  therefore get only their three column keys, which gives the reduced pinky
  load [1][2].
- **Vowels.** E sits on the left middle finger and A on the left pinky, both
  on the home row. On the right hand, I is on the middle finger (home row),
  O on the pinky (home row) and U on the middle finger (top row). These
  positions are read from the layout. The author gives no per-letter
  rationale [1]. Their
  stated method was to place letters to avoid same-finger repeats first,
  then to maximise adjacent-key rolls [2].
- **Centre (index-stretch) columns** hold B and J on the left and G and V
  on the right, with symbols on the two top-row stretch keys [1][5]. A
  Mindprod comment quoted on the Colemak forum, about the placement of g, b,
  c and h, says the author found bending fingers easier than moving them
  sideways. I could not verify this in the author's pages [8].
- **Symbols that are often followed by Enter on the left hand.** Enter is on
  the right hand, so `{ } ;` and `:` were put on the left [2].
- **Version 2: modifiers to the thumbs.** Version 1 placed Control, Alt and
  Shift under the palm, which needed whole-hand movement. AltGr also hurt
  during programming. Version 2 gives each thumb access to 5 physical keys
  and removes the spacebar on their keyboard [2].

## Tools, corpus and metrics used to design it

- **Corpus (letters):** nine English text files from the internet, about
  1.1 MB compressed. They are not identified, so this is not reproducible
  [2].
- **Corpus (symbols):** C/C++, Java, LaTeX, a SuSE Linux manual, Matlab,
  numeric data, Perl, Python and XML files. Their frequencies were averaged
  and compared with ordinary text [2].
- **Method:** manual placement under explicit constraints (same finger,
  pinky load, hand balance), then roll maximisation [2]. The evolutionary
  optimiser described on the "optimal" page is later and unfinished [4].
- **Evaluation:** a modified version of Maxwell's comparison applet. It
  measures distance (back to home unless the same finger is reused),
  same-hand % and same-finger % for consecutive distinct characters, with
  non-letters excluded [3].
- **Tools:** `xkeycaps`, `xmodmap` and XKB files, with GIMP layer images
  [1][2].

## Published metrics claims

| Metric                                   | Value                  | Tool                      | Corpus                         | Source |
| ---------------------------------------- | ---------------------- | ------------------------- | ------------------------------ | ------ |
| Share of the 8 home-row letters          | ~65% of letters        | own count                 | 9 English text files (unnamed) | [2]    |
| Hand balance L / R                       | 50.1% / 49.9%          | own count                 | same                           | [2]    |
| Pinky load vs other fingers              | ~40% less              | own count                 | same                           | [1]    |
| Column probabilities (figure)            | 7.4, 15.3, 13.9, 8.6   | own count                 | same                           | [2]    |
| Finger-group percentages (figure)        | 11.9, 15.5, 12.2, 15.2 | own count                 | same                           | [2]    |
| Distance, Dvorak / QWERTY vs Arensito    | ~10%+ / ~100%+ more    | Maxwell applet (modified) | "random texts"                 | [3]    |
| Same finger, Dvorak / QWERTY vs Arensito | ~100% / ~400% more     | Maxwell applet (modified) | "random texts"                 | [3]    |
| Same hand, Dvorak / QWERTY vs Arensito   | ~40% / ~10% less       | Maxwell applet (modified) | "random texts"                 | [3]    |

The two figure rows are read from the development page's diagram. The
mapping of values to columns or fingers is not stated in text, so treat them
as unverified. None of these numbers has a published corpus, so none can be
used as an exact regression reference.

## Known weaknesses and criticisms

- **Hardware dependency.** The author themself says a standard keyboard
  cannot implement the design properly [1]. A forum user who used it on a
  Kinesis found it very comfortable there, including the bottom row. On a
  standard keyboard they found some patterns annoying, mainly mo/om, and the
  bottom row less comfortable. They recommend it only with a Kinesis [9].
- **Complexity and single-user design.** DreymaR found Arensito "too much".
  They said Colemak scores as well or better in tests, and suspected that
  Arensito was fitted to one keyboard and one user [9].
- **Thumb load.** A forum user reported a sore left thumb after using the
  Arensito method on a normal keyboard [8].
- **Same-hand rate.** Arensito's own comparison shows about 40% less
  same-hand typing than Dvorak, by design [3]. Its distance metric ignores
  finger strength and length, key-press motion and non-letters, as the
  author acknowledges [3].
- **Ranking by others.** One Colemak forum user's unnamed scoring program
  ranked Arensito third, after Maltron and their own layout, for Kinesis or
  Maltron hardware [8]. A forum poster in 2012 noted that it scores well for
  finger travel in an online analyzer [9].
- **Maintenance.** There have been no updates since 2004 [1][2].

## Relevance to Ergopti

Arensito shows how to design a layout as three layers. It treats the
programming-symbol layer as its own optimisation problem, with its own code
corpus. It places symbols by what follows them (Enter on the right means `{`
and `;` on the left). It also designs the thumb assignment alongside the
letters. For Ergopti, which has to serve French, English and code, this
layered method and the "what comes next" rule for symbols carry over. The
unfinished "optimal" project lists factors worth keeping, such as
one-directional bursts, a separate penalty for shifted characters and
language weighting [4]. Its lack of published results is a reminder to
pin the corpus and publish the scores.

## Sources

1. Håkon Hallingstad, "The Arensito Keyboard Layout" —
   https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard (accessed 2026-12-21)
2. Håkon Hallingstad, "Development of the arensito" —
   https://www.pvv.ntnu.no/~hakonhal/main.cgi/keyboard/arensito_devel
   (accessed 2026-12-21)
3. Håkon Hallingstad, layout comparison page —
   https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard/compare
   (accessed 2026-12-21)
4. Håkon Hallingstad, "optimal keyboard layout" project page —
   https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard/optimal
   (accessed 2026-12-21)
5. Håkon Hallingstad, `arensito-kinesis.xmodmap` —
   https://pvv.ntnu.no/~hakonhal/keyboard/arensito-kinesis.xmodmap
   (accessed 2026-12-21)
6. Ergonomic keyboard layouts (Deskthority wiki, secondary) —
   https://deskthority.net/wiki/Ergonomic_keyboard_layouts
   (accessed 2026-12-21)
7. Alternative keyboard layouts (Deskthority wiki, secondary) —
   https://deskthority.net/wiki/Alternative_keyboard_layouts
   (accessed 2026-12-21)
8. Colemak forum, "Best ergonomic layout", August 2008 —
   https://forum.colemak.com/post/3480/ (accessed 2026-12-21)
9. Colemak forum, "Any Arensito users?", January 2012 —
   https://forum.colemak.com/post/9049/ (accessed 2026-12-21)
