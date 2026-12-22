<!-- packages/layout/layouts/docs/research/focal.md -->

# Focal

## Summary

Focal is an English 30-key layout published on 13 July 2024 by the GitHub user
Keyhabit, in the repository `Keyhabit/Focal-keyboard-layout` [1][2]. The brief
for this research guessed the designer was Smudge or semi. That is not correct.
The repository, the commit author and the Layouts Wiki all name Keyhabit [1][2]
[4]. Smudge is the designer of Nerps, an ancestor of Gallium [7]. All nine
commits are dated 13 July 2024 [2]. The README describes Focal as "a
high-performing alternative to Gallium, Sturdy and other custom keyboard
layouts" [1]. The README is almost all images: the layout, an analyzer
screenshot and three comparison spreadsheets. The text adds only two short notes
[1]. In the spreadsheets the working title was "HNM--Y'FCW", after its index and
middle columns [3]. No installers are in the repository. A community pull
request (March 2025, still open) adds images, a Windows KLC file, a keybr file
and a ZSA Oryx template [5]. The Layouts Wiki provides Kanata and macOS files
[4].

## Genesis

- The README places Focal directly against Gallium and Sturdy. The two
  comparison sheets set "HNM--Y'FCW" against "Gallium (adjusted)" and against
  "Sturdy" [1][3].
- In its overall sheet ("ULC - Ultimate Layout Comparison") the Gallium entry is
  labelled "Gallium-icomma" [3]. This points to a Gallium variant with comma
  placed differently, but the designer gives no further detail (unverified).
- No design write-up, blog post or forum thread by the designer was found. The
  designer's GitHub profile lists no other layout work. Web searches for a
  Reddit or Discord announcement found nothing that could be fetched
  (unverified) [8].

## Goals and design principles

The designer's goals can only be read from the spreadsheet weights, which add up
to 100 [3]:

| Category                                                                               | Weight |
| -------------------------------------------------------------------------------------- | ------ |
| SFB                                                                                    | 25%    |
| DSFB (same-finger skipgrams)                                                           | 10%    |
| Pinkies off home                                                                       | 20%    |
| Rolls in                                                                               | 10%    |
| Rolls : redirects ratio                                                                | 20%    |
| Scissoring                                                                             | 15%    |
| LSB, centre-column frequency, redirects total, bad redirects, rolls total, alternation | 0%     |

So the design favours low SFBs, little pinky movement off the home row, a high
ratio of rolls to redirects, inward rolls and few scissors. Same-finger
skipgrams get less weight, and lateral stretch and centre-column use are not
scored at all [3].

## Key decisions and their rationale

- **Base layer** (designer's image; the Layouts Wiki matches it) [3][4]:

  ```text
  v l h g k  q f o u j
  s r n t b  y c a e i
  z x m d p  ' w . ; ,
  ```

  The full image adds thumb keys: `=`, `/` and space on the left, and two
  Shift-type keys and `-` on the right [3].

- **`Y`, `C`, `F`, `W` and `'` on the vowel-hand index columns.** The README
  admits the resulting `FY`, `CY` and `WY` SFBs and says they "are easy to
  alt-finger" [1].
- **`H` on the left middle finger (`H N M` column), `T` and `D` on the index.**
  The README suggests boosting inward rolls in software or firmware: either swap
  the `TH`/`HT` bigrams, or add an `HG` or `MD` combo that outputs `TH` [1]. No
  reason is given for the remaining placements.
- **Scissor avoidance.** Scissoring has a 15% weight, and Focal's full-scissor
  bigram figure (0.09) is the lowest in the comparison, against 0.31 for Gallium
  and 0.34 for Sturdy [3].

## Tools, corpus and metrics used to design it

- **Analyzer:** the full-layout screenshot shows Oxey's Layout Playground style
  output, with language set to "English" [3]. The comparison sheets mark most
  rows "[source: Oxey's]" and the scissor rows "[source: Keysolve]" [3].
- **Corpus:** the playground's "English" setting. The underlying corpus is not
  named (unverified) [3].
- **Scoring:** a hand-built spreadsheet. Each metric is turned into a percentage
  score and combined with the weights above into "SCORE" [3].

## Published metrics claims

All values are from the designer's images, read by eye. The images use a decimal
comma, converted here to a point [3].

| Metric                                  | Value                 | Tool              | Corpus              | Source |
| --------------------------------------- | --------------------- | ----------------- | ------------------- | ------ |
| SFB                                     | 0.801%                | Oxey's playground | "English"           | [3]    |
| DSFB                                    | 7.337%                | Oxey's playground | "English"           | [3]    |
| LSB                                     | 1.516%                | Oxey's playground | "English"           | [3]    |
| Inrolls / outrolls                      | 23.364% / 22.316%     | Oxey's playground | "English"           | [3]    |
| Total rolls                             | 45.680%               | Oxey's playground | "English"           | [3]    |
| Onehands                                | 1.492%                | Oxey's playground | "English"           | [3]    |
| Total alternates                        | 40.022%               | Oxey's playground | "English"           | [3]    |
| Redirects / bad redirects               | 4.283% / 0.236%       | Oxey's playground | "English"           | [3]    |
| Total redirects                         | 4.519%                | Oxey's playground | "English"           | [3]    |
| Hands L / R                             | 50.60% / 49.05%       | Oxey's playground | "English"           | [3]    |
| Home keys usage                         | 57.77%                | Oxey's playground | "English"           | [3]    |
| Pinkies off home                        | 2.36                  | Oxey's (sheet)    | "English"           | [3]    |
| Full-scissor bigram / skipgram          | 0.09 / 0.57           | Keysolve          | not named           | [3]    |
| ULC score, Focal                        | 51.82                 | designer sheet    | as above            | [3]    |
| ULC score, Sturdy / Gallium-icomma      | 50.01 / 48.11         | designer sheet    | as above            | [3]    |
| ULC score, Colemak-DH / Dvorak / QWERTY | 37.40 / 36.10 / 22.11 | designer sheet    | as above            | [3]    |
| SFB, different key                      | 0.36%                 | Layouts Wiki      | Monkeyracer English | [4]    |
| SFS, different key                      | 4.62%                 | Layouts Wiki      | Monkeyracer English | [4]    |
| Fspeed (Genkey)                         | 41.65                 | Layouts Wiki      | Monkeyracer English | [4]    |

Finger usage from the screenshot, fingers 0-3 then 9-6 (pinky to index): left
7.53%, 10.35%, 13.79%, 18.93%; right 8.27%, 14.67%, 16.62%, 9.49% [3].

## Known weaknesses and criticisms

- **Same-finger skipgrams.** The designer's own sheet shows a higher DSFB than
  Gallium (7.337 vs 6.379, -13%) and Sturdy (7.337 vs 6.214, -15%). It is still
  lower than Colemak-DH (8.877) in the same sheet [3].
- **Admitted SFBs** `FY`, `CY` and `WY` on the vowel index, which need
  alt-fingering [1].
- **Self-chosen weights.** The ranking comes from a spreadsheet whose weights
  the designer set. LSB and alternation are weighted 0% [3]. semilin warned that
  a layout built for some metrics will always win on those metrics [6].
- **Row-stagger suitability unanswered.** An open issue (July 2025) asks whether
  Focal suits row-staggered ANSI boards. It had no answer about the layout [9].
- **Thin documentation:** no text rationale, and no installers in the main
  repository [1][5].

## Relevance to Ergopti

Focal is a good example of a "scorecard" design. The designer compares
candidates in a spreadsheet with explicit weights per category, which makes the
trade-offs visible (for example, trading SFS for fewer scissors and a better
roll-to-redirect ratio). An Ergopti analysis could publish such a weight table
next to its scores, so readers can see which metrics were deliberately ignored.
The README's firmware idea (a combo or bigram reversal for `TH`) is a reminder
that a magic or combo key can fix one frequent bigram without moving letters.

## Sources

1. Keyhabit/Focal-keyboard-layout README —
   https://github.com/Keyhabit/Focal-keyboard-layout (accessed 2026-12-21)
2. Focal commit history —
   https://github.com/Keyhabit/Focal-keyboard-layout/commits/main (accessed
   2026-12-21)
3. Focal README images (layout, analyzer screenshot, comparison sheets), as
   copied into the pull-request fork —
   https://raw.githubusercontent.com/Roang-zero1/Focal-keyboard-layout/main/images/Focal-full.jpg,
   https://raw.githubusercontent.com/Roang-zero1/Focal-keyboard-layout/main/images/Focal-compact.jpg,
   https://raw.githubusercontent.com/Roang-zero1/Focal-keyboard-layout/main/images/HNM-ZYFCW-comparison-xlsx--Excel-13072024-220440.jpg,
   https://raw.githubusercontent.com/Roang-zero1/Focal-keyboard-layout/main/images/HNM-ZYFCW-comparison-xlsx--Excel-13072024-220436.jpg,
   https://raw.githubusercontent.com/Roang-zero1/Focal-keyboard-layout/main/images/ULC-Ultimate-Layout-Comparison-xlsx--Excel-13072024-223126.jpg
   (accessed 2026-12-21)
4. Focal, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2024/focal/ (accessed 2026-12-21)
5. Pull request #3 "Add resources" —
   https://github.com/Keyhabit/Focal-keyboard-layout/pull/3 (accessed
   2026-12-21)
6. semi, "200 WPM - Final Reflection on Semimak" —
   https://www.semilin.dev/blog/final-reflection-on-semimak (accessed
   2026-12-21)
7. GalileoBlues/Gallium README — https://github.com/GalileoBlues/Gallium
   (accessed 2026-12-21)
8. Keyhabit GitHub profile — https://github.com/Keyhabit (accessed 2026-12-21)
9. Issue #5 "Suitablity for staggered keyboards?" —
   https://github.com/Keyhabit/Focal-keyboard-layout/issues/5 (accessed
   2026-12-21)
