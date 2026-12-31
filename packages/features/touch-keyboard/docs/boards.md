# Boards of big keys

Another way to write on a phone: few keys, two to three times as wide as usual. A touch writes the letter in the
middle of a key; a slide writes a rare one at its side. They are eight
layouts among the others; none is the usual one.

The boards are data (`catalog/common/boards/`), one file each. `tools/codegen/touch-keyboard/build-boards.cjs`
places the letters and writes them. On a phone a board becomes an ordinary layout whose codes name a key
and a side, so accents, ★, corrections, themes and sizes work on it as anywhere (`Big.java`, `BigBoard.swift`).

Android and iOS read the same files, and `tests/android/unit/board_vectors.json` holds what both must answer: the gesture
a line of the finger makes, the key under a point, the letters of signals, of loops and of groups, the steps of the light.
Android wrote these answers; a change of rule is made there first, then in the file, and iOS must follow.

## The gestures

| Gesture                                 | What it writes                                              |
| --------------------------------------- | ----------------------------------------------------------- |
| Touch                                   | The letter in the middle                                    |
| Slide up, down, left or right           | The letter of that side                                     |
| Slide out and back                      | The capital of that letter                                  |
| Circle, either way                      | The capital of the middle letter                            |
| Long press                              | The accents, the capital and the digit of the middle letter |
| Touch on a group (nine and twelve keys) | Any letter of the group: the dictionaries find the word     |

A slide counts from 28 % of the smaller side of a key (`bigSlide`). A side without a letter gives its angle to its
neighbors, up to a quarter of a turn on each side; a slide the other way is a touch that slipped. The rarest signs are
only drawn under a resting finger. `Turns.java` learns where the thumb goes for each side, 18° at most, on the phone
alone; a slide erased at once teaches nothing.
Two thumbs may overlap: letters come in the order the fingers landed, even when the second lifts first.
On a board, gestures of several fingers and writing a word by drawing it are off: both would be slides.

## Where the letters go

The search (`arrange.cjs`) puts 26 letters, five accented ones and six signs where a model of the thumb writes
French and English the fastest. It is simulated annealing over swaps, six times from other starts, with a fixed
seed. Texts are counted three characters at a time, sentences of Tatoeba and messages (88milSMS, Taskmaster)
for the same weight.

The model (`thumb-model.cjs`) only holds published measures:

- **A movement of the thumb**: 19.6 mm in 271 ms and 40 mm in 337 ms, for touches spread over 3.6 and 3.8 mm
  ([Trudeau et al. 2012](https://stacks.cdc.gov/view/cdc/193322)). Fitts' law goes through both.
- **Its direction** (same study): a right thumb is quickest toward the lower left, slowest toward the right.
- **Its place**: the lower right corner, under the base of the thumb, is the worst
  ([Trudeau et al. 2012](https://stacks.cdc.gov/view/cdc/194429)).
- **The same key again** 176 ms, **the other thumb** at least 88 ms, and the time two thumbs share
  ([MacKenzie and Soukoreff 2002](https://www.yorku.ca/mack/gi2002.html)).

A slide is one more movement, 7 mm long, that may end anywhere in an eighth of the circle. This use of the
measures is ours: none of these studies timed slides.

### Mistakes of angle

A slide read as the next one costs more than it saves, so mistakes count in the search (`slide-errors.cjs`).
[Kin, Hartmann and Agrawala 2010](https://www2.eecs.berkeley.edu/Pubs/TechRpts/2010/EECS-2010-118.pdf) measured one
thumb on a phone: two slides in a row were right in 98.3 % (left thumb) and 99.5 % (right) of the choices among four
directions, 90.4 % and 93.5 % among eight. One slide in 180 misses among four, one in 24 among eight. We draw from it
a spread of 10.7° and 0.55 % of slides that miss for another reason than the angle. Two figures are ours, not measured:
a touch slips as often as that beside a side with a letter, and a mistake costs three movements of 230 ms.

Rules beyond the model:

- a letter above 3.5 % of the text has no slide around it, and no key has more than three;
- slides go in four directions only;
- the groups of the nine and twelve keys follow the alphabet, so that nobody has to learn them (judged on single
  words, a free order would find 98.5 % of French words at first, against 95.8 %);
- « Ergopti en grand » keeps the Ergopti order, so frequent letters do slide there.

## Figures

Words a minute of the model, French / English. They rank boards and promise no speed. The mistakes are only those of
the angle: a key missed for its neighbor is not counted.

| One thumb, 390 dp             | Key, mm     | Speed | Letters that slide | Mistakes of angle, 100 letters |
| ----------------------------- | ----------- | ----- | ------------------ | ------------------------------ |
| AZERTY                        | 5.6 × 8.6   | 44/47 | none               | 0                              |
| QWERTY                        | 6.2 × 8.6   | 47/50 | none               | 0                              |
| BÉPO                          | 5.2 × 8.6   | 47/47 | none               | 0                              |
| Ergopti                       | 5.6 × 8.6   | 46/47 | none               | 0                              |
| Un pouce, français            | 15.5 × 8.6  | 54/50 | 15.4 %             | 0.18                           |
| Un pouce, français et anglais | 15.5 × 8.6  | 52/53 | 17.5 %             | 0.19                           |
| Neuf touches                  | 15.5 × 10.2 | 62/62 | none               | 0                              |
| Douze touches                 | 15.5 × 10.2 | 58/59 | none               | 0                              |
| Roue                          | 6.8 × 6.8   | 56/56 | 17.2 %             | 0.19                           |

| Two thumbs               | Key, mm     | Speed | Letters that slide | Mistakes of angle, 100 letters |
| ------------------------ | ----------- | ----- | ------------------ | ------------------------------ |
| AZERTY, 390 dp           | 5.6 × 8.6   | 69/72 | none               | 0                              |
| QWERTY, 390 dp           | 6.2 × 8.6   | 73/77 | none               | 0                              |
| BÉPO, 390 dp             | 5.2 × 8.6   | 81/81 | none               | 0                              |
| Ergopti, 390 dp          | 5.6 × 8.6   | 83/84 | none               | 0                              |
| Ergopti en grand, 390 dp | 12.4 × 9.2  | 71/73 | 37 %               | 0.55                           |
| Nid d’abeille, 390 dp    | 10.3 × 11.4 | 90/90 | 12.9 %             | 0.17                           |
| Deux pouces, 700 dp      | 13.3 × 10.2 | 89/92 | 11.4 %             | 0.16                           |

Nine keys with eight directions each, the first version, asked a slide for 32.7 % of the letters and made 1.53 mistakes
of angle for 100 letters in French, at the same speed.

- « Ergopti en grand » is slower than Ergopti in this model. It is for who misses small keys and does not want
  to learn a new order.
- The best known 3 × 3 arrangement gets 49/51 with the same measure. It was computed aside and is not kept here.
- The speeds of the nine and twelve keys suppose that the first word is always the right one.

How often it is, on 4,000 sentences the word data never learned from, French and English both on, accents counted
(`MeasureKeys.java`):

| Letters on                    | French: first | Among three | English: first | Among three |
| ----------------------------- | ------------: | ----------: | -------------: | ----------: |
| The eight keys of a telephone |        92.3 % |      97.6 % |         93.4 % |      97.7 % |
| Neuf touches                  |        94.4 % |      97.6 % |         95.3 % |      97.8 % |
| Douze touches                 |        96.2 % |      97.7 % |         97.2 % |      98.2 % |

The whole words are ordered by the word engine, which knows which kind of word follows: « ils se sont » asks for
« moqués », not « moquer ». With their own order alone, nine keys found 93.2 % in French and 94.6 % in English.

About two words in a hundred are not found at all, mostly names: a long press gives each letter for certain. One key takes
0.02 ms on a computer, 0.15 ms for the slowest in a hundred; on a phone it is not measured. iOS has its own search with the
same rules (`KeySearch.swift`): 0.07 ms on a computer, 0.17 ms at most over eleven words. It reads the words the
suggestions already use and loads none of its own.

## What is known of such keyboards

- The first minutes are hard. Eight people wrote four sentences: 1,482 ms a character and 36 % of errors with
  MessagEase, 255 ms and 7 % with the keyboard of Android
  ([Scully-Allison et al.](https://www.cse.unr.edu/~cscully/pubs/csa_conf_1.pdf)). Five of the eight did not want it.
- Someone who measured themself every day wrote 24 words a minute with one thumb after about four weeks of another
  arrangement, 28 on QWERTY, and later a few more than 30
  ([Entropic Thoughts](https://entropicthoughts.com/learning-keybee)). One person, no more.
- KALQ, letters computed for two thumbs on a tablet: 37 words a minute after 13 to 19 hours, against about 20 on a split
  QWERTY ([TechCrunch, 2013](https://techcrunch.com/?p=805236); the paper itself was not read).

## What is taken and what is not

Ideas and published facts only: no code, table, drawing or name of another keyboard. The products that are free
software are in [phone keyboards](../../../../apps/ergoptia/docs/research/touch-keyboards.md). The patent on a keypad whose
letters take one or two strokes
([US 6847706](https://patents.google.com/patent/US6847706B2/en)) is shown as expired since 2021-06-12; that page
is no legal advice.

Letters written by loops around a circle ([how](ways.md#loops-around-a-circle)) come from published work of 1998:

- K. Perlin, [US 5764794](https://patents.google.com/patent/US5764794A/en), granted in 1998 and shown as expired: loops
  from a middle, without lifting, told apart by their direction and their curl; and his Quikwriting (UIST 1998);
- J. Mankoff and G. Abowd, [Cirrin](https://dx.doi.org/10.1145/288392.288611) (UIST 1998): letters around a circle, a word
  in one line. Known from its summary only.

8pen, a keyboard of 2010, had a patent on such an area. As Google Patents showed them on 2026-12-27, none is in force:
[FR 2966945](https://patents.google.com/patent/FR2966945B1/en), granted in 2014, lapsed on 2023-06-06 for its fees, and
[US 2012/0105319](https://patents.google.com/patent/US20120105319A1/en) was abandoned in 2013. No other country is
listed. The registers of INPI and of the EPO were not read, and none of this is legal advice.

## What they cost on iOS

An extension that takes too much memory is stopped by iOS, so only the layout in use is read, its board with it. Measured
in a release build on Linux, not on a device:

| Layout              | Memory | Time to read |
| ------------------- | -----: | -----------: |
| Ergopti, to compare |  35 KB |       0.8 ms |
| Nid d’abeille       |  13 KB |       0.4 ms |
| Écriture au doigt   |  21 KB |       0.5 ms |
| The other ways      | 3–6 KB |       0.2 ms |

A sound of the Morse code takes 32 bytes a millisecond, made when it is first heard. A letter drawn is read in 0.01 ms.

## Not known yet

- Nobody has typed on these boards for an hour: neither the errors nor the learning time are measured.
- How far a hurried slide goes on a real phone, and whether 28 % suits every hand.
- How often a touch slips into a slide: the figure above is an assumption.
