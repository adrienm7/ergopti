# Boards of big keys

Another way to write on a phone: few keys, two to three times as wide as usual, each with a letter in
its middle and others at its sides. A touch writes the middle, a slide writes the side. They are eight
layouts among the others; none is the usual one.

The boards are data (`catalog/common/boards/`), one file each. `tools/codegen/touch-keyboard/build-boards.cjs`
places the letters and writes them. On Android a board becomes an ordinary layout whose codes name a key
and a side, so accents, ★, corrections, themes and sizes work on it as anywhere (`Big.java`).

## The gestures

| Gesture                                 | What it writes                                                  |
| --------------------------------------- | --------------------------------------------------------------- |
| Touch                                   | The letter in the middle                                        |
| Slide to one of eight sides             | The letter of that side; the nearest one when the side is empty |
| Slide out and back                      | The capital of that letter                                      |
| Circle, either way                      | The capital of the middle letter                                |
| Long press                              | The accents, the capital and the digit of the middle letter     |
| Touch on a group (nine and twelve keys) | Any letter of the group: the dictionaries find the word         |

A slide counts from 28 % of the smaller side of a key (`bigSlide`). Each side owns its eighth of the circle.
Two thumbs may overlap: letters come in the order the fingers landed, even when the second lifts first.
On a board, gestures of several fingers and writing a word by drawing it are off: both would be slides.

## Where the letters go

The search (`arrange.cjs`) puts 26 letters, ten accented ones and six signs where a model of the thumb writes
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

A slide is one more movement, 7 mm long, that may end anywhere in its eighth of the circle. This use of the
measures is ours: none of these studies timed slides.

Three choices are not speed: an accent goes on the key of its letter when that costs less than 0.05 ms a
character; the groups of the nine and twelve keys follow the alphabet, so that nobody has to learn them (a free
order would find 98.5 % of French words at first, against 95.8 %); « Ergopti en grand » keeps the Ergopti order.

## Figures

Words a minute of the model, French / English. They rank boards. They promise no speed, and count no mistake.

| One thumb, 390 dp | Key         | Speed |
| ----------------- | ----------- | ----- |
| AZERTY            | 5.6 mm      | 45/47 |
| QWERTY            | 6.2 mm      | 47/50 |
| BÉPO              | 5.2 mm      | 47/47 |
| Ergopti           | 5.6 mm      | 46/47 |
| Un pouce, fr.     | 15.5 × 10.2 | 54/52 |
| Un pouce, fr.-en. | 15.5 × 10.2 | 53/53 |
| Neuf touches      | 15.5 × 10.2 | 62/62 |
| Douze touches     | 15.5 × 10.2 | 58/59 |
| Roue              | 8.2         | 54/53 |

| Two thumbs       | Screen | Key         | Speed |
| ---------------- | ------ | ----------- | ----- |
| AZERTY           | 390 dp | 5.6 mm      | 69/72 |
| QWERTY           | 390 dp | 6.2 mm      | 73/77 |
| BÉPO             | 390 dp | 5.2 mm      | 81/81 |
| Ergopti          | 390 dp | 5.6 mm      | 82/84 |
| Ergopti en grand | 390 dp | 12.4 × 9.2  | 71/73 |
| Nid d’abeille    | 390 dp | 10.3 × 11.4 | 92/92 |
| Deux pouces      | 700 dp | 13.3 × 10.2 | 92/92 |

- « Ergopti en grand » is slower than Ergopti in this model. It is for who misses small keys and does not want
  to learn a new order.
- The best known 3 × 3 arrangement gets 49/51 with the same measure. It was computed aside and is not kept here.
- The speeds of the nine and twelve keys suppose that the first word is always the right one. Judged on words
  alone, without the text before, it is for 95.8 % of the words in French and 96.5 % in English with nine keys, 98.6 %
  and 98.7 % with twelve. The letters of a telephone give 91.9 % and 94.7 %.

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

Letters drawn in loops around a circle are left out: 8pen was announced as « patent pending », and what became of
it could not be found.

## Not known yet

- Nobody has typed on these boards for an hour: neither the errors nor the learning time are measured.
- How far a hurried slide goes on a real phone, and whether 28 % suits every hand.
