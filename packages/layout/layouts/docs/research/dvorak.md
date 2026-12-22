<!-- packages/layout/layouts/docs/research/dvorak.md -->

# Dvorak Simplified Keyboard

## Summary

The Dvorak Simplified Keyboard (DSK), which its authors called the
"Dvorak-Dealey Simplified Keyboard", was designed by August Dvorak, a
professor of education at the University of Washington, with their
brother-in-law William Learned Dealey [3]. They filed US patent 2,040,248
("Typewriter keyboard") on 21 May 1932, and it was granted on 12 May 1936 [1].
The layout targets English touch typing on the row-staggered typewriter
keyboard. It was presented in the 1936 textbook _Typewriting Behavior_ [4][5].
ANSI standardised it as X4.22-1983, later INCITS 207-1991 (R2007) [2].
Colemak's own site still ranks it as the second most popular English
touch-typing layout after QWERTY [18]. Its claimed speed advantage remains
disputed, mainly because of the 1944 US Navy study and the 1956 GSA study
[6][8].

## Genesis

- According to a 1933 TIME report, the research began about ten years
  earlier. Dvorak had asked why high-school typists so often misspelled
  common words, and Dvorak blamed the 1868 Sholes keyboard [3].
- The same article reports Dvorak's analysis of 35 million English digraphs.
  It says about 10.5 million of them needed awkward reaches or "hurdles" on
  QWERTY, for example EC/CE, SE/ES, ET/TE and NO/ON. It adds that QWERTY's
  many one-handed words gave the left hand 47% more work than the right [3].
- Wikipedia (secondary) says Dvorak and Dealey studied letter and digram
  frequencies and hand physiology, and that they used close-up films of
  typists [2][14]. It traces the home row to Blickensderfer's 1893 DHIATENSOR
  arrangement, with R replaced by U and the vowels moved to the left [2]. I
  could not confirm the films or the DHIATENSOR lineage in a primary source.
- The layout was completed in 1932 [2], and the patent was filed that year [1].
  By 1933, Remington, Royal and Underwood had built typewriters with it, and
  the University of Washington Book Store sold them. Manufacturers would not
  push it because millions of typists were already trained on QWERTY [3].
- _Typewriting Behavior_ (American Book Company, 1936), by Dvorak, Nellie L.
  Merrick, Dealey and Gertrude C. Ford, set out the psychology of typing and
  the new keyboard [4][5]. The book is out of print. I could not consult it,
  so its exact frequency tables and corpus remain unverified.
- Dvorak also wrote "There is a better typewriter keyboard" (_National
  Business Education Quarterly_, 1943). I saw only the citation in search
  results and could not read the text [9].

## Goals and design principles

These are the designers' stated aims, as reported by TIME and summarised by
secondary sources:

- Share the work roughly equally between the two hands [3].
- Stop fingers from interfering with one another, that is, reduce awkward
  same-hand reaches and hurdles [3].
- Alternate hands as often as possible. The vowels go on the left home row
  and the most common consonants on the right [2][14].
- Put as much typing as possible on the home row and the rarest letters on
  the bottom row [2].
- Avoid digraphs typed with the same finger or with adjacent fingers, and
  favour strokes that move from the edges toward the centre (inboard) [2].
- Route common letter pairs to stronger fingers and reduce total finger
  travel [10].

## Key decisions and their rationale

The letter rows below are as given by the Deskthority wiki, a secondary
source. The patent text was not readable in the Google Patents page [1][14]:

```text
' , . P Y   F G C R L
A O E U I   D H T N S
; Q J K X   B M W V Z
```

- **All five vowels on the left home row (AOEUI).** Almost every syllable
  then needs both hands. TIME quotes Dvorak as saying that nearly no word or
  syllable can be typed with the right hand alone, and only about ten common
  words with the left hand alone [3]. The rejected alternative is QWERTY's
  vowel spread over both hands and three rows.
- **Most common consonants on the right home row (DHTNS).** The right hand is
  usually dominant, so it takes the larger share of letters. Malt's 1977
  count gives the right hand 55.49% of eight-finger keystrokes [11].
- **Rare letters on the bottom row (Q J K X B M W V Z).** This follows from
  the home-row-first principle. Wikipedia gives about 8% bottom-row use
  [2].
- **Punctuation (' , .) on the top-left.** The left hand already carries the
  vowels, so punctuation goes there to offset the right-hand consonant load.
  This is my inference from the layout and the hand-balance aim. I found no
  primary text stating it.
- **Patent and later versions differ.** Wikipedia says the publicly promoted
  layout differs from the 1932 patent application, notably in the position
  of Z [2]. The classic number row was 7531902468, and every punctuation
  mark except the period moved at least once before ANSI standardisation
  [2]. I could not check the patent drawing, so the patent letter rows are
  unverified.

## Tools, corpus and metrics used to design it

- **Corpus:** TIME reports a count of 35 million English digraphs [3]. I
  could not identify the source texts or word lists, as _Typewriting
  Behavior_ was not available. They are unverified.
- **Metrics:** awkward reaches and hurdles per digraph, hand load, one-hand
  words, home-row share, and same-finger and adjacent-finger sequences
  [2][3].
- **Method:** a manual design guided by frequency counts and observation of
  typists [2][3]. No algorithmic optimisation was involved.

## Published metrics claims

| Metric                                | Value                | Tool                        | Corpus                               | Source                |
| ------------------------------------- | -------------------- | --------------------------- | ------------------------------------ | --------------------- |
| Digraphs analysed / awkward on QWERTY | 35 M / 10.5 M        | Dvorak's own counts         | unnamed (English digraphs)           | [3]                   |
| Extra left-hand work on QWERTY        | 47%                  | Dvorak's own counts         | unnamed                              | [3]                   |
| Home row share (all letters)          | 73.31%               | Malt's count                | Kucera-Francis (1,013,232 words)     | [11]                  |
| Home row share (100 commonest words)  | 86.25%               | Malt's count                | same, 1,871,000 keystrokes           | [11]                  |
| Same finger twice in succession       | 83 700               | Malt's count                | Kucera-Francis, 5,930,220 keystrokes | [11]                  |
| Same-finger hurdles (row skips)       | 3 474                | Malt's count                | same                                 | [11]                  |
| Index stretches to centre keys L / R  | 9.33% / 7.52%        | Malt's count                | same                                 | [11]                  |
| Hand balance, 8 fingers L / R         | 44.51% / 55.49%      | Malt's count                | same                                 | [11]                  |
| Hand balance incl. thumbs L / R       | 36.95% / 63.05%      | Malt's count                | same, incl. space                    | [11]                  |
| Home / top / bottom row share         | ~70% / 22% / 8%      | not stated                  | not stated                           | [2]                   |
| Base effort per key                   | 1.843                | Mod-DH analysis tool        | Project Gutenberg books              | [13]                  |
| Same-finger bigrams                   | 2.63%                | Mod-DH analysis tool        | Project Gutenberg books              | [13]                  |
| Overall score (effort per key)        | 1.923 (QWERTY 2.400) | Mod-DH analysis tool        | Project Gutenberg books              | [13]                  |
| Middle-column usage                   | 14% (308,533 keys)   | Gillespie analyzer          | _Don Quixote_ (Gutenberg)            | [16]                  |
| Hand balance L / R                    | 44/57 and 43/54      | Gillespie / Maxwell applets | Gutenberg books                      | [16]                  |
| Right pinky load                      | 11% (253,850 keys)   | Gillespie analyzer          | _Don Quixote_                        | [16]                  |
| carpalx effort                        | 2.098 (QWERTY 3.000) | carpalx                     | carpalx English corpus               | unverified, see below |

Notes on reproducibility:

- Malt's table [11] uses the Brown corpus (Kucera and Francis, _Computational
  analysis of present-day American English_, 1967) [12]. The corpus is
  widely redistributed, but I did not check a download link. Malt's keystroke
  count includes spaces and the most used punctuation. Table 10 of the same
  paper gives Dvorak finger loads, little finger to thumb, of 6.75, 7.2,
  11.0 and 12.00 on the left and 17.0 (thumb), 14.15, 11.4, 11.4 and 9.10 on
  the right [11].
- The carpalx figure appeared only in a search-result snippet for
  `mkweb.bcgsc.ca/carpalx?dvorak`. The site returned HTTP 503 and then a TLS
  chain error, so the value is unverified.
- The Mod-DH tool's author warns that its effort values are their own
  estimates and that it favours the key positions Mod-DH optimises [13].

## Known weaknesses and criticisms

- **The 1944 Navy study.** Liebowitz and Margolis say the study was run by
  Lt. Cdr. August Dvorak themself, then the Navy's top time-and-motion expert
  and holder of the patent [6]. In it, 14 typists went from 32 to 56 net wpm
  after 83 hours (+75%), and an 18-typist QWERTY group gained 28% from
  29 wpm. The report claimed that retraining costs were recovered within
  ten days [6]. They criticise the unexplained selection of the
  QWERTY group and the missing IQ and dexterity data. They also note that
  the QWERTY baseline was averaged over four tests, which nearly halved the
  measured QWERTY gain [6]. A Dvorak user's page summarises the same study
  as 52 hours to regain QWERTY speed, 74% faster and 68% more accurate at
  the end. That page calls the study "at best" biased [10].
- **The 1956 GSA study (Earle Strong).** Ten government typists needed more
  than 25 four-hour training days to regain their QWERTY speed. A matched
  QWERTY group improved faster, so Strong recommended further QWERTY
  training [6]. Wikipedia gives about 100 hours of retraining [2]. The report
  is on the Internet Archive [8]. Jan Noyes (1988), as cited by Wikipedia,
  criticised Strong's study as biased toward the QWERTY group [2].
- **"The Fable of the Keys"** (Liebowitz and Margolis, _Journal of Law and
  Economics_ 33(1):1–25, April 1990) [7]. The paper argues that the evidence
  for Dvorak's superiority is "flawed and incomplete", as quoted by
  Wikipedia [2]. It therefore rejects QWERTY as a case of market failure
  through path dependence. The paper responded to Paul David's 1985 "Clio
  and the Economics of QWERTY" [2]. The 1996 _Reason_ summary adds later
  studies: Western Electric 1973 (+2.6% after 104 hours) and Oregon State
  1978 (97.6% of QWERTY speed after 100 hours). Neither had a parallel QWERTY
  group [6].
- **Ergonomics.** Wikipedia notes that no scientific study has verified that
  Dvorak relieves repetitive strain injury [2].
- **Criticism from later designers.** Colemak's FAQ points to several
  problems: heavy right-pinky load with L on QWERTY's P, the hard F stretch
  to QWERTY's Y position, and the common same-finger pinky bigram LS. It
  also cites a lopsided hand balance and the loss of left-hand ZXCV
  shortcuts [15]. It says Dvorak buys high alternation at the cost of
  same-finger use and rolls [15]. Colemak also counts 33 keys moved from
  QWERTY and 22 that change hands [17].
- **Learning cost.** Every letter except A and M moves (compare the rows
  above with QWERTY), so shortcuts and muscle memory transfer badly
  [15][17].

## Relevance to Ergopti

Dvorak shows that the original goals still make sense: high hand
alternation, home-row-first placement and rare letters on the bottom row.
It also shows the costs of maximising alternation: a heavy right hand,
pinky load and few rolls. The Navy controversy is a warning. Published
speed claims made by the designer are weak evidence. Ergopti's claims
should rest on reproducible corpus metrics, such as Malt's Brown-corpus
tables, and not on retraining anecdotes. French already concentrates
vowels, so vowel placement tends to dominate hand-balance decisions there
too.

## Sources

1. US2040248A, "Typewriter keyboard", Dvorak and Dealey (Google Patents) —
   https://patents.google.com/patent/US2040248 (accessed 2026-12-21)
2. Dvorak keyboard layout (Wikipedia, secondary) —
   https://en.wikipedia.org/wiki/Dvorak_keyboard_layout (accessed 2026-12-21)
3. "Science: Digraphic Typewriter", TIME, 10 July 1933 —
   https://time.com/archive/6752998/science-digraphic-typewriter/
   (accessed 2026-12-21)
4. Typewriting Behavior (Wikipedia, secondary) —
   https://en.wikipedia.org/wiki/Typewriting_Behavior (accessed 2026-12-21)
5. Typewriting Behavior, library record (University of Notre Dame) —
   https://findit.library.nd.edu/Record/000274240 (seen in search results,
   accessed 2026-12-21)
6. Liebowitz and Margolis, "Typing Errors", Reason, June 1996 —
   https://reason.com/archives/1996/06/01/typing-errors (accessed 2026-12-21)
7. Liebowitz and Margolis, "The Fable of the Keys", RePEc record —
   https://ideas.repec.org/a/ucp/jlawec/v33y1990i1p1-25.html
   (accessed 2026-12-21)
8. GSA (1956), "A comparative experiment in Simplified Keyboard retraining
   and Standard Keyboard supplementary training" (Internet Archive) —
   https://archive.org/details/AComparativeExperimentInSimplifiedKeyboardRetrainingAndStandardKeyboardSupplementaryTraining
   (accessed 2026-12-21)
9. "QWERTY", Inside Adams blog, Library of Congress, April 2023 —
   https://blogs.loc.gov/inside_adams/2023/04/qwerty/ (accessed 2026-12-21)
10. Jeff Bigler, "The Dvorak Keyboard" —
    https://www.mit.edu/~jcb/Dvorak/index.html (accessed 2026-12-21)
11. Lillian G. Malt, "Keyboard design in the electronic era", PIRA Eurotype
    Forum paper No. 6, 1977, p. 6:7 —
    https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_007.pdf
    (accessed 2026-12-21)
12. Same paper, p. 6:6 (corpus description) —
    https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf
    (accessed 2026-12-21)
13. Colemak Mod-DH, "Comparison of layouts" —
    https://colemakmods.github.io/mod-dh/compare.html (accessed 2026-12-21)
14. Alternative keyboard layouts (Deskthority wiki, secondary) —
    https://deskthority.net/wiki/Alternative_keyboard_layouts
    (accessed 2026-12-21)
15. Colemak FAQ — https://colemak.com/FAQ (accessed 2026-12-21)
16. OJ Bucao, "A different philosophy in designing keyboard layouts",
    6 September 2010 —
    https://viralintrospection.wordpress.com/2010/09/06/a-different-philosophy-in-designing-keyboard-layouts/
    (accessed 2026-12-21)
17. Colemak, "Easy to learn" — https://colemak.com/Easy_to_learn
    (accessed 2026-12-21)
18. Colemak home page — https://colemak.com/ (accessed 2026-12-21)
