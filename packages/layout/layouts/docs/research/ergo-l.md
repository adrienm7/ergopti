<!-- packages/layout/layouts/docs/research/ergo-l.md -->

# Ergo-L

## Summary

Ergo-L is a "Colemak-style" layout for French and English typists and
programmers, released as 1.0.0 on 23 May 2024 after more than four years of
work, led by Léo Cazenave (handle Nuclear Squid) with Fabien Cazenave (kazé)
and a community calling itself the Ergonautes [1][2][3][4]. It descends from
Fabien Cazenave's Qwerty-Lafayette (2010), keeps Ctrl-Q/A/S/Z/X/C/V on the
left, puts digits in direct access, reaches every French accent through a
single dead key ★ ("1dk"), and keeps all letters within one key of home
("1DFH") so that it fits boards of 33 to 105 keys [5][6]. Drivers are built
with Kalamine; the layout ships in xkeyboard-config as `fr(ergol)`; the
licence is WTFPL [3][6][7]. Version 1.0.2 is the latest release vendored in
the Ergopti repository [8].

## Genesis

- **Qwerty-Lafayette (2010).** Lafayette was "a simple adaptation of ANSI
  QWERTY to French", not optimised, that introduced a multi-purpose dead key
  and an AltGr layer for programming symbols [9]. Its source file names its
  author as "Fabien Cazenave (:kazé)" and states the 1DFH rule: "all
  diacritics require a single dead key (1dk)" [10]. Its README calls it "a
  compact Qwerty layout for French-speaking users" [11].
- **Tooling (2018 onward).** Kalamine was written to make Lafayette easy to
  customise, then x-keyboard to test layouts without installing them; these
  tools became the base of Ergo-L's tooling [9]. Kalamine is published on
  PyPI by Fabien Cazenave, first release 0.1 on 27 March 2018, latest 0.40 on
  19 April 2026 [12].
- **Ergo-L.** The site says Ergo-L was made by members of the Qwerty-Lafayette
  and bépo projects to fix the flaws of their respective layouts [1]; the FAQ
  says it began as a fork of Qwerty-Lafayette aiming at Colemak/Workman-style
  optimisation [13]. The GitHub repository is a fork of
  `fabi1cazenave/qwerty-lafayette` [3].
- **Versions.** Layout files exist for 0.1, 0.2, 0.4, 0.5 and 0.7.0 LTS [8];
  1.0.0 (23 May 2024) adjusted the symbol layer, moved characters to the
  typography layer to remove SFBs, added Shift-AltGr dead keys for all EU
  languages, and rotated the `,fy` keys to fix comma extensions and `f`/`y`
  scissors [2]. The 1.0.0 announcement thanks 21 named contributors (among
  them Kazé, Lobre, Moussx, TeXitoi, Wismill) [2].
- **Institutions.** The site announced a "loi 1901" association on
  25 June 2025 [1].

## Goals and design principles

From the presentation page [6]:

- **1DFH** ("1u distance from home"): never move a finger more than one key
  from rest; only six columns per hand; letters and programming symbols fit a
  3×10 central block, so no right-pinky lateral extension (which the authors
  call typical of bépo for `m z w ç`).
- **Office compatibility**: Ctrl-QASZXCV stay usable, notably Ctrl-C on the
  left with the right hand on the mouse; `C` is moved for rolls as in Colemak
  and Workman; the authors contrast this with Dvorak, designed before office
  software.
- **Comfort over speed**: limit ulnar deviation, right-pinky load (Enter,
  Backspace) and SFBs [6].
- **French/English balance**: comparable ergonomics in both languages, with
  compromises; the site claims "the first layout truly optimised for French
  and English", while admitting English-only layouts are better at English
  [6].
- **Method**: no single global score; "a layout is as good as its worst
  metric"; iterate on the worst bigram or trigram, improve the analyser to
  measure it, change the layout, test by hand [14][15].

## Key decisions and their rationale

Base layer of Ergo-L 1.0.0 from the upstream `keymaps/fr/ergol.toml`
(`ERGO` geometry; `★` is the 1dk dead key; level 1 shown) [16]:

```text
` 1 2 3 4 5   6 7 8 9 0 / =
  q c o p w   j m d ★ y [ ]
  a s e n f   l r t i u '
< z x - v b   . h g , k
```

- **Eight most frequent French letters `esanitru` on the home row** [6].
- **`E` and `O` stacked on one strong finger** because they rarely follow each
  other [6].
- **Vowels on the pinkies surrounded by rare letters** (`QAZ`, `YUK`) [6].
- **★ on the opposite hand to `E`, `A` and `C`**, the letters most often
  accented in French [6].
- **One dead key instead of direct accents** → keeps the 3×10 block and the
  1DFH rule; ★ + letter gives the grave or altered form (`à è ù ç œ`), ★ +
  left vowel gives the acute (`é`), ★ on inner/upper keys gives circumflexes,
  ★★ is a dead diaeresis, ★ G gives Greek, ★ Space gives `’`, ★ + capital
  gives an accented capital. The stated cost is 2.5% to 4.0% more keystrokes
  for a French text [6].
- **`H` placed for a comfortable `TH`** although rarely needed in French;
  `U` and ★ are frequent in French but not in English [6].
- **Symbols on AltGr in blocks**, close to US QWERTY habits (digits direct,
  `<`/`>` on the ISO key, `-` and `/` swapped, `;`/`:` on Shift), rare
  symbols (`~@#%^`|`) far from home, common sequences alternating or rolling;
AltGr-R/T give `+`/`-` for Vim [6].
- **Rejected alternatives**: Colemak French Touch, tried by the authors, had a
  very low SFU (0.7%) but problems with finger load and the `OUI`
  redirection [14]; distance travelled was rejected as an optimisation target
  [14]; same-hand usage is no longer minimised [14]; direct accented keys
  were rejected to respect 1DFH (implied by [6]; Ergopti's site makes the same
  reading [17]).

## Tools, corpus and metrics used to design it

- **Analyser**: the site's own stats page (`/stats/`), written because
  existing tools ignored dead keys, checked against existing analysers, and
  later integrated into Kalamine [14][18]. It reports finger load, SFU/SKU,
  heatmaps, lateral stretches (LSB), scissors and bad redirections, offers
  ANSI, 60% and 1DFH boards, and three corpora `en`, `fr`, `en+fr` [18].
- **Other analysers discussed**: CarpalX, KLA/KLAnext, SteveP's KLA fork,
  Colemak-DH, and Oxeylyzer, which the authors rate highest [14].
- **Metrics vocabulary** (glossary): SFU = rate of same-finger bigrams of two
  different keys; SKU = same-key bigrams, raised by dead-key use; LSB;
  scissors; redirections, "bad" when the index is not involved; inward rolls
  preferred [19].
- **Corpora**: `corpus/fr.txt` and `corpus/en.txt` in the repository, with a
  merge script and `chardict.py` to regenerate JSON statistics; the README
  jokes that users may "not write like translators of Miguel de Cervantes",
  and the corpus `LICENSE` is the Project Gutenberg licence, so the corpora
  are Gutenberg translations of Don Quixote [3][20]. They are downloadable.
  The generated `fr.json` gives `e` 14.444%, `s` 7.255%, `a` 7.144% [21].
- **Testing**: x-keyboard for in-browser trials, Kalamine `watch` for
  emulation [9][22].

## Published metrics claims

| Metric                                                                       | Value                              | Tool            | Corpus                       | Source |
| ---------------------------------------------------------------------------- | ---------------------------------- | --------------- | ---------------------------- | ------ |
| SFU, French: AZERTY / bépo / Ergo-L / Dvorak / QWERTY                        | 7.97 / 2.55 / 1.22 / 3.31 / 7.16%  | Ergo-L analyser | `fr` (not named on the page) | [6]    |
| SFU, English: AZERTY / bépo / Ergo-L / Dvorak / QWERTY                       | 6.31 / 3.01 / 1.20 / 2.62 / 5.76%  | Ergo-L analyser | `en` (not named on the page) | [6]    |
| SFU: Ergo-L / Qwerty-Flip / QFMLWY / Dvorak / Colemak / Colemak French Touch | 1.2 / 5.7 / 4.6 / 2.7 / 1.6 / 0.7% | Ergo-L analyser | unstated                     | [14]   |
| SFU, Sturdy (English)                                                        | 0.9%                               | Ergo-L analyser | unstated (English)           | [14]   |
| Right-pinky load, Ergo-L                                                     | 6.9%                               | Ergo-L analyser | unstated                     | [23]   |
| Extra keystrokes from ★, French text                                         | 2.5% to 4.0%                       | unstated        | unstated                     | [6]    |
| `e` frequency                                                                | 14.444%                            | `chardict.py`   | `corpus/fr.txt`              | [21]   |

Notes: the stats page computes values in the browser; the static HTML has no
numbers [18]. The presentation table does not say which Ergo-L version it
measures. Ergopti's own analyser gives Ergo-L 1.0.2 an SFB of 0.978% on its
`fr_don_quichotte` corpus and 0.971% on `corpus_nemolivier`, and Ergo-L 0.7
0.972% (`apps/ergoptia/src/_shared/tests/corpus/layout_analysis/library_golden.json`),
lower than the published 1.22%; the gap may come from bigram definitions
(spaces, dead-key strokes) or from the layout version, and was not
investigated. The same file gives bépo 2.553%, matching the published 2.55%.

## Known weaknesses and criticisms

- **Extra keystrokes** for accents (2.5% to 4.0% in French, admitted by the
  authors) [6]; dead keys also raise the same-key rate [19].
- **Not best at English**: the authors concede dedicated English layouts do
  better [6].
- **Ergopti's critique**: 1DFH is obtained "at the price of a dead key", so a
  word with accents takes more strokes [17].
- **Development bugs found only by use**: `if` was uncomfortable in 0.7 and
  needed a three-key permutation proposed by Moussx [14].
- **Platform issues**: dead keys misbehave in some Ubuntu/Wayland
  applications without IBus variables [3].

## Relevance to Ergopti

Ergo-L is the strongest French counter-design to Ergopti: it trades direct
accented letters for 1DFH, compact-board support and positional shortcuts,
and it publishes a downloadable corpus and an open analyser that make its SFU
figures reproducible. Its "worst metric decides" method and its finding that
analysers miss real discomfort (the `if` case) match Ergopti's own warning
that benchmarks are trends only [24].

## Sources

1. Ergo-L home page — https://ergol.org/ (accessed 2026-12-21)
2. Ergo-L 1.0.0 — https://ergol.org/articles/ergol_1_0_0/ (accessed
   2026-12-21)
3. Nuclear-Squid/ergol README — https://github.com/Nuclear-Squid/ergol
   (accessed 2026-12-21); raw copy
   https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/README.md
4. Ergo-L LICENSE ("Copyright © 2024 Léo Cazenave") —
   https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/LICENSE
   (accessed 2026-12-21)
5. Bienvenue — Ergo-L — https://ergol.org/articles/bienvenue/ (accessed
   2026-12-21)
6. Présentation — Ergo-L — https://ergol.org/presentation/ (accessed
   2026-12-21)
7. xkeyboard-config `symbols/fr`, variant `ergol` (local copy
   `/usr/share/X11/xkb/symbols/fr`; credit quoted in reference 8)
8. Ergopti repository,
   `packages/layout/layouts/catalog/common/ergol/meta.toml` and
   `packages/analysis/analyzer/catalog/common/layout_credits.json` (local
   files, read 2026-12-21)
9. Lafayette — Ergo-L — https://ergol.org/lafayette/ (accessed 2026-12-21)
10. Qwerty-Lafayette layout source —
    https://raw.githubusercontent.com/fabi1cazenave/qwerty-lafayette/master/layouts/lafayette.toml
    (accessed 2026-12-21)
11. fabi1cazenave/qwerty-lafayette README —
    https://github.com/fabi1cazenave/qwerty-lafayette (accessed 2026-12-21)
12. Kalamine on PyPI (JSON metadata) — https://pypi.org/pypi/kalamine/json
    (accessed 2026-12-21)
13. FAQ — Ergo-L — https://ergol.org/ressources/faq/ (accessed 2026-12-21)
14. Analyse et optimisation — Ergo-L — https://ergol.org/articles/analyse_et_optimisation/
    (accessed 2026-12-21)
15. Kalamine README — https://github.com/OneDeadKey/kalamine (accessed
    2026-12-21)
16. Ergo-L layout source —
    https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/keymaps/fr/ergol.toml
    (accessed 2026-12-21)
17. Ergopti repository,
    `apps/site/src/web/routes/ergopti/informations/autocritiques.svelte`
    (local file, read 2026-12-21)
18. Ergo-L stats page — https://ergol.org/stats/ (accessed 2026-12-21)
19. Glossaire — Ergo-L — https://ergol.org/ressources/glossaire/ (accessed
    2026-12-21)
20. Ergo-L corpus directory — https://github.com/Nuclear-Squid/ergol/tree/main/corpus
    (accessed 2026-12-21); licence
    https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/corpus/LICENSE
21. Ergo-L French corpus statistics —
    https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/corpus/fr.json
    (accessed 2026-12-21)
22. Kalamine README (`kalamine watch`) — https://github.com/OneDeadKey/kalamine
    (accessed 2026-12-21)
23. Bépo (Ergo-L site) — https://ergol.org/bepo/ (accessed 2026-12-21)
24. Ergopti repository,
    `apps/site/src/web/routes/ergopti/benchmarks/corpus.svelte` (local file,
    read 2026-12-21)
