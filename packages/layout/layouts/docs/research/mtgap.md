<!-- packages/layout/layouts/docs/research/mtgap.md -->

# MTGAP

## Summary

"MTGAP" is a family of English keyboard layouts generated between about 2008 and
2012 by Michael Dickens, who signs as MTGAP online [1][2][12]. They made them with
their own C optimizer, published as `michaeldickens/Typing`. They say they started
that program in 2008 [2]. The layout most people now call "MTGAP" is the unnamed
"main 30 keys" result on their "Keyboard Layout Project" page. The AKL community's
Layouts Wiki dates it to 2012 and notes that Dickens never named this particular
variant [1][12]. The project page also has layouts for a full standard keyboard
and for the Kinesis Advantage Pro [1]. Dickens themself recommended Colemak to
most people rather than their own layouts [1]. The status is historical: the
optimizer is public, the blog is no longer updated, and the layouts survive
through community ports and analyzers [2][10][12].

## Genesis

- The project began as a reaction to QWERTY being inefficient. It drew heavily
  on the Colemak forum, which Dickens called the most active place for layout
  work at the time [1].
- Their first published optimized layouts (versions numbered up to 3.2 in 2009)
  came from a genetic algorithm. Later they compared it with simulated annealing
  and found annealing many times faster in their tests [6][8].
- "MTGAP 2.0" was written "back in late 2008 or early 2009" and published on 21
  June 2010. They presented it as a revision "designed to be optimal for any
  keyboard" [5]. Its base layer, for a standard keyboard, is:

  ```text
  , f h d k  j c u l .
  o a n t g  m s e r i
  q x b p z  y w ' v ;
  ```

  [5]

- In 2009 they published MTGAP 3.2 from a hand-set cost scheme [6]:

  ```text
  k c f p b  j h u w .
  o s a t d  l n e r i
  q v , g z  ; m y x '
  ```

- In June 2010 they wrote that designers might have been "mistaken all along" to
  treat low finger travel as the main goal. A generated layout gave up some
  distance (for example `o` off the home row) for more inward rolls, fewer
  outward rolls and very low same-finger use [7]. The Layouts Wiki calls this a
  "stunning repudiation" of the beliefs of the time and says MTGAP's metrics
  look more like later AKL optimizers than like its peers [12].
- From 2009 to 2011 they gathered their own typing data with Amphetype. In posts
  about it they looked at which trigram shapes were fastest. Mixed trigrams (two
  keys on one hand, then a switch) were often the fastest, and fully one-handed
  trigrams were often the slowest [8][9].

## Goals and design principles

- The project page lists three goals: find the best layout for their own
  preferences, let others design their own optimized layouts, and continue
  research in the field [1].
- Optimizing a custom layout was the point, not replacing QWERTY. They argued that
  a widely used layout must stay stable and therefore cannot be customized [1].
- The score should be strong rather than constrained. Asked in February 2014
  about forcing E onto a thumb, they answered: "It makes more sense to write a
  strong scoring algorithm than to put constraints on the program" [1].
- Only the central 30 keys were optimized. Outer keys are hard to relearn, and
  choices such as number order are aesthetic, not something a score captures
  [8].
- They accepted that layouts are a matter of personal fit. They expected "each
  person to have a different optimal layout" (comment, June 2014) [1].

## Key decisions and their rationale

- **Vowels on one hand, left; consonants on the right.** This is the result of
  the 2012 run rather than a fixed rule. Earlier versions put the vowels on the
  right (2.0, 3.2) [5][6]. No post explains this choice; the project page's
  comments do not give one either [1].
- **Strong reward for inward rolls, small penalty for outward rolls.** In
  `values.c`, an inward roll scores -40 and an outward roll +5 [4]. This follows
  their Amphetype data: in-rolls were typed at 121 wpm against 110 wpm for
  out-rolls on MTGAP 2.0 [9].
- **Heavy same-finger penalties, graded by finger.** Pinky 150, ring 140, middle
  110, index 90 [4]. In the 3.2 post a commenter argued that Dickens weighted
  same-finger use too heavily. Dickens replied that it is uncomfortable and slow
  [6].
- **Home-row jumps are penalized except on the index.** The home jump costs 100
  and the index-only exception is -90. Moving two rows away adds the
  `doubleJump` cost of 220 [3][4]. Dickens's typing data showed that home jumps on the
  index finger were much faster than other home jumps [9].
- **Ring-finger jump penalty** (40) for pinky and middle-finger sequences that
  pass over the ring finger. The reason given is the ring finger's poor
  dexterity [3][4].
- **Finger-work limits.** They set maximum finger shares of 9.0, 11.5, 22.0, 22.0
  and 18.0 % (pinky to inner index), with a penalty only above these limits. The
  aim was to stop the pinky and ring finger from tiring [3][4].
- **Per-key costs** for the 30-key board, from `values.c`. Lower is better, and
  the home row is free except for the centre column [4]:

  ```text
  40 40 30 40 70   80 40 30 40 40
   0  0  0  0 30   30  0  0  0  0
  70 70 70 50 95   60 40 60 70 70
  ```

  Dickens said they "didn't have any rigorous method" for these efforts. They set
  them by practising different keys (comment, June 2013) [1].

- **Result (2012, "main 30 keys").** As published (shifted row first, then
  unshifted) [1]:

  ```text
  Y P O U J  K D L C W
  I N E A ;  M H T S R
  Q Z < > ?  B F G V X

  y p o u j  k d l c w
  i n e a ,  m h t s r
  q z / . :  b f g v x
  ```

  The shift pairs are as printed on the page. The Layouts Wiki marks the three
  punctuation keys as "absent from the original source" in its own version
  [12][13].

## Tools, corpus and metrics used to design it

- **Optimizer:** `michaeldickens/Typing`, written in C. `fitness.c` holds
  `calcFitness()`. Each digraph is scored, multiplied by its frequency and
  summed. Finger travel distance is computed from single characters [2][3]. The
  search starts from random layouts. Dickens said this lets it "explore the full
  range of possibilities", and that getting the same result again and again
  means it has converged [1].
- **Metric definitions** (`doc/Fitness.md`): distance, finger work, inward and
  outward rolls (adjacent keys in the same row), row change (with "hand smooth"
  and "hand warp" subtypes), home jump (with double-jump and index exceptions),
  ring jump, and moves to the centre or outside columns [3].
- **Weights** (`values.c`, `initCosts`): distance 1, inRoll -40, outRoll 5,
  sameHand 5, sameFinger pinky 150, ring 140, middle 110, index 90, thumb 100,
  rowChangeDown 10, rowChangeUp 15, handWarp 25, handSmooth -5, homeJump 100,
  homeJumpIndex -90, doubleJump 220, ringJump 40, toCenter 30, toOutside 30,
  shiftCost 100, doubleShiftCost 150 [4]. These are the values in the repository
  today. The 2009 scheme behind 3.2 was different (for example in-roll -14,
  same-finger pinky 100) [6].
- **Corpus:** a corpus they collected themself in five categories: prose, casual,
  programming, formal and news. Programming is split into C, Java, Perl and
  Ruby. The final weights are Prose 18, Casual 25, C 4, Java 2, Perl 1, Ruby 1,
  Formal 15, News 20 [11]. The idea of categories came from Arensito [11]. The
  text itself is not published on these pages. Only the resulting frequency
  orders are published, so the corpus is not downloadable as such (unverified
  beyond the pages fetched) [11].
- **Typing data:** Amphetype logs of their own typing on QWERTY and MTGAP 2.0,
  used to check the cost model [1][9].

## Published metrics claims

Values are copied as printed. "Author program" means `michaeldickens/Typing` at
the time of the post. The score scales differ between posts.

| Metric                           | Value       | Tool           | Corpus                          | Source |
| -------------------------------- | ----------- | -------------- | ------------------------------- | ------ |
| 30-key fitness                   | 14239952    | author program | author corpus                   | [1]    |
| 30-key distance                  | 55843       | author program | author corpus                   | [1]    |
| 30-key inward rolls              | 10.49%      | author program | author corpus                   | [1]    |
| 30-key outward rolls             | 2.41%       | author program | author corpus                   | [1]    |
| 30-key same hand                 | 34.47%      | author program | author corpus                   | [1]    |
| 30-key same finger               | 1.40%       | author program | author corpus                   | [1]    |
| 30-key row change                | 12.56%      | author program | author corpus                   | [1]    |
| 30-key home jump                 | 0.99%       | author program | author corpus                   | [1]    |
| 30-key ring jump                 | 3.16%       | author program | author corpus                   | [1]    |
| 30-key to center                 | 2.41%       | author program | author corpus                   | [1]    |
| 30-key hands L/R                 | 50% 49%     | author program | author corpus                   | [1]    |
| Standard-board fitness           | 17333300    | author program | author corpus                   | [1]    |
| Kinesis fitness                  | 51887480    | author program | author corpus                   | [1]    |
| Overall score, MTGAP (2014)      | 1737        | author program | not stated                      | [1]    |
| Same, Colemak / Dvorak           | 2306 / 2472 | author program | not stated                      | [1]    |
| MTGAP 2.0 travel distance        | 68069       | author program | not stated                      | [5]    |
| MTGAP 2.0 rolls                  | 14.48%      | author program | not stated                      | [5]    |
| MTGAP 2.0 same finger            | 0.34%       | author program | not stated                      | [5]    |
| MTGAP 2.0 avg speed (own typing) | 112 wpm     | Amphetype      | own drills                      | [9]    |
| MTGAP (project page) English     | 64.48       | bclnr script   | Practical Cryptography + Norvig | [14]   |
| MTGAP French                     | 69.73       | bclnr script   | Practical Cryptography          | [14]   |
| MTGAP 30-key SFB (diff. key)     | 0.92%       | Layouts Wiki   | Monkeyracer English             | [12]   |
| MTGAP 30-key skipgram SF         | 7.15%       | Layouts Wiki   | Monkeyracer English             | [12]   |

Notes:

- In the 2014 comment Dickens says only the overall score printed correctly
  because of a bug. Lower is better, since Colemak and Dvorak score higher than
  MTGAP [1].
- bclnr's numbers are relative to QWERTY = 100, and lower is better. The bigram
  frequency tables and the script are in the repository [14].
- The Layouts Wiki is a secondary source. Its "Same finger 2.63%" for MTGAP
  counts same-key repeats (1.71%). The 0.92% "different key" row is the usual
  SFB figure [12].

## Known weaknesses and criticisms

- Dickens said the gain over Colemak is small. In October 2012 they called the
  marginal difference "quite small" and recommended Colemak [1].
- The key efforts came from informal trials, not measurement [1].
- Dickens's cost model scores digraphs. They found that trigram shape (two keys on one
  hand, then a switch) mattered, but that their program could not easily model it
  [8].
- Shift was left out of the model because it is hard to model with the other
  keys [1].
- On the 2.0 numbers Dickens themself reports more same-hand use (25.45% vs 21.16%)
  and more row changes than Colemak [5].
- In the 3.2 post, a commenter said Dickens weighted same-finger use too much [6].
- The 2012 layout uses shift pairs that differ from US punctuation, so ports
  need custom work. The Layouts Wiki put its own placeholders for the three
  punctuation keys [1][12][13].

## Relevance to Ergopti

MTGAP shows how far a hand-tuned digraph cost table plus random-restart search
can go. It also shows that the results depend on the corpus weights (prose vs
code vs casual text) and on effort values set by feel. For a French and English
design, two points carry over. First, publish the exact weights and the corpus
mix, as `values.c` does. Second, check rolls and alternation against real typing
data, as Dickens did with Amphetype. Their trigram observation (fast "2+1"
patterns) supports scoring trigrams and not only bigrams.

## Sources

1. The Keyboard Layout Project (Mathematical Multicore) —
   https://mathematicalmulticore.wordpress.com/the-keyboard-layout-project/
   (accessed 2026-12-21)
2. michaeldickens/Typing README — https://github.com/michaeldickens/Typing
   (accessed 2026-12-21)
3. Typing/doc/Fitness.md —
   https://github.com/michaeldickens/Typing/blob/master/doc/Fitness.md (accessed
   2026-12-21)
4. Typing/values.c —
   https://raw.githubusercontent.com/michaeldickens/Typing/master/values.c
   (accessed 2026-12-21)
5. MTGAP's Keyboard Layout 2.0 —
   https://mathematicalmulticore.wordpress.com/2010/06/21/mtgaps-keyboard-layout-2-0/
   (accessed 2026-12-21)
6. New Keyboard Layout Project: Overview —
   https://mathematicalmulticore.wordpress.com/2009/08/19/new-keyboard-layout-project-overview/
   (accessed 2026-12-21)
7. New Keyboard Layout Project: Have We Been Mistaken All Along? —
   https://mathematicalmulticore.wordpress.com/2010/06/24/new-keyboard-layout-project-have-we-been-mistaken-all-along/
   (accessed 2026-12-21)
8. Keyboarding theory category (Mathematical Multicore) —
   https://mathematicalmulticore.wordpress.com/category/keyboards/keyboarding-theory/
   (accessed 2026-12-21)
9. Typing Data: Preliminary Analysis —
   https://mathematicalmulticore.wordpress.com/2011/11/27/typing-data-preliminary-analysis/
   (accessed 2026-12-21)
10. kenranunderscore/mtgap-layout —
    https://github.com/kenranunderscore/mtgap-layout (accessed 2026-12-21)
11. Theory of Letter Frequency (Michael Dickens) —
    https://mdickens.me/typing/theory-of-letter-frequency.html (accessed
    2026-12-21)
12. MTGAP, Layouts Wiki (secondary) —
    https://layouts.wiki/layouts/english/2010s/mtgap/ (accessed 2026-12-21)
13. Layouts Wiki generated Kanata file for MTGAP 30-key —
    https://layouts.wiki/layouts/gen/kanata/mtgap.0.kbd (accessed 2026-12-21)
14. bclnr/kb-layout-evaluation README —
    https://github.com/bclnr/kb-layout-evaluation (accessed 2026-12-21)
