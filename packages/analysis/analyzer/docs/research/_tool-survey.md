<!-- packages/analysis/analyzer/docs/research/_tool-survey.md -->

# Layout analyzers and metric definitions: tool survey

## Summary

This file compares how the analyzers used by layout designers define their
metrics, what they divide by, and which corpus they read by default. Where the
source code was available it was read directly: Oxeylyzer [1][2], Oxeylyzer 2
[3], genkey [4], keymui with its metric library km_metrics [5][6], cmini [7],
the Ergo-L analyzer [24] and its copy in Kalamine [25], Michael Dickens'
optimizer [28] and Halmak's keyboard-genetics [29]. For carpalx, Hands Down,
bépo, Optimot, Arensito and Xah Lee only web pages were available [9][10][12]
[14][16][17][19][26][27]. The AKL "Keyboard layouts doc" (3rd edition) is used
for its glossary and its published genkey numbers [8]. Two tools named in the
request, a200 and keysolve, could not be read: their GitHub repositories by
ClemenPine returned 404 or refused anonymous access (tried `git ls-remote` and
WebFetch on 2026-12-21) [34]. They are described only through the doc [8].

The main result is that "SFB 1%" means different things in different tools.
The same Colemak on the same MonkeyRacer text gives 1.53% in cmini and 1.20% in
genkey, because cmini divides by bigrams and genkey divides by keystrokes
(section "Published reference values"). For the numbers to be comparable a
regression test must fix the tool, the version, the corpus file and the
fingering.

Numbers marked "computed" in this file were produced for this survey by
re-implementing the cited source code in Python and running it on the corpus
files shipped with the tools. Two re-implementations were checked against
published output: genkey on MonkeyRacer matches the doc's published genkey
values within about 0.005 points [8], and the Ergo-L port matches the English
SFU table on ergol.org [22] (details below).

## Tool-by-tool definitions

### Oxeylyzer (O-X-E-Y/oxeylyzer, main @5a85ca0, 2026-11-12)

Rust analyzer and generator by Oxey, with a REPL and a Tauri GUI [1]. Layouts
are `.dof` JSON files with a `board` and a `fingering` [2]. The data files
(corpora and layouts) live on a separate `data-files` branch, which the
program downloads as a zip [1][2].

- Default corpus: `config.toml` points to `static/language_data/shai.json`
  [1]. It is pre-computed n-gram percentages, not raw text. Its header gives
  449,763,611 characters, 359,254,204 bigrams and 271,283,623 trigrams [1].
  It contains no space character. It contains a shift symbol `⇑` at 3.05% of
  characters, because the corpus cleaner writes uppercase letters as shift
  plus lowercase [1]. The `data-files` branch also has `english.json`
  (internally also named "shai", with slightly different totals),
  `monkeyracer.json`, `e200.json` and other languages, but no French data file
  [2]. A raw MonkeyRacer text, `static/text/monkeyracer/mr.txt`
  (2,294,644 bytes, SHA-256 `6fee92e8…3aead9`), is in the main branch [1].
- N-gram counting: one pass collects characters, bigrams, skipgrams with 1, 2
  and 3 characters skipped, and trigrams [1]. Every n-gram that contains an
  unmapped character (the "replacement" character) is dropped. A skipgram only
  checks its two ends, so `e_t` across a dropped space still counts as a
  skip-1 pair [1].
- SFB: sum of bigram frequencies over every pair of _distinct_ positions typed
  by the same finger, both orders, divided by `bigram_total` [1]. Same-key
  repeats are not in the numerator because only distinct key pairs are listed,
  but they stay in the denominator [1].
- Dsfb, Dsfb2, Dsfb3: the same sum over skip-1, skip-2 and skip-3 pairs, each
  divided by its own total [1]. The REPL prints "Sfb" and "Dsfb" [1].
- Finger speed (fspeed): for each same-finger distinct pair, the frequency
  weighted as bigram + r·skip1 + r²·skip2 + r³·skip3, with
  r = `sfs` / `sfbs` weight = 1/7 by default, multiplied by distance [1]. The
  distance is the Euclidean distance between key centres (`hypot`), times 100,
  times (largest finger weight / this finger's weight) [1]. Default finger
  weights are 1.4, 3.6, 4.8, 5.5 and 3.3 from pinky to thumb [1]. The README
  still says the ratio is 0.11, which is no longer what the code does [1].
- Scissors: a bigram on two adjacent fingers of one hand (pinky-ring,
  ring-middle, middle-index) whose keys are more than 1.9 rows apart [1].
  Index-middle pairs where the index key is lower or level are excluded [1].
  Pinky-ring and ring-middle pairs count in both vertical directions [1].
  Normalised by `bigram_total`.
- LSB: index-middle bigrams on the same hand whose horizontal distance is
  1.5 keys or more [1]. Other finger pairs are not counted.
- Stretches: every same-hand pair on different fingers gets a "stretch" value:
  the key distance, plus an overlap term, minus 1.35 per finger of separation;
  only positive values count, weighted by frequency [1].
- Pinky-ring bigrams: any same-hand pinky-ring bigram, both orders [1].
- Trigrams (each divided by `trigram_total`, which includes trigrams on
  characters missing from the layout, reported as "invalid") [1]:
  - alternate: hands L-R-L or R-L-R; "alternate sfs" if first and third use
    the same finger;
  - inroll / outroll: two keys on one hand and one on the other, the two
    same-hand keys on different fingers; inward means towards the index;
  - onehand: three keys on one hand, three different fingers, one direction;
  - redirect: one hand, direction changes; "bad redirect" if none of the three
    fingers is an index (middle counts as "bad"); each has an "sfs" variant
    when first and third fingers are equal;
  - bad sfb (one-hand trigram containing an SFB), sfb (cross-hand), sft, thumb,
    other [1].
- Hand and finger use: a heatmap and per-finger usage; `max_finger_use` caps
  (pinky 9%, ring 14%, middle 20%, index 20%) only add a penalty when its
  weight is non-zero, and the default weight is 0 [1].
- Score weights (default): sfbs −7, sfs −1, stretches −0.3, pinky-ring −0.2,
  inrolls 2.5, outrolls 2.4, onehands 0.9, alternates 0.4, alternates sfs 0.1,
  redirects −3.4, redirects sfs −4.2, bad redirects −4.9, bad redirects sfs
  −5.5 [1].

### Oxeylyzer 2 (O-X-E-Y/oxeylyzer-2 @52b271a, 2026-02-12)

Early-stage rewrite, also on the web at o2.oxey.dev [3].

- Default corpus `data/english.json` _includes_ the space symbol `␣`
  (541,278,168 characters); `english_no_space.json` has the same totals as
  Oxeylyzer's shai file [3]. It ships `french.json` (121,736,485 characters,
  with space) and `french_no_space.json` [3]. Their source text is not stated.
- SFB: same-finger distinct pairs divided by `char_total`, not by the bigram
  total [3]. SFS: skip-1 same-finger pairs divided by `bigram_total` [3].
- Trigram classes: sft, sfb, inroll, outroll, alternate, redirect, onehandin,
  onehandout, thumb, invalid [3]. There is no "bad redirect". Alternation only
  needs the hand to change at both steps [3].
- The inward-direction table lists `(RP, RP | RM | RI | RT)`, so a right-pinky
  to right-pinky step counts as inward, while RP to RR does not. This looks
  like a typo for RR, but it is the shipped behaviour [3].
- Finger weights in `analyzer-config.toml`: lp 77, lr 32, lm 24, li 21, lt 46
  (mirrored on the right) [3].

### genkey 1.2 (semilin/genkey @f1f4173, 2024-07-03)

Go analyzer and generator used to make Semimak; no longer developed [4].

- Default corpus `shai-iweb` (bundled as `corpora/shai-iweb.json`, counts not
  percentages: 431,245,024 valid letters) [4].
- Corpus processing: lowercase; `? : _ "` are folded into `/ ; - '`; only
  `a–z , . / ? ; : - _ ' "` are valid. Any other character, _including space
  and newline_, resets the history, so no n-gram crosses a word boundary [4].
  Skipgrams are counted up to 10 characters apart with weight 1/2^(gap−1)
  (skip-1 = 1, skip-2 = 0.5, …) [4].
- SFB%: same-finger distinct pairs, both orders, divided by `l.Total`, the
  number of _keystrokes_ on the layout's keys, not the number of bigrams [4].
  Repeats are excluded.
- DSFB%: the decayed skipgram sum on the same pairs, divided by the same
  keystroke total [4].
- Finger speed: per finger, Σ (1·bigram + 0.5·skipgram) × (distance +
  2·0.01), divided by KPS (1.5, 3.6, 4.8, 5.5 from pinky to index) and scaled
  by 800 / total [4]. Here repeats _are_ included (the pair loop starts at
  `j = i`), costing only the 0.02 key-travel term [4]. The distance is
  1.4·dx² + dy², with no square root [4].
- LSB: index-middle and pinky-ring bigrams with a column gap of 2 or more
  (staggered x coordinates with `-stagger`) [4].
- Trigrams (top 100 by default for scoring, all for display): trigrams with a
  character not on the layout are skipped; trigrams with an SFB are counted in
  the total but in no class [4]. Classes: left/right inward and outward rolls,
  alternates (hand changes at both steps), onehands (one direction) and
  redirects [4]. There is no bad-redirect class.
- Default score: 3 × fspeed + 0.3 × |left index − right index| + 1 × LSB;
  trigram weights are all zero and trigrams are disabled [4].

### keymui and km_metrics (semilin, keymui @2f8d518, km_metrics @090fd31)

keymui is a GUI analyzer that imports metric definitions exported from the
Python repository km_metrics [5][6]. The base metrics in `metrics/base.py`
[6]:

- sfr (same-finger repeat): both strokes on the same key. sfb: same finger,
  _not_ a repeat. sfs: the sfb test applied to skipgrams [6].
- sfb-dist, sfs-dist: the same, weighted by Euclidean distance [6].
- lsb: same hand, fingers of adjacent kinds, x distance ≥ 2; lsb-dist weights
  by x distance [6].
- alt: hand changes between strokes 1-2 and strokes 1-3 are on the same hand.
  roll: strokes 1 and 3 on different hands with no same-finger step. inroll /
  outroll by direction. redir: one hand, no same-finger step, direction
  changes. sfs-redir and trill-redir split redirects whose ends share a finger
  or a key. m3roll: one hand, one direction. Also skipalt, skiproll, miniroll,
  minialt [6].
- keymui imports corpora from any text file; no default corpus is bundled
  [5].

### cmini (Apsu/cmini @0db088e, 2026-08-23)

Python Discord bot used by the AKL server [7].

- Corpora are pre-built JSON n-gram counts for 18 corpora (akl, dutch,
  english-1k/5k/10k/200/450k, french, gutenberg, monkeyracer, movie,
  mt-quotes, reddit, shai, …) [7]. The fallback corpus is `mt-quotes`; users
  choose their own, and most entries in `corpora.json` pick `monkeyracer` or
  `shai` [7]. The build script collapses whitespace and drops every n-gram
  that contains a space [7]. The source texts and their licences are not
  documented.
- SFB: bigrams whose two letters are on the same finger, excluding repeats
  (`gram[0] == gram[1]`) and space, divided by the sum of _all_ bigrams in the
  file (repeats and bigrams with unknown characters included) [7].
- Trigram stats come from a pre-computed table of 1,025 finger combinations
  (`table.json`) [7]. Trigrams with a space are skipped. Any trigram with a
  repeated letter in any two positions (`eve`, `see`) is counted as "sfR" and
  kept in the denominator only [7]. Classes: alternate, roll-in, roll-out,
  oneh-in, oneh-out, redirect, bad-redirect (no index; thumbs count as
  non-index), sfb, dsfb-red, dsfb-alt, sfT, unknown [7].
- SFS shown = dsfb-red + dsfb-alt: first and third finger equal, middle on
  another finger of the same (red) or other (alt) hand [7]. A third class
  named just "dsfb" (thumb-x-thumb) is not added to the SFS shown [7].
- "Rtl" = rolls + onehands. LH/RH = share of monogram counts on each hand,
  over the characters present on the layout [7].
- cmini has no scissor or LSB stat in this version, and uses only the finger
  of each key, not its row [7]. Two layouts with the same letters on the same
  fingers, such as Colemak and Colemak-DH on its finger map, get identical
  numbers (computed below).

### a200 and keysolve (ClemenPine)

Unverified from source (repositories unreachable, see Summary). According to
the doc, keysolve reports scissors, half scissors and lateral stretches, and
counts every ring-middle bigram as a scissor whatever the row order [8]. a200
reports in:out roll ratio, hand use and thumb statistics [8].

### "Keyboard layouts doc", 3rd edition (AKL)

The request attributes this Google Doc to "Pinapple". The doc itself gives its
author's contact as "ec0" on Discord; whether these are the same person is
unverified [8]. Its glossary [8]:

- SFB: two keys in a row with the same finger. The doc gives QWERTY around 6%,
  Dvorak 2.5%, Colemak 1.5%, modern layouts down to 0.5%, and warns that
  numbers vary with the analyzer and corpus [8].
- SFS: two keys with the same finger separated by X letters; "skip-1-gram"
  when one letter is between them [8]. Inter-word SFS (across a space) is
  named as a separate case [8].
- Finger speed: SFB and SFS distances combined, with skipgrams weighted 1,
  0.5, 0.25, 0.125… The doc says genkey and Oxeylyzer omit the square root so
  that 2u jumps cost four times a 1u jump [8]. This is still true of genkey
  but not of current Oxeylyzer, which uses `hypot` [1][4].
- Full scissor bigram (FSB): two-row vertical gap where "the finger that
  prefers being higher is not": the middle lower than any other finger, or the
  ring lower than the pinky or the index [8]. Half scissor bigram (HSB): the
  same with a one-row gap. FSS and HSS are the skip-1 versions [8].
- LSB: adjacent-finger bigrams with a horizontal distance of 2U or more, and
  semi-adjacent (ring-index) bigrams of 3.5U or more on row stagger [8]. LSS
  is the skip-1 version [8].
- Trigrams: alternate (1,1,1), roll (2,1 or 1,2, on different fingers), 3roll
  or onehand (one direction), redirect (direction change); "weak" or "bad"
  redirects use no index [8].
- The doc's layout tables take SFB, SFS, alt, roll and redirect from genkey,
  scissors from keysolve, and in:out roll and hand use from a200, all on the
  MonkeyRacer corpus (MonkeyType plus TypeRacer quotes with duplicates
  removed) [8].

### carpalx (Martin Krzywinski)

Web pages only (the mkweb mirror returned 503; the mk.bcgsc.ca pages were
read) [9][10].

- Effort per text E = (1/N) Σ nᵢ eᵢ over triads (three-key windows) [9].
  Spaces are removed before triads are formed, so triads run across word
  boundaries; triads overlap; effortless triads still count in N [9].
- Triad effort eᵢ = k_b·bᵢ + k_p·pᵢ + k_s·sᵢ. Base and penalty terms nest:
  bᵢ = k₁b₁(1 + k₂b₂(1 + k₃b₃)) [9].
- Per-key penalty pⱼ = w₀ + w_hand·P_hand + w_row·P_row + w_finger·P_finger
  [9].
- Stroke path sᵢ = f_h·p_h + f_r·p_r + f_f·p_f, where p_h is 0 (both hands, not
  alternating), 1 (alternating) or 2 (same hand), p_r has 8 classes (0 = same
  row … 7 = non-monotonic with an upward jump > 1) and p_f has 8 classes
  (0 = all different and monotonic … 5 = same finger, key repeat, 7 = same
  finger, no repeat) [9]. A repeat is therefore scored, but less than a true
  same-finger move.
- Default parameter set mod_01: k₁ 1, k₂ 0.367, k₃ 0.235; k_b 0.3555,
  k_p 0.6423, k_s 0.4268; w₀ 0, w_hand 1, w_row 1.3088, w_finger 2.5948;
  P_hand 0/0; P_row: number 1.5, top 0.5, home 0, bottom 1; P_finger: index 0,
  middle 0, ring 0.5, pinky 1; f_h 1, f_r 0.3, f_f 0.3 [10].
- The per-key base-effort grid is only given as an image on the page and was
  not transcribed (unverified) [9].
- English training corpus: 13 Project Gutenberg books (Alice in Wonderland,
  Dracula, Great Expectations, Huckleberry Finn, Moby Dick, Dorian Gray, Pride
  and Prejudice, Sense and Sensibility, Tom Sawyer, Sherlock Holmes, Monte
  Cristo, Ulysses, Walden) [9].

### Xah Lee's layout pages

The pages are a catalogue with a character-frequency heatmap per layout and a
"Character Frequency Plot" tool for pasted text [12][13]. No SFB, roll or
effort analyzer with a defined formula was found on the pages read; the
layout descriptions repeat each designer's own claims (for example "Minimizes
repeated same finger") [12].

### Hands Down (Alan Reiser)

Reiser reports finger and hand load, SFB per finger with a total, the five
worst SFBs and the five worst neighbour-finger bigrams [14]. Reiser uses the
Colemak-DH analysis tool with default settings for those tables, KLAnext on a
60 kB mixed English, code and "Proglish" corpus, and other KLAs [14]. Reiser's rules
of thumb: hand imbalance under about 3–4% feels balanced, and more than 0.3%
SFB on any one finger is noticeable [14]. Reiser says no analyzer fully measures
inward/outward rolls, "pinballing" or redirects [14].

### bépo

- Bépo 0.1 was generated by a script by Nicolas Chartier ("Crako") [17]. Digrams
  with space or newline were excluded. Each digram was put in one of four
  classes: two hands, inward roll, outward roll, same finger. Trigrams were
  reduced to their first and third symbols, classed as same hand or not [17].
  Each class had a cost, the only constraint being that the four costs
  increase in that order; the values are not published [17].
- Keys were grouped by an accessibility map ("CAT") tuned by hand, and the
  search tried all 8! arrangements of the first group, then refined group by
  group until stable [17].
- Corpus: Thomas Tempé's corpus, split into text and source code [17]. The
  wiki also lists corpus-johnix (used for 0.1), Le Monde extracts, source code
  extracts and a 25 MB `romans.txt.bz2` of literary works, with download links
  [18]. The frequency page uses Tempé's corpus (1,616,343 characters) and a
  June 2008 French Wikipedia dump (950,360,866 characters) [15].
- The methodology page is a draft and gives no numeric costs [16].

### bclnr/kb-layout-evaluation (2020)

A bigram cost script: each bigram costs the two key weights plus a same-hand
penalty from a finger-pair and row-jump table, for example index-index 2.5,
3.5 or 4.5 for 0, 1 or 2 rows, and middle-index −1.5 on the same row [33].
Penalties apply only on the same hand and not to the same key ("aa"), so
repeats are free [33]. Bigram frequencies come from Practical Cryptography and
Norvig, plus a personal corpus for punctuation [33]. The author now calls the
evaluation no longer relevant [33].

### Optimot

The site states goals (less movement, more fluency, less fatigue) but no tool,
corpus or metric [19][20]. Ergo-L's comparison page reports that the Optimot
author measures 10.3% right-pinky load, not the 11.2% shown by the Ergo-L
analyzer, and claims "son droit au secret" over the corpus and method [23].

### Ergo-L analyzer (Nuclear-Squid/ergol @03c6c7c, 2026-09-22)

The site claims Ergo-L beats Bépo in French and Dvorak in English, and links
its analyzer as "Stats" [21]. The analyzer behind ergol.org/stats is
`code/layout-analyzer.js`, drawn with the `x-keyboard` component [24].
Kalamine (@a9724bf) ships a copy of it and adds a Leipzig
"fra_mixed-typical_2012_1M-sentences" corpus [25].

- Corpora: `corpus/fr.txt` (Don Quichotte, translated by Charles Furne,
  2,116,004 bytes), `corpus/en.txt` (Don Quixote, Ormsby translation,
  2,340,559 bytes), and their merge `en+fr`, which is the default [24]. They
  are Project Gutenberg texts [24][25].
- `chardict.py` lowercases; digits, space, tab and newlines are ignored and
  break n-grams; frequencies are divided by the number of kept characters and
  rounded (4 decimals for digrams, 3 for trigrams) [24].
- Each character is turned into a key sequence, including dead keys (the ★
  one-dead-key adds a stroke). Shift and AltGr add no stroke; their level only
  breaks ties between two ways of typing a character [24]. Typographic
  apostrophe, guillemets and dashes are substituted by ASCII forms first [24].
- Every two-key window is normalised by the total of all windows, including
  windows from n-grams with an unsupported character [24].
- Digram classes [24]: SKB (same key, reported as SKU), SFB (same finger,
  different key, reported as SFU), hand change, scissor, extended scissor,
  LSB, inward roll, outward roll. A scissor is a same-hand bigram on two rows
  or more apart, or for pinky-ring any row difference except pinky on home
  with ring on top [24]. "LSB" here means any same-hand, non-scissor bigram
  that uses an inner-column index key (T G B Y H N) or a key outside the
  1DFH block [24]. Rolls are the remaining same-hand bigrams.
- Trigram classes: SKS and SFS (first and third keys on the same finger,
  same or different key, whatever the middle key), redirect (one hand,
  three fingers, direction change, an index involved), bad redirect (no
  index) [24].
- Finger assignment is the traditional ISO one from `x-keyboard` (Z on the
  left pinky, B and N on the indexes), even when a layout declares an "ergo"
  geometry [24].
- The glossary defines SFU and SKU as percentages "du nombre total de
  bigrammes" [24].

### Arensito (Håkon Hallingstad)

The design aim was the lowest chance of using the same finger twice in a row,
low pinky work, even hand use and many adjacent-key "rolling" strokes [27].
The comparison applet sums a distance per key: from the previous key when the
same finger is reused, otherwise back to home and out to the new key [26]. It
ignores finger strength and non-letter keys, and reports only relative
results: Dvorak about 10% more finger distance and about 100% more same-finger
strokes than Arensito, QWERTY over 100% and about 400% more [26]. The corpus
was nine English text files (`data.tar.bz2`); no cost function is
published [27].

### Michael Dickens' optimizer (michaeldickens/Typing @b4431cb, 2016)

C genetic optimizer scoring every digraph [28].

- Digraph cost is the sum of independent terms on the same hand: inward roll −40
  (adjacent fingers, same row, no centre or outer column), outward roll 5, same
  hand 5, same finger (pinky 150, ring 140, middle 110, index 90, thumb 100),
  row change down 10 or up 15, hand warp 25, hand smooth −5, home-row jump 100
  (−90 when the index is on the bottom row), double jump 220, ring jump 40,
  to-centre 30, to-outside 30; shift 100, double shift 150 [28].
- Same finger returns 0 for the same key, so repeats are not penalised [28].
- Finger overload: maxima of 9/11.5/22/22/18% per finger from pinky to thumb
  (7.5/10/20/20/18% in Kinesis mode), penalties 40/30/20/20/20 [28].
- The 30-key distance grid in `values.c` is
  `40 40 30 40 70 80 40 30 40 40 / 0 0 0 0 30 30 0 0 0 0 /
70 70 70 50 95 60 40 60 70 70`; the README prints an older, different grid
  [28].
- Bundled digraph lists include space digraphs (`" t"`) for prose, casual,
  C, Java, Perl, Ruby, formal and news texts [28].

### keyboard-genetics, the Halmak generator (MadRabbit @21a6171, 2016)

- The program "types" the text until an effort budget (3,000,000) is spent;
  the score is the number of characters typed [29]. Each key has an effort
  (a measured grid, home row 0) and a distance [29].
- Overheads: same finger (not the same key) adds (previous key effort + 1)
  × 10; otherwise same hand adds (previous effort + 1) × 1; a shifted key
  adds retraction from the opposite-hand shift [29]. Space and tab have zero
  effort, and repeats are skipped [29].
- Evenness compares finger use to 12.5% after dividing by finger strengths
  0.75, 0.9, 1.0, 0.95 [29].
- The text corpus was online articles that are not distributed [29].

## Disagreements between tools

- **Do repeats count as SFB?** No in Oxeylyzer, Oxeylyzer 2, genkey's SFB,
  cmini, km_metrics, Ergo-L, Dickens and Halmak [1][3][4][6][7][24][28][29].
  But genkey's finger speed includes repeats at a near-zero cost [4], carpalx
  scores "same, key repeat" as finger-path class 5 [9], and the Layouts Wiki
  prints "Same finger" including repeats (Semimak 2.38%, of which 1.71% same
  key, 0.67% different key) [32]. Repeats always stay in the denominator in
  Oxeylyzer and cmini [1][7].
- **Denominator.** Bigrams excluding space (Oxeylyzer, cmini) [1][7];
  characters including space (Oxeylyzer 2 SFB) [3]; keystrokes on layout keys
  (genkey) [4]; key windows of non-space digrams (Ergo-L) [24]. On the same
  MonkeyRacer text, Colemak is 1.53% in cmini and 1.20% in genkey (computed
  below). Oxeylyzer 2's French SFB for AZERTY drops from 7.31% to 5.11% only by
  switching to the corpus with spaces (computed below).
- **Space.** Removed with cross-word joins in carpalx [9]; breaks n-grams in
  genkey, cmini and Ergo-L [4][7][24]; dropped but still bridged by skipgrams
  in Oxeylyzer [1]; kept as a key in Oxeylyzer 2's default data and in
  Dickens' digraphs [3][28].
- **Shift and case.** Oxeylyzer inserts a shift symbol, worth 3% of
  characters [1]; genkey, cmini and Ergo-L lowercase [4][7][24]; Dickens and
  Halmak add an explicit shift cost [28][29].
- **Skipgram weighting.** Oxeylyzer: skip-1 only for Dsfb, (1/7)^k decay in
  fspeed up to skip-3 [1]. genkey: 1/2^(gap−1) up to gap 10, all summed into
  DSFB [4]. cmini: skip-1 from trigrams only, the middle finger must differ,
  and any letter repeat (`eve`) removes the trigram from SFS [7]. Ergo-L: skip-1
  from trigrams, whatever the middle [24]. Oxeylyzer 2: raw skip-1 [3].
- **Scissors.** The doc counts only "wrong" vertical orders (middle lower,
  ring lower than pinky or index) [8]. keysolve counts all ring-middle pairs
  [8]. Oxeylyzer counts all two-row pinky-ring and ring-middle pairs, and
  middle-index only with the middle lower [1]. Ergo-L counts any same-hand
  pair two rows apart, and pinky-ring pairs one row apart except pinky home
  with ring top [24]. cmini and genkey have no scissor stat [4][7].
- **LSB.** Index-middle at ≥1.5 keys only (Oxeylyzer) [1]; index-middle and
  pinky-ring at ≥2 columns (genkey) [4]; adjacent fingers at x ≥ 2
  (km_metrics) [6]; adjacent ≥2U and ring-index ≥3.5U (doc) [8]; any bigram
  with an inner-column or out-of-block key (Ergo-L) [24].
- **What is a roll.** Oxeylyzer, cmini and genkey roll = two keys on one hand
  next to a hand change, inside a trigram [1][4][7]; km_metrics also requires no
  same-finger step [6]. Ergo-L "roulements" and Dickens' rolls are bigrams
  [24][28]; Dickens even requires adjacent fingers on the same row [28].
  Oxeylyzer's single "onehands" mixes in and out; cmini splits them [1][7].
- **Bad redirects.** "No index" in Oxeylyzer, cmini, Ergo-L and the doc
  [1][7][8][24]. Oxeylyzer counts the middle finger as "bad", and so does cmini
  for thumbs [1][7]. genkey and Oxeylyzer 2 have no such class [3][4].
- **Distance.** Euclidean in current Oxeylyzer and km_metrics [1][6];
  1.4·dx² + dy² without root in genkey [4]; centre distance via home row in
  Arensito [26]; fixed grids in carpalx, Dickens and Halmak [10][28][29].
- **Row awareness.** cmini uses fingers only, so it cannot see Colemak-DH's
  changes or scissors [7].

## Published reference values

Values copied exactly as published. "Downloadable" refers to the corpus.

| Layout                                   | Metric                                        | Value                                    | Tool + version                                    | Corpus                                      | Source          |
| ---------------------------------------- | --------------------------------------------- | ---------------------------------------- | ------------------------------------------------- | ------------------------------------------- | --------------- |
| Colemak                                  | SFB / SFS                                     | 1.198 / 7.462                            | genkey (doc 3rd ed.)                              | MonkeyRacer (`mr.txt` in [1])               | [8]             |
| Colemak                                  | Alt / Roll / Redir                            | 29.6 / 46 / 12.1                         | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Colemak                                  | Scissors                                      | 0.37                                     | keysolve (doc)                                    | MonkeyRacer                                 | [8]             |
| Colemak DH                               | SFB / SFS                                     | 1.177 / 7.483                            | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Canary                                   | SFB / SFS / Alt / Roll / Redir                | 0.684 / 7.038 / 31.5 / 49.7 / 7.8        | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Graphite                                 | SFB / SFS / Alt / Roll / Redir                | 0.707 / 5.181 / 40.2 / 45.1 / 3.4        | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Gallium                                  | SFB / SFS / Alt / Roll / Redir                | 0.644 / 5.149 / 40.2 / 45.2 / 3.4        | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Sturdy                                   | SFB / SFS / Alt / Roll / Redir                | 0.656 / 5.566 / 34 / 49.7 / 6            | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Semimak JQ                               | SFB / SFS / Alt / Roll / Redir                | 0.730 / 5.366 / 41 / 41.5 / 5.9          | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| ISRT                                     | SFB / SFS / Alt / Roll / Redir                | 0.599 / 6.484 / 31.4 / 49.6 / 8.9        | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Mtgap                                    | SFB / SFS                                     | 1.048 / 6.661                            | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Hands Down Neu                           | SFB / SFS                                     | 0.782 / 6.950                            | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| Engram                                   | SFB / SFS                                     | 1.242 / 6.294                            | genkey (doc)                                      | MonkeyRacer                                 | [8]             |
| AZERTY / Bépo / Ergo-L / Dvorak / QWERTY | SFU, French                                   | 7.97 / 2.55 / 1.22 / 3.31 / 7.16 %       | ergol.org analyzer, table dated before 2024-03-19 | Ergo-L `fr`                                 | [22][24]        |
| AZERTY / Bépo / Ergo-L / Dvorak / QWERTY | SFU, English                                  | 6.31 / 3.01 / 1.20 / 2.62 / 5.76 %       | ergol.org analyzer                                | Ergo-L `en`                                 | [22]            |
| Optimot                                  | right-pinky load                              | 10.3% (author) vs 11.2% (Ergo-L)         | author's tool, unpublished                        | secret                                      | [23]            |
| Semimak                                  | SFB same-finger incl. repeats / different key | 2.38% / 0.67%                            | Layouts Wiki, version not stated                  | MonkeyRacer, letters + `',.`                | [32]            |
| Semimak                                  | SFS (skipgram) different key                  | 3.52%                                    | Layouts Wiki                                      | MonkeyRacer                                 | [32]            |
| QWERTY / Dvorak                          | carpalx effort                                | 3.000 / 2.098 (search snippet; page 503) | carpalx mod_01                                    | 13 Gutenberg books                          | [11] unverified |
| QWERTY                                   | carpalx effort split                          | base 1.000, penalty 1.000, path 1.000    | carpalx mod_01                                    | English corpus                              | [10]            |
| Dvorak / Colemak / Workman / Halmak      | efficiency vs QWERTY                          | +77% / +84% / +101% / +134%              | keyboard-genetics                                 | not distributed                             | [30]            |
| QWERTY / Dvorak / Colemak / Workman      | characters typed for effort 2000              | 420 / 595 / 771 / 859                    | keyboard-genetics test                            | Star Wars crawl fixture in `test/helper.js` | [29]            |
| Colemak-DH / MTGAP / Workman / Dvorak    | effort vs Hands Down                          | +4% / +6% / +21% / +31%                  | not stated                                        | 200K-word mix                               | [14]            |
| Dvorak / QWERTY                          | finger distance vs Arensito                   | +10% / +100%                             | Arensito applet                                   | "random texts"                              | [26]            |

The doc's rows depend on the exact layout variant: its Canary and Sturdy are
angle-modded (bottom-left row shifted one finger inward) [8].

### Computed values (this survey; reproducible from the cited commits)

Method: each tool's metric code was re-implemented in Python from the cited
files and run on the corpus files at the cited commits. Layout rows are given
so that each value can be reproduced.

**genkey 1.2 on MonkeyRacer** (corpus built from `mr.txt` [1] with genkey's
`GetTextData` rules [4]; 1,857,191 valid letters). This reproduces the doc's
published values within 0.005 points of SFB and SFS [8]:

| Layout (rows used)                                 | SFB   | DSFB  | Alt   | Rolls (sum of 4) | Redirect | Doc value [8] |
| -------------------------------------------------- | ----- | ----- | ----- | ---------------- | -------- | ------------- |
| Colemak (`qwfpgjluy;/arstdhneio'/zxcvbkm,./`)      | 1.199 | 7.464 | 29.59 | 45.99            | 12.12    | 1.198 / 7.462 |
| Canary angle (`wlypkzxou;/crstbfneia'/jvdgqmh/,.`) | 0.686 | 7.040 | 31.46 | 49.71            | 7.83     | 0.684 / 7.038 |
| Graphite (`bldwz'fouj;/nrtsgyhaei,/qxmcvkp.-/`)    | 0.710 | 5.184 | 40.20 | 45.11            | 3.45     | 0.707 / 5.181 |
| Gallium (`bldcvzyou,/nrtsgphaei/qxmwjkf';.`)       | 0.645 | 5.151 | 40.21 | 45.20            | 3.44     | 0.644 / 5.149 |
| Sturdy angle (`vmlcpxfouj/strdy.naei/kqgwzbh';,`)  | 0.658 | 5.568 | 33.99 | 49.68            | 5.99     | 0.656 / 5.566 |
| Semimak JQ (genkey file)                           | 0.739 | 5.382 | 41.03 | 41.47            | 5.92     | 0.730 / 5.366 |
| ISRT (genkey file)                                 | 0.606 | 6.509 | 31.41 | 49.54            | 8.91     | 0.599 / 6.484 |
| QWERTY (`qwertyuiop/asdfghjkl;/zxcvbnm,./`)        | 4.674 | 9.979 | 26.56 | 38.20            | 14.47    | —             |
| Dvorak (genkey file)                               | 2.095 | 6.589 | 43.46 | 39.30            | 4.36     | —             |
| Workman (genkey file)                              | 2.374 | 7.112 | 28.73 | 43.81            | 12.01    | —             |

The same code on genkey's bundled `shai-iweb.json` gives QWERTY 5.250 / 9.642,
Dvorak 2.260 / 6.691, Colemak 1.092 / 7.903, Semimak 0.703 / 5.799 (SFB / DSFB)
[4].

**cmini @0db088e** (finger-only; ortho or stagger files from `layouts/`) [7]:

| Layout file          | Corpus      | SFB  | SFS   | Alt   | Roll in / out | Redirect (bad) | LH / RH       |
| -------------------- | ----------- | ---- | ----- | ----- | ------------- | -------------- | ------------- |
| qwerty               | monkeyracer | 5.97 | 12.34 | 19.23 | 20.32 / 17.66 | 6.16 (0.38)    | 54.48 / 45.52 |
| dvorak               | monkeyracer | 2.67 | 7.52  | 34.53 | 25.06 / 13.84 | 2.32 (0.48)    | 46.36 / 53.64 |
| colemak = colemak-dh | monkeyracer | 1.53 | 8.69  | 22.10 | 23.38 / 22.01 | 7.32 (1.98)    | 44.21 / 55.79 |
| workman              | monkeyracer | 3.04 | 8.03  | 20.91 | 21.95 / 21.26 | 8.23 (0.92)    | 48.39 / 51.61 |
| canary (angle)       | monkeyracer | 0.81 | 7.93  | 24.27 | 21.69 / 27.45 | 3.48 (0.08)    | 42.31 / 57.69 |
| graphite             | monkeyracer | 0.90 | 4.96  | 32.92 | 20.35 / 24.34 | 2.31 (0.22)    | 46.49 / 53.51 |
| sturdy               | monkeyracer | 0.83 | 5.99  | 27.48 | 22.18 / 27.00 | 3.12 (0.16)    | 43.22 / 56.78 |
| gallium              | monkeyracer | 0.80 | 5.06  | 32.63 | 19.56 / 25.08 | 2.27 (0.22)    | 46.56 / 53.44 |
| semimak              | monkeyracer | 1.03 | 5.46  | 32.55 | 18.32 / 23.08 | 4.29 (0.25)    | 45.34 / 54.66 |
| azerty               | french      | 7.19 | 5.54  | 17.68 | 16.57 / 15.70 | 4.63 (0.44)    | 57.74 / 42.26 |
| bepo                 | french      | 2.45 | 7.20  | 30.27 | 23.73 / 12.79 | 1.94 (0.23)    | 49.17 / 50.83 |
| optimot              | french      | 1.29 | 6.50  | 31.33 | 25.10 / 13.19 | 1.51 (0.04)    | 46.33 / 53.67 |
| ergol                | french      | 0.93 | 4.62  | 17.48 | 20.40 / 19.59 | 4.91 (0.33)    | 55.23 / 44.77 |

In cmini's French corpus, 10.90% of trigrams are "sfR" and 8–18% are
"unknown" (accented letters missing from the layout files), and both stay in
the denominator [7]. The French trigram figures are therefore low for every
layout. Its `azerty` file has no `é`, `è` or `à` keys [7].

**Oxeylyzer @5a85ca0, finger-only part** (SFB, Dsfb and trigram classes on
the `data-files` layouts, ortho traditional fingering; scissors, LSB and
fspeed need the full geometry and were not computed) [1][2]. Not checked
against the compiled program:

| Layout     | Corpus      | Sfb   | Dsfb   | Alt + alt-sfs | In / out rolls  | Redirects (all 4) | Invalid |
| ---------- | ----------- | ----- | ------ | ------------- | --------------- | ----------------- | ------- |
| qwerty     | shai        | 6.264 | 10.259 | 24.560        | 18.805 / 15.738 | 12.272            | 8.305   |
| dvorak     | shai        | 2.631 | 6.377  | 41.598        | 22.043 / 13.821 | 3.093             | 7.403   |
| colemak_dh | shai        | 1.282 | 7.877  | 28.240        | 23.402 / 19.488 | 9.794             | 8.305   |
| canary     | shai        | 0.860 | 7.280  | 31.198        | 22.008 / 23.068 | 6.574             | 7.383   |
| sturdy     | shai        | 0.866 | 5.509  | 33.365        | 21.325 / 23.259 | 4.899             | 7.403   |
| gallium_v2 | shai        | 0.883 | 5.676  | 39.191        | 19.587 / 21.648 | 2.769             | 7.403   |
| semimak    | shai        | 0.815 | 5.200  | 37.144        | 18.869 / 20.804 | 6.234             | 7.383   |
| colemak_dh | monkeyracer | 1.466 | 8.019  | 27.354        | 22.415 / 20.199 | 10.938            | 7.674   |
| canary     | monkeyracer | 0.790 | 7.968  | 29.809        | 20.857 / 26.437 | 7.412             | 5.106   |

Sturdy's author published Sfb 0.870% and Dsfb 5.996% with Oxeylyzer, corpus
not stated. This matches the shai Sfb above but the Dsfb is closer to the
MonkeyRacer value (5.984), so the README probably predates the current data or
code (unverified).

**Ergo-L analyzer port** (`layout-analyzer.js` @03c6c7c, keymaps from
`keymaps/`, Ergo-L corpora) [24]. The English column reproduces the published
table [22] (AZERTY 6.31 = 6.31, Bépo 3.02 vs 3.01, Ergo-L 1.17 vs 1.20, Dvorak
2.70 vs 2.62, QWERTY 5.74 vs 5.76). The French column does not match the
published table (for example AZERTY 7.10 vs 7.97). That table was written
before the 2024-03-19 page split and the 2024–2026 changes to the analyzer
and corpus, so the live site should now show the computed values (unverified
in a browser):

| Layout     | Corpus | SFU  | SKU  | Scissors | LSB  | SFS  | Redirect / bad |
| ---------- | ------ | ---- | ---- | -------- | ---- | ---- | -------------- |
| ergol      | fr     | 1.12 | 2.55 | 0.96     | 3.98 | 5.1  | 5.1 / 0.35     |
| bepo       | fr     | 2.57 | 2.51 | 0.50     | 3.45 | 8.6  | 2.2 / 0.34     |
| optimot    | fr     | 0.80 | 2.61 | 0.74     | 4.61 | 6.2  | 1.8 / 0.03     |
| azerty     | fr     | 7.10 | 2.48 | 4.33     | 8.46 | 8.4  | 4.8 / 0.23     |
| qwerty     | fr     | 6.60 | 2.46 | 3.30     | 8.39 | 8.1  | 4.3 / 0.37     |
| ergol      | en     | 1.17 | 2.66 | 1.42     | 7.45 | 9.1  | 6.2 / 0.52     |
| bepo       | en     | 3.02 | 2.78 | 1.71     | 3.01 | 8.7  | 1.7 / 0.16     |
| azerty     | en     | 6.31 | 2.67 | 5.29     | 8.56 | 11.4 | 4.5 / 0.50     |
| qwerty     | en     | 5.74 | 2.64 | 3.53     | 8.88 | 12.3 | 4.9 / 0.45     |
| dvorak     | en     | 2.70 | 2.68 | 0.40     | 6.57 | 7.1  | 1.4 / 0.52     |
| colemak-dh | en     | 1.65 | 2.68 | 0.48     | 5.89 | 8.7  | 4.8 / 1.12     |
| ergol      | en+fr  | 1.14 | 2.61 | 1.19     | 5.73 | 7.0  | 5.7 / 0.42     |

**Oxeylyzer 2 French data** (same-finger different-key, ortho traditional;
SFB over bigrams here, not over characters as Oxeylyzer 2 itself divides) [3]:
on `french_no_space.json`, AZERTY 7.312, Bépo 2.127, Optimot 1.276, Ergo-L
0.940 (with the ★ key left empty); on `french.json` with spaces, 5.106, 1.486,
0.891 and 0.657.

## Downloadable corpora

| Corpus                     | Where                                                                 | Size                                                          | Notes                                                                                                         |
| -------------------------- | --------------------------------------------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| MonkeyRacer raw text       | `static/text/monkeyracer/mr.txt` in [1]                               | 2,294,644 bytes                                               | MonkeyType + TypeRacer quotes [8]; SHA-256 `6fee92e8b4ff0e3eaedb813ce36e8d0f91d7e893126188b7f32c8c93c31aead9` |
| MonkeyRacer n-grams        | `language_data/monkeyracer.json` in [2]; `corpora/monkeyracer` in [7] | 1,911,891 chars (Oxeylyzer)                                   | pre-processed only                                                                                            |
| Shai / iweb raw text       | colemak.com `iweb-corpus-samples-cleaned.txt.xz` [31]                 | 137,530,428 bytes compressed (HEAD, last modified 2021-03-20) | licence not stated [31]                                                                                       |
| Shai n-grams               | `shai.json` in [1]; `shai-iweb.json` in [4]; `corpora/shai` in [7]    | 449.8 M chars (Oxeylyzer)                                     | no space; Oxeylyzer adds shift                                                                                |
| Ergo-L `fr`, `en`, `en+fr` | `corpus/` in [24]                                                     | 2.1 MB, 2.3 MB, 4.5 MB text                                   | Gutenberg Don Quixote in two languages                                                                        |
| Leipzig French 2012        | `kalamine/www/corpus/` in [25]                                        | 1 M sentences                                                 | JSON stats only in the repo                                                                                   |
| cmini `french`             | `corpora/french` in [7]                                               | 106.3 M chars                                                 | origin not documented                                                                                         |
| Oxeylyzer 2 `french`       | `data/french.json` in [3]                                             | 121.7 M chars                                                 | origin not documented                                                                                         |
| bépo corpora               | corpus-johnix.zip, romans.txt.bz2 and extracts [18]                   | romans: 25,003,017                                            | links not re-checked                                                                                          |
| Dickens digraphs           | `freq_types/` in [28]                                                 | counts only                                                   | eight text genres                                                                                             |
| carpalx                    | 13 Gutenberg books [9]                                                | not stated                                                    | list only                                                                                                     |

Not downloadable: Halmak's article corpus [29], Optimot's corpus [23], Hands
Down's 200K-word mix [14], Arensito's data archive (not checked) [27].

## Relevance to Ergopti

A French and English layout needs its metrics pinned to one definition before
any number becomes a test. The safest reproducible baselines found here are
genkey on `mr.txt` for English (published and re-computed values agree) and
the Ergo-L analyzer on its Gutenberg corpora for French and English (the
English table re-computes). Both state repeats separately (SKU) or exclude
them, and both ignore space. Ergo-L's port is the only one that models French
dead keys, which matters for Ergopti's accented letters. Any regression test
should record the tool commit, the corpus hash, the fingering (traditional or
angle) and the denominator.

## Sources

1. O-X-E-Y/oxeylyzer, branch main, commit 5a85ca0 (README.md, config.toml,
   oxeylyzer-core/src/{generate,fast_layout,trigram_patterns,analyzer_data,
   data,corpus_cleaner}.rs, oxeylyzer-repl/src/display.rs,
   static/language_data/shai.json, static/text/monkeyracer/mr.txt), cloned —
   https://github.com/O-X-E-Y/oxeylyzer (accessed 2026-12-21)
2. O-X-E-Y/oxeylyzer, branch data-files, commit 9cd336c (static/language_data,
   static/layouts), downloaded by the program from
   https://github.com/o-x-e-y/oxeylyzer/archive/refs/heads/data-files.zip,
   cloned — https://github.com/O-X-E-Y/oxeylyzer (accessed 2026-12-21)
3. O-X-E-Y/oxeylyzer-2, commit 52b271a (README.md, analyzer-config.toml,
   core/src/{trigrams,stats,analyze}.rs, data/\*.json), cloned —
   https://github.com/O-X-E-Y/oxeylyzer-2 (accessed 2026-12-21)
4. semilin/genkey, commit f1f4173 (README.md, config.toml, text.go, layout.go,
   generate.go, output.go, corpora/shai-iweb.json, layouts/), cloned —
   https://github.com/semilin/genkey (accessed 2026-12-21)
5. semilin/keymui, commit 2f8d518 (README.md, Cargo.toml), cloned —
   https://github.com/semilin/keymui (accessed 2026-12-21)
6. semilin/km_metrics, commit 090fd31 (metrics/base.py), cloned —
   https://github.com/semilin/km_metrics (accessed 2026-12-21)
7. Apsu/cmini, commit 0db088e (util/analyzer.py, util/layout.py,
   util/corpora.py, util/consts.py, scripts/data.py, table.json,
   corpora.json, corpora/, layouts/, cmds/sfs.py), cloned —
   https://github.com/Apsu/cmini (accessed 2026-12-21)
8. Keyboard layouts doc (3rd edition), Google Docs, text export —
   https://docs.google.com/document/d/1W0jhfqJI2ueJ2FNseR4YAFpNfsUM-_FlREHbpNGmC2o
   (accessed 2026-12-21)
9. carpalx, Typing effort model —
   https://mk.bcgsc.ca/carpalx/?typing_effort (accessed 2026-12-21)
10. carpalx, Model parameters —
    https://mk.bcgsc.ca/carpalx/?model_parameters (accessed 2026-12-21)
11. carpalx, Dvorak page (fetch returned 503; value seen only in a search
    result summary) — https://mkweb.bcgsc.ca/carpalx?dvorak
    (accessed 2026-12-21)
12. Xah Lee, Ergonomic Keyboard Layouts —
    http://xahlee.info/kbd/dvorak_and_all_keyboard_layouts.html
    (accessed 2026-12-21)
13. Xah Lee, Character Frequency Plot —
    http://xahlee.info/kbd/char_frequency_counter.html (accessed 2026-12-21)
14. Alan Reiser, Hands Down statistics —
    https://www.sites.google.com/alanreiser.com/handsdown/home/statistics
    (accessed 2026-12-21)
15. bépo wiki, Fréquence des caractères —
    https://bepo.fr/wiki/Fr%C3%A9quence_des_caract%C3%A8res
    (accessed 2026-12-21)
16. bépo wiki, Méthodologie — https://bepo.fr/wiki/M%C3%A9thodologie
    (accessed 2026-12-21)
17. bépo wiki, Création de la version 0.1 —
    https://bepo.fr/wiki/Cr%C3%A9ation_de_la_version_0.1
    (accessed 2026-12-21)
18. bépo wiki, Corpus — https://bepo.fr/wiki/Corpus (accessed 2026-12-21)
19. Optimot home page — https://optimot.fr/ (accessed 2026-12-21)
20. Optimot, Présentation — https://optimot.fr/presentation.html
    (accessed 2026-12-21)
21. Ergo-L home page — https://ergol.org/ (accessed 2026-12-21)
22. Ergo-L, Présentation (SFU table) — https://ergol.org/presentation/
    (accessed 2026-12-21)
23. Ergo-L, comparison with Bépo — https://ergol.org/bepo/
    (accessed 2026-12-21)
24. Nuclear-Squid/ergol, commit 03c6c7c (code/layout-analyzer.js,
    code/x-keyboard.js, corpus/, keymaps/, www/content/presentation/index.md,
    www/content/ressources/glossaire.md; history fetched to date the SFU
    table), cloned — https://github.com/Nuclear-Squid/ergol
    (accessed 2026-12-21)
25. OneDeadKey/kalamine, commit a9724bf (kalamine/www/corpus/README.md,
    kalamine/www/mjs/layout-analyzer.js), cloned —
    https://github.com/OneDeadKey/kalamine (accessed 2026-12-21)
26. Håkon Hallingstad, Arensito comparison —
    https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard/compare
    (accessed 2026-12-21)
27. Håkon Hallingstad, Arensito development —
    https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard/arensito_devel
    (accessed 2026-12-21)
28. michaeldickens/Typing, commit b4431cb (README.md, doc/Fitness.md,
    values.c, fitness.c, freq_types/), cloned —
    https://github.com/michaeldickens/Typing (accessed 2026-12-21)
29. MadRabbit/keyboard-genetics, commit 21a6171 (README.md, src/config.js,
    src/runner.js, src/stats.js, test/runner_test.js, test/cluster_test.js,
    test/helper.js), cloned — https://github.com/MadRabbit/keyboard-genetics
    (accessed 2026-12-21)
30. MadRabbit/halmak README — https://github.com/MadRabbit/halmak
    (accessed 2026-12-21)
31. mattmc3, gist downloading Shai's corpus (URL
    https://colemak.com/pub/corpus/iweb-corpus-samples-cleaned.txt.xz, size
    checked with an HTTP HEAD request) —
    https://Gist.github.com/mattmc3/40a1f4da21dcd73f7880195b279ba94c
    (accessed 2026-12-21)
32. Layouts Wiki, Semimak (secondary aggregator) —
    https://layouts.wiki/layouts/english/2021/semimak/ (accessed 2026-12-21)
33. bclnr/kb-layout-evaluation, commit dfe846e (README.md), cloned —
    https://github.com/bclnr/kb-layout-evaluation (accessed 2026-12-21)
34. ClemenPine/keysolve-web (seen in search results; WebFetch returned 404,
    and `git ls-remote` on ClemenPine/a200 and ClemenPine/keysolve required
    credentials) — https://github.com/ClemenPine/keysolve-web
    (accessed 2026-12-21)
