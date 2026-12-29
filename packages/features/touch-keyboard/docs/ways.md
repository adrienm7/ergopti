# Morse, braille, drawn letters, loops, one button, chords

Boards whose keys are only a part of a letter. Each is chosen in the list of layouts; until then nothing of it is
loaded. The board gives signals (`signal` in its file), and one class of the application makes letters of them
(`Way.java`, `Way.swift`). What is written then goes through the hotstrings, the corrections and the suggestions as any letter.

## Morse

- The code is that of [Recommendation ITU-R M.1677-1](https://www.itu.int/rec/R-REC-M.1677-1-200910-I/en)
  (`catalog/common/morse.json`). It has « é » but neither « à », « ç », « è » nor « ! »: those are the usual ones,
  as Wikipedia lists them, and stand apart in the file.
- **Two keys**: one for the dot, one for the dash. **One key**: a press of 250 ms or more is a dash (`morseDash`).
- A silence ends the letter (`morsePause`, 900 ms). The recommendation has three dots there; a beginner needs time to
  find the next letter, so the silence is a length of its own. Space, ★ and Enter end the letter at once.
- The bar shows the signals so far, their letter, and the shortest letters that begin the same way.
- Backspace takes the last signal back, then the last letter. The phone vibrates longer when the signals are no letter.
- The sound is off until asked for (`morseSound`).

## Braille

- Six dots, three for each hand, pressed together: the letter comes when the last finger lifts. On a wide screen the
  hands stand apart.
- `brailleCode` chooses one of four codes, two for each language. All are data of the catalog, without a rule for one
  language in the readers.
- **French, letter by letter** (`catalog/common/braille.json`):
  [CBFU](https://www2.banq.qc.ca/documents/services/services_specialises/services_adaptes/CBFU.pdf), tables 1 to 3,
  with its signs for a capital (46, twice for a whole word) and for numbers (6). Its digits are those of table 2, not the
  older ones of Louis Braille.
- **English, letter by letter** (`braille_en.json`): Unified English Braille without contractions,
  [its rules](https://iceb.org/ueb.html), third edition 2024, sections 3 to 8.
- **Contracted French** (`braille_fr_contracted.json`): « abrégé orthographique étendu », from the
  [manual](https://www.avh.asso.fr/nos-solutions/tout-savoir-sur-le-braille/manuel-dabrege-braille-francais) of
  Association Valentin Haüy, January 2013: 908 words and locutions, 66 groups of letters.
- **Contracted English** (`braille_en_contracted.json`): section 10 of the same English rules.
- With `braillePause` above zero, the dots may come one after the other, from a single finger.

### Words of contracted braille

A cell there is a letter, a group of letters or a whole word, by what stands around it. So the whole word is read again at
each cell (`BrailleWords.java`, a port of `braille-words.cjs`), and what it reads so far stands in the text: nothing is
lost when a message is sent without a space. Backspace takes the last cell back until the space, then a letter.

- **The order**: the groups are read from the end of the word, since what a cell means depends on the letter that follows.
- **Two readings**: the rules leave some open. The cells of « musicien » are also those of « musici? » and those of « riz »
  could be « riez »: the likelier word of the phone is taken. Before the words are read, the first reading stands.
- **What it reads** (`measure-braille.cjs`): the words of the dictionary, written with the fewest cells the rules allow,
  then read. In French 99.7 % come back and in English more than 99.9 %, counted by how often each word is written. A
  letter takes 0.59 cells in French and 0.69 in English. Without the words of the phone, 97.3 % and more than 99.9 %.
- **The words of the English rules**: of the 1,020 examples of their second appendix, 991 are read right. The others
  are mostly names made for the example (« Letterkenny ») and signs of whole passages, which are not read.
- A password, an address and the training are written letter by letter.
- **Licenses**: only the facts of the codes are taken, which cells stand for which letters, laid out our own way. The
  English rules are under CC BY-NC-ND 2.5 AU and the French manual names no license: neither their text nor their lists
  of examples are copied. No table of another program was read.

## Letters drawn with a finger

One letter at a time, large, in one area (`Pen.java`); a finger lifted for 600 ms ends it (`penPause`), as Space, ★
and Enter do. The key `#` makes the area read digits. Nothing drawn is kept or sent.

- **How it reads**: where the lines go, on a grid of 6 × 6 cells and 8 directions, then a network of 48 hidden cells.
  Its weights take 16 KB in the application and are read when the first letter is drawn (`pen-net.cjs`,
  `catalog/common/pen.json`).
- **What it learned from**: 40 writers of
  [UJI Pen Characters (Version 2)](https://doi.org/10.24432/C5FG8S) by F. Prat, M. Castro, D. Llorens, A. Marzal and
  J. Vilar, under CC BY 4.0. The letters are not in this repository: `train-pen.cjs` takes their file.
- **What it reads**: of 20 other writers, 90.7 % of the letters (96.8 % are among its first three) and 98.5 % of the
  digits. Those are letters alone, written with a pen on a tablet, not with a finger on a phone.
- **The word helps**: the letters likely there count beside the drawing, for 0.9 of what it says. With the words of the
  phone, on 4,000 sentences they never learned from, drawn by the 20 other writers (`MeasurePen.java`), the letters read
  right go from 90.1 to 96.0 % in French and from 89.5 to 95.3 % in English; 98.8 and 98.4 % are among the first three.
- After Backspace, the same drawing is not read as the same letter again.
- A capital comes from Shift. « é » can be drawn; it and four other accented letters have a key.

## Loops around a circle

The finger rests in a circle, leaves it by one of six sides, turns or not, and comes back: one letter (`Loop.java`,
`Loops.java`). It may stay down, so a word is one line. The letter shows in the circle before the finger is back.

- **What a loop is**: its side and how many sides it turns, up to three either way; the way between does not count. More
  than three writes nothing, and so does a finger lifted outside: that is how to give up a letter.
- **Why six sides**: the same search with four to eight of them (`loops.cjs`). The mistakes are those of the angle, for a
  finger that aims at the middle of a side.

  | Sides                      | Four | Five |  Six | Seven | Eight |
  | -------------------------- | ---: | ---: | ---: | ----: | ----: |
  | Mean turn                  |  91° |  57° |  39° |   28° |   20° |
  | Mistakes in 100 letters    | 0.01 | 0.15 | 1.01 |  3.26 |  7.12 |
  | Cost of a letter, in model |  397 |  347 |  316 |   315 |   327 |

- **Where the letters are**: « a », « e », « i », « n », « s » and « t » go straight out and back. The others are placed so
  that the finger bends little from one letter to the next.
- The speed of a finger there is a guess of ours (9 cm a second): the costs rank arrangements and are no speed of writing.
- After the key of the signs, the loops write digits and signs. A letter of the same line can follow.
- Lifting the finger writes a space only when asked for (`loopSpace`, off): who lifts it to think would cut the word.
- The circle takes 30 % of the area (`loopRest`, 20 to 45 %).
- The training draws the loop of each letter.

## One button

For who can press one button only (`Scan.java`): the row of suggestions then each row of keys light up in turn, a press
chooses the row, then the same goes on with its keys. The button is all the keys on the screen. On Android it is also
any key of a switch or of a physical keyboard, which iOS gives to no keyboard: there the Switch Control of iOS does it.

- The most frequent keys are along the diagonals from the first corner, where the light comes first. A review of
  studies gives [1.27 words a minute](https://pmc.ncbi.nlm.nih.gov/articles/PMC5967995) with letters alone and 2.49 with
  word prediction, read in a summary only: hence the suggestions first.
- Each step lasts one second (`scanStep`, 300 ms to 5 s). A row whose keys went by twice is let go; after five turns
  without a press the light rests, and a press wakes it.
- The frequencies of Backspace, Shift, ★, Enter and the key of the signs are guesses of ours.

## Chords

Eight fingers laid on an open screen (`Chords.java`): one finger for the eight most frequent letters, two or three
pressed together for the others. The order of the chords is a rule of ours (`chords.cjs`), not a measure. The words of
stenography are not there: one chord is one letter.

## Not known yet

- No one who writes Morse or braille every day, or with a switch, has tried them, and no finger drew letters or
  loops on a real phone yet.
- TalkBack has a braille keyboard of its own. While it explores by touch it keeps the fingers for itself, so this
  board is for who writes braille without it. VoiceOver has one too; it is asked to leave the fingers to the keys that
  need them (`allowsDirectInteraction`), which was not tried on a real iPhone. The other keys are elements it reads, each
  side of a key included, and a group gives its letters as actions.
- In braille, the signs of italics and of whole passages, the Roman numerals and the mathematics are not read.
- On iOS, contracted braille and the English code are not there.
