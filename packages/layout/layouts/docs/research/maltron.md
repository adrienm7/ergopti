<!-- packages/layout/layouts/docs/research/maltron.md -->

# Maltron

## Summary

The Maltron letter layout, called "Maltron Mark II" in its first
publication, was designed by Lillian G. Malt. They were a keyboard-training
specialist who had retrained Linotype operators for computer keyboards
[1][11]. They developed it with Stephen W. Hobday (1916–2014) of Printed
Circuit Design Ltd (PCD), Farnborough [9][11]. The layout and the contoured,
split PCD-Maltron keyboard were designed together in the mid-1970s. The
first keyboard was shown in December 1976, and the Mark II layout first
appeared on a keyboard on 19 May 1977 [8][9]. It targets English, though
Malt argued that the principles carry over to other Latin-script languages
[6]. Its signature is the letter E on the left thumb, next to Space on the
right thumb [7][14]. PCD Maltron still sells two-handed and one-handed
keyboards and offers this layout as an alternative to QWERTY [9][16].

## Genesis

- **Background.** Wikipedia says Malt ran a secretarial training business
  from 1955 and had imagined a keyboard fitted to unequal finger lengths, but
  no manufacturer would build it. Hobday approached Malt in 1974 with a
  one-handed keyboard they had designed for disabled users [11]. Maltron's own
  history says a local firm asked Hobday for a computer keyboard, that Hobday
  discussed it with Farnborough Technical College, and that meeting Malt led
  to the company [9]. Wikipedia also notes that Malt's role was later
  under-credited [11].
- **Problem framing.** In their 1977 PIRA paper, Malt argues that QWERTY
  causes physical harm. They cite Ferguson and Duncan (1974) and Osanai
  (1968) [1]. They also argue that it caps speed. World one-hour records rose
  only 1.36% from a mechanical Underwood in 1923 (147 wpm) to an IBM
  electric in 1941 (149 wpm), even though machine speed had risen from 11 to
  18 keystrokes per second [1]. They also blame QWERTY's diagonal row slope
  for uneven reaches, errors and longer training [2].
- **Malt's experiment on finger sequences.** They timed experienced typists
  keying two-finger pairs for ten seconds. Same-hand adjacent pairs, which
  Malt calls "lateral", varied widely: jk at 11.00 kps against as at 6.34 kps
  on electric machines, a 42.36% drop. Cross-hand pairs ("contra-lateral")
  varied only 3.91% [3]. Malt concluded that the slowness of the ring and
  little fingers comes from unequal finger length and awkward stretches,
  not only from finger strength [3]. Malt's four-finger inward lateral runs
  (asdf, ;lkj) were also faster than contra-lateral sequences [4].
- **Conclusion drawn.** Since adjacent same-hand sequences can be fast once
  key heights fit the fingers, the keyboard shape had to change. The letter
  layout should then exploit fast lateral keying instead of maximising
  alternation like Dvorak [4][6].

## Goals and design principles

Malt lists six requirements for high-speed keying [6]:

- Balance the load between hands, with some allowance for right-hand
  dominance.
- Balance the load between fingers according to each finger's capacity.
- Minimise finger movement by putting the most common letters directly
  under the ten digits, thumbs included.
- Minimise hurdles and stretches and avoid the same finger twice in
  succession.
- Allow the fastest movements most often, both lateral and contra-lateral
  keying.
- Avoid long one-hand sequences by balancing lateral with contra-lateral
  keying.

Malt adds a "cybernetic" requirement about errors. Vowels are the largest
source of reading and spelling errors. Malt cites Dvorak's finding that 1,631
of 3,329 errors on Dvorak's keyboard involved vowels (48.99%). So vowels should
not sit on adjacent keys, nor on the same finger and row of both hands [6].

The hardware has key heights fitted to finger lengths, outer keys tilted
toward the fingers, separate halves to avoid wrist and shoulder deviation,
and up to eight thumb keys. Malt argues that the thumbs are the strongest and
most flexible digits [4].

## Key decisions and their rationale

Letter rows as given by the Deskthority wiki (secondary). E is on a left
thumb key and Space on a right thumb key [13]. I could not check them
against a Maltron diagram in text form, so the bottom row in particular is
unverified [13]:

```text
Q P Y C B   V M U Z L
A N I S F   D T H O R
, . J G ;   / W K - X
thumb:  E   Space
```

- **E on the left thumb.** E is the most frequent letter. Maltron's own
  frequency table puts e/E at 9.834% of characters, after Space at 17.460%
  [12]. A thumb key gives it the strongest digit and keeps it out of finger
  sequences. Malt credits the left thumb with reducing the load on the
  fingers, and with most of the drop in same-finger repeats and hurdles
  [7]. In their Table 10, the left thumb takes 10.9% of keystrokes [7].
- **Home row A N I S F / D T H O R.** Wikipedia gives these as the home keys
  [11]. Malt reports that 77.89% of all letters and 90.52% of letters in the
  100 commonest words are typed on the home row [7]. Vowels A, I and O are
  split across hands and fingers, following Malt's vowel-error rule [6][13].
  This vowel analysis is mine, from the rows above.
- **Centre index stretches minimised.** Index stretches to the centre keys
  fall to 4.90% (left) and 5.50% (right), against 12.27% and 13.73% on
  QWERTY [7]. Malt claims these were the most uneven stretches on QWERTY and
  a major source of error [6].
- **Near-even hands with a right-hand lean.** The eight fingers split 48.76%
  left and 51.23% right, matching Malt's "allowance for right hand dominance"
  [6][7].
- **Rejected alternative: Dvorak's maximal alternation.** Malt's timing data
  showed that inward same-hand runs can be as fast as alternation, so Malt
  aimed for a mix of the two [4][6].

## Tools, corpus and metrics used to design it

- **Corpus:** letter frequencies from the Kucera and Francis analysis of
  present-day American English, 1967 (the Brown corpus). It contains
  1,013,232 words, or 5,930,220 keystrokes including spaces and the most used
  punctuation. A separate count covers the 100 commonest words, which occur
  481,200 times (1,871,000 keystrokes) [6][8]. The Brown corpus is widely
  available, but I did not verify a download source.
- **Method:** frequency-of-use statistics plus common di- and trigraphs,
  especially in the commonest words. Malt notes that computer printouts made
  the analysis possible "in months rather than in years" [6][8]. Wikipedia
  says common two- and three-letter combinations were placed as
  non-blocking sequences where possible [11].
- **Metrics:** home-row share, same finger twice in succession, hurdles
  (one finger crossing the home row from the top to the bottom row), index
  stretches to the centre keys, and hand and finger balance [6][7].
- **Company description today:** an extensive frequency-of-use (FOU)
  analysis that puts the most-used letters and functions within easy reach
  of fingers and thumbs. Dvorak is presented as an improvement that Maltron
  takes "a big step further" [16].
- **Later Maltron statistics:** a character table of 9,635,811 characters of
  "modern prose" (sources not named) [12]. There are also word lists for the
  Maltron layout: 331 right-hand-only words and 750 left-hand-only words,
  with no corpus stated [10].

## Published metrics claims

All rows from [7] come from Malt's 1977 paper, computed on the Kucera-Francis
corpus described above. Values are copied as printed.

| Metric                                  | Maltron Mark II | Dvorak         | QWERTY         | Source |
| --------------------------------------- | --------------- | -------------- | -------------- | ------ |
| Home row share, all language            | 77.89%          | 73.31%         | 43.62%         | [7]    |
| Home row share, 100 commonest words     | 90.52%          | 86.25%         | 51.88%         | [7]    |
| Same finger twice in succession (count) | 24 826          | 83 700         | 273 450        | [7]    |
| Same-finger hurdles (count)             | 321             | 3 474          | 82 200         | [7]    |
| Index stretches to centre, left         | 4.90%           | 9.33%          | 12.27%         | [7]    |
| Index stretches to centre, right        | 5.50%           | 7.52%          | 13.73%         | [7]    |
| Hand balance, 8 fingers L / R           | 48.76 / 51.23%  | 44.51 / 55.49% | 57.03 / 42.97% | [7]    |
| Hand balance, fingers and thumbs L / R  | 46.00 / 54.00%  | 36.95 / 63.05% | 47.35 / 52.65% | [7]    |

Table 10 of the paper gives the keystroke share per digit, including the most
used punctuation and the space bar. The order is left little, ring, middle,
index, thumb, then right thumb, index, middle, ring, little [7]:

| Layout          | L1   | L2   | L3   | L4    | LTh  | RTh  | R4    | R3   | R2   | R1   |
| --------------- | ---- | ---- | ---- | ----- | ---- | ---- | ----- | ---- | ---- | ---- |
| QWERTY          | 6.7  | 7.2  | 15.7 | 17.75 | –    | 17.0 | 15.7  | 7.5  | 10.3 | 2.15 |
| Dvorak          | 6.75 | 7.2  | 11.0 | 12.00 | –    | 17.0 | 14.15 | 11.4 | 11.4 | 9.10 |
| Maltron Mark II | 7.7  | 7.35 | 7.3  | 12.75 | 10.9 | 17.0 | 14.9  | 7.0  | 6.6  | 8.50 |

Other claims:

- Changeover takes 5 to 10 hours of practice. Malt expected a speed gain of
  around 25%, but had no training results at the time of writing [8].
- Malt's ten-second keying rates (kps) for adjacent pairs are in Tables 1
  to 4 of the paper [3][4]. Table 5 has 20 operators in four groups [5].
- The original keyboard cost $850 in 1977, per Deskthority [13].

These tables are some of the few published layout statistics with a named,
obtainable corpus. They are good candidates for regression tests, with
caveats. The exact punctuation set and the hurdle definition must be
reconstructed from the text. The QWERTY right-little figure of 2.15% looks
low and may reflect what was excluded.

## Known weaknesses and criticisms

- **Hardware dependency.** The layout assumes a thumb E key, which standard
  keyboards lack. A Colemak forum user, whose own scoring program ranked
  Maltron first on a Kinesis or Maltron board, called it "useless" on
  standard keyboards [15].
- **Thumb strain.** The same user reported a sore left thumb when trying
  Arensito-style thumb use on a normal keyboard, and expected the Maltron E
  to be worse [15]. Precondition's essay on thumb E also lists costs: the
  key can no longer be a modifier or layer key, rolls are less satisfying,
  and the big spacebar must be replaced [14].
- **Self-reported evidence.** The statistics and speed claims come from the
  designer. Wikipedia flags that the article relies on sources close to the
  subject and cites no test figures in its body [11]. I found no independent
  speed study.
- **Lost primaries.** The Buxton Collection PDFs (Hobday's ergonomics paper,
  "Maltron European Keyboard Philosophy", an IEEE Computer letter) appear in
  search results but return HTTP 404. Their content, including a reported
  claim that E takes about 11% of keystrokes on the thumb, is unverified
  beyond search snippets. Malt's Table 10 gives 10.9% [7].

## Relevance to Ergopti

Maltron is the first layout to put a letter on a thumb, and its 1977 paper
is a rare primary source. It gives explicit requirements, a named corpus and
full comparison tables, including Dvorak. Two ideas stand out for a
French/English designer. First, Malt measured that inward same-hand rolls
can be as fast as alternation, which anticipates modern roll-friendly
layouts. Second, Malt's vowel-error argument applies to French, which has more
vowel graphemes (é, è, ê, ou, ai). Malt's Brown-corpus tables could serve as
an external check of Ergopti's analyzer: reproducing their QWERTY and Dvorak
home-row shares would validate the metric code.

## Sources

1. L. G. Malt, "Keyboard design in the electronic era", PIRA Eurotype
   Forum, conference paper No. 6, 14–15 September 1977, p. 6:1 —
   https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_001.pdf
   (accessed 2026-12-21)
2. Same paper, p. 6:2 —
   https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_002.pdf
   (accessed 2026-12-21)
3. Same paper, p. 6:3 —
   https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_003.pdf
   (accessed 2026-12-21)
4. Same paper, p. 6:4 —
   https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_004.pdf
   (accessed 2026-12-21)
5. Same paper, p. 6:5 —
   https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_005.pdf
   (accessed 2026-12-21)
6. Same paper, p. 6:6 —
   https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf
   (accessed 2026-12-21)
7. Same paper, p. 6:7 (Tables 6–10) —
   https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_007.pdf
   (accessed 2026-12-21)
8. Same paper, p. 6:8 —
   https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_008.pdf
   (accessed 2026-12-21)
9. Maltron, "Maltron History" — https://www.maltron.com/maltron-history.html
   (accessed 2026-12-21)
10. Maltron, "Word Lists – Maltron Layout" —
    https://www.maltron.com/word-lists---maltron-layout.html
    (accessed 2026-12-21)
11. Maltron keyboard (Wikipedia, secondary) —
    https://en.wikipedia.org/wiki/Maltron_keyboard (accessed 2026-12-21)
12. Maltron, "Character Usage by Percentage" —
    https://www.maltron.com/character-usage-by-percentage.html
    (accessed 2026-12-21)
13. Ergonomic keyboard layouts (Deskthority wiki, secondary) —
    https://deskthority.net/wiki/Ergonomic_keyboard_layouts
    (accessed 2026-12-21)
14. Precondition, "Pressing E with the thumb" —
    https://precondition.github.io/pressing-e-with-the-thumb
    (accessed 2026-12-21)
15. Colemak forum, "Best ergonomic layout", August 2008 —
    https://forum.colemak.com/post/3480/ (accessed 2026-12-21)
16. Maltron, "The Maltron letter layout advantage" —
    https://maltron.com/the-maltron-letter-layout-advantage.html
    (accessed 2026-12-21)
