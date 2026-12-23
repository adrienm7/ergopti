<!-- packages/layout/layouts/docs/research/azerty-afnor.md -->

# AZERTY AFNOR (NF Z71-300)

## Summary

NF Z71-300 "Dispositions de clavier bureautique français" is a voluntary
French standard published by AFNOR on 2 April 2019 [1]. It was started at
the end of 2015 on the proposal of the Délégation générale à la langue
française et aux langues de France (DGLFLF) of the Ministry of Culture, and
it defines two layouts with the same character repertoire: an "improved"
AZERTY (Annex A) that keeps the 26 letters and the digits in place, and the
bépo layout (Annex B) [1][2]. The AZERTY annex was designed with an integer
programming optimiser by HCI researchers from Aalto University with Inria,
the Max Planck Institute for Informatics and ETH Zurich [1][2][3]. Adoption is
voluntary, with no certification programme [4]. Linux ships it as
`fr(afnor)` in xkeyboard-config [5].

## Genesis

- **The problem.** France had no keyboard standard, unlike most neighbours;
  key positions varied between operating systems and manufacturers, and the
  Ministry of Culture judged it "almost impossible" to write correct French
  on a keyboard sold in France, citing accented capitals, « », `æ` and `œ`
  [6]. The press kit lists the same gaps plus `Ç`, the no-break space, `Ÿ`
  (L'Haÿ-les-Roses), and characters for regional languages (Occitan accents,
  Catalan middle dot, Polynesian macron, `ñ` in Breton and Basque) [1].
- **Ministry role.** The DGLFLF raised the issue in its 2015 report to
  Parliament and in the publication "Vers une norme française pour les
  claviers informatiques" (14 January 2016), and solicited AFNOR in 2015
  [1][2][6]. The ministry was a partner with AFNOR and the manufacturer
  Cherry, and planned to use the standard in interministerial purchasing
  (about 130,000 workstations renewed per year) [4].
- **Commission.** AFNOR commission CN 35 "Interfaces utilisateur-système",
  chaired by Dr Choukri (ELDA), included Ergodis (two members), Cherry,
  Orange, Inria, UPMC, Université d'Évry, the DGLFLF, the Ministry of Culture
  and the Inspection générale des affaires culturelles [2].
- **Timeline.** First AFNOR contact with the bépo community on
  6 October 2014 [7]; public enquiry in June 2017 with more than 3,000
  comments, a record for AFNOR, which delayed publication until consensus
  [1][4]; publication on 2 April 2019 [1] (the bépo wiki gives 4 April [7]).

## Goals and design principles

The draft's introduction lists five objectives [2]:

1. homogenise French keyboards across manufacturers and operating systems;
2. improve ergonomics for French "in continuity" with existing AZERTY
   layouts, to avoid adoption difficulties;
3. support all characters of the regional languages of France;
4. support all Latin-alphabet languages of Europe, prioritising German,
   Spanish and Portuguese;
5. make Greek letters and mathematical symbols more accessible.

The AZERTY optimiser balanced four weighted criteria: **performance**
(movement time of a special character before or after a fixed letter),
**associations** (similar characters close together, such as `(` and `)`),
**familiarity** (frequent special characters near their old AZERTY place) and
**ergonomics** (penalising wrist adduction and extension, modifiers and
double modifiers) [3].

## Key decisions and their rationale

Final Annex A as implemented in xkeyboard-config `fr(afnor)` (by Cimbali,
"defined in norm NF Z71-300"), levels 1 and 2 [5][8]. `^` and `¨` are dead
keys:

```text
@ à é è ê ( ) ‘ ’ « » ' ^        (level 1)
# 1 2 3 4 5 6 7 8 9 0 " ¨        (Shift)
  a z e r t y u i o p - +
  q s d f g h j k l m / *
< w x c v b n . , : ;
```

Legacy Linux `fr(basic)` AZERTY for comparison (level 1) [5]:

```text
² & é " ' ( - è _ ç à ) =
  a z e r t y u i o p ^ $
  q s d f g h j k l m ù *
< w x c v b n , ; : !
```

- **Keep the 26 letters and the digits in place** → the commission held both
  "a very strong demand to change nothing" and an equally strong demand to
  change everything; it offered two layouts with the same writing
  possibilities for different uses [1]. AFNOR states that 93% of known
  positions are kept [1].
- **Standardise bépo alongside** → bépo serves users who accept relearning for
  ergonomics, without compatibility constraints; it was taken "as is" in a
  version optimised by dead keys (1.1) [1][2][4]. Annex C says the AZERTY
  layout keeps the letter arrangement "associated with risks of
  musculoskeletal disorders", while bépo needs more adaptation effort [2].
- **Only special characters were optimised** → letters and digits are fixed
  slots; the optimiser placed up to 122 special characters (46 in old AZERTY)
  on up to 129 slots (22 plain, 12 Shift, 48 AltGr, 48 AltGr+Shift) [3].
  Because special characters rarely follow each other, the quadratic
  assignment problem was reduced to a mostly linear one around fixed letters
  and space [3].
- **Digits stay on Shift** with accented letters and paired quotes on the
  unshifted number row (`à é è ê`, `‘ ’`, `« »`) [5].
- **Period, comma, colon and semicolon unshifted on the bottom row** → the
  period no longer needs Shift [4][5].
- **`@` moved to the key left of `1`** [5]; `#`, currency symbols and braces
  also moved [1].
- **`ù` moved to AltGr+u, `ç` to AltGr+c** → closer to the base letter
  (association criterion) [5][9].
- **Accented capitals**: `À É È Ê` on AltGr+Shift of their keys, `Ç` on
  AltGr+Shift+c [5]; accented capitals were the most cited problem [1].
- **Dead keys**: circumflex and diaeresis on the key right of `0`/`=`;
  AltGr dead keys for acute, grave, breve, macron, double acute, caron,
  cedilla, ogonek, tilde, stroke, dots above/below and more [5]; three
  "modes": currency (AltGr+F, `¤`), Greek (AltGr+G, `μ`) and European
  characters (AltGr+H) [4][10]. Dead-key chaining is not prescribed for
  Annex A [2].
- **Broken bar `¦` replaced by `|`** [4]; **middle dot** included for Catalan
  and Gascon Occitan, "not guided by" the inclusive-writing debate [1].
- **Manual adjustments after optimisation**: the final layout is not
  necessarily the objective-function minimum; some choices came from
  committee consensus [3].
- **Draft vs final**: the 2017 draft table differs from the final layout (for
  example `&` on the key left of `1`, `ê` before `è`) [3][5]; the final
  details come from the xkeyboard-config implementation, since the paid
  standard itself was not consulted.

## Tools, corpus and metrics used to design it

- **Solver**: integer linear programming with Gurobi, explored interactively
  with the expert committee over scenarios and weightings [3].
- **Corpus**: more than five billion characters in three categories [3]:
  - "Formal" (weight printed as 0.08): French Wikipedia of June 2014
    (4,811 M characters), environmental policy texts (417 M), labour law
    (490 M), EU Official Journal Q&A (2 M), radio transcripts (10 M), and Le
    Monde, Le Monde Diplomatique and Est Républicain articles (162 M);
  - "Popular": anonymised emails (1 M), Twitter (1 M, 75% of URLs removed)
    and Facebook (2 M), 1,000 latest posts of 10 famous accounts each
    (August 2016);
  - "Code" (weight 0.02): C++, Java, Python, JavaScript, HTML and CSS, ten
    GitHub projects of more than 1,000 lines each, comments removed (9 M).
    The printed weights (0.08 and 0.02) do not sum to 1 as stated; this may be
    an extraction or typesetting issue; unverified. Most of the corpus is ELRA
    material and not freely downloadable [3].
- **Movement times**: crowdsourced study of 7,560 slot sequences, more than
  630 CrowdFlower workers and about 270 volunteers, at least three
  participants per sequence; mean of each participant's five best trials,
  normalised by typing speed, outliers above 1,200 ms or below 50 ms removed
  [3].
- **Association weights**: case pair 1; semantic, inclusion and completion
  0.9; usage 0.7; alphabet and grouping 0.6; visual 0.5; phonetic 0.4 [3].
- **Distance**: Manhattan distance plus a modifier-level penalty [3].
- **Ergonomic severity**: integer index 1 to 4 (outer columns 1, top row 1,
  one modifier 1, two modifiers 2), normalised to 0–1 [3].

## Published metrics claims

| Metric                            | Value                          | Tool               | Corpus                | Source  |
| --------------------------------- | ------------------------------ | ------------------ | --------------------- | ------- |
| Known positions kept              | 93%                            | AFNOR statement    | n/a                   | [1]     |
| Characters added                  | nearly 60                      | n/a                | n/a                   | [4][10] |
| Special characters placed / slots | up to 122 / up to 129          | Gurobi ILP         | n/a                   | [3]     |
| Corpus size                       | more than 5 billion characters | n/a                | Formal, Popular, Code | [3]     |
| Movement sequences measured       | 7,560                          | crowdsourced study | n/a                   | [3]     |
| Public enquiry comments           | more than 3,000                | n/a                | n/a                   | [1]     |

No SFB or distance figure for the final layout was published in the sources
read. As letters did not move, letter-only metrics equal legacy AZERTY's:
Ergopti's analyser gives `azerty_afnor` SFB 7.172% and `azerty` 7.151% on
`fr_don_quichotte`
(`apps/ergoptia/src/_shared/tests/corpus/layout_analysis/library_golden.json`).
The Ergo-L analyser gives AZERTY 7.97% SFU in French [11].

## Known weaknesses and criticisms

- **Letters untouched**: by design it keeps an arrangement the standard
  itself links to musculoskeletal risk [2]; SFB stays around 7–8% [11].
- **Compatibility**: LinuxFr commenters ask why it changes characters rather
  than extending them as `fr-oss` does, and argue that breaking compatibility
  needs a clear benefit [12].
- **Programmers**: quotes and `$` need AltGr [12]; the backtick U+0060 is
  absent in favour of the combining grave (commenters) [12].
- **Accented capitals** still need AltGr+Shift; a commenter regrets that
  Shift was not used [5][12].
- **OS support**: the standard is paid; no certification; Cherry had only a
  prototype at publication [4]; combining diacritics and dead-key rules are
  hard to implement on current systems (commenter) [12].
- **Parliament**: a 2018 written question raised the cost of switching
  keyboards (seen in search results only) [13].

## Relevance to Ergopti

The AFNOR AZERTY is the most rigorous published optimisation of special
characters for French: a large corpus, measured movement times and explicit
association weights. Its lesson for Ergopti is that familiarity can be an
explicit, weighted criterion, and that a symbol layer can be optimised
separately from letters. Its open data gaps (paid text, ELRA corpus) also
show why reproducible corpora matter.

## Sources

1. AFNOR, Dossier de presse « Clavier informatique », 2 April 2019 —
   https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf
   (accessed 2026-12-21)
2. NF Z 71-300 draft for public enquiry (June 2017): introduction,
   commission, annexes A–C —
   https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf
   (accessed 2026-12-21)
3. Same document, annex "Élaboration de la disposition AZERTY modernisée"
   and table A.1 —
   https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf
   (accessed 2026-12-21)
4. Claviers « azerty » amélioré et bépo : retour en détail sur la norme
   volontaire de l'AFNOR — Next —
   https://next.ink/article/67118/claviers-azerty-ameliore-et-bepo-retour-en-detail-sur-norme-volontaire-afnor
   (accessed 2026-12-21)
5. xkeyboard-config `symbols/fr`, variants `afnor` and `basic` (local copy
   `/usr/share/X11/xkb/symbols/fr`, Ubuntu xkb-data 2.41), read 2026-12-21
6. Vers une norme française pour les claviers informatiques — Ministère de la
   Culture — https://www.culture.gouv.fr/Thematiques/Langue-francaise-et-langues-de-France/Nos-missions/Innover-dans-le-domaine-des-langues-et-du-numerique/Les-technologies-de-la-langue-et-la-normalisation/Vers-une-norme-francaise-pour-les-claviers-informatiques
   (accessed 2026-12-21)
7. Historique — bépo wiki — https://bepo.fr/wiki/Historique (accessed
   2026-12-21)
8. Ergopti repository,
   `packages/analysis/analyzer/catalog/common/layout_credits.json`, entry
   `azerty_afnor` (local file, read 2026-12-21)
9. Search results summarising press coverage of the `ç`/`ù` moves (Fnac
   L'Éclaireur) —
   https://leclaireur.fnac.com/article/1983-azerty-azerty-ameliore-bepo-le-point-sur-ces-normes-qui-regissent-les-claviers/
   (seen in search results 2026-12-21)
10. Norme AZERTY — https://norme-azerty.fr/ (accessed 2026-12-21)
11. Présentation — Ergo-L — https://ergol.org/presentation/ (accessed
    2026-12-21)
12. La norme française de dispositions de clavier a été publiée — LinuxFr —
    https://linuxfr.org/news/la-norme-francaise-de-dispositions-de-clavier-a-ete-publiee
    (accessed 2026-12-21)
13. Assemblée nationale, written question 6382 (15th legislature) —
    https://questions.assemblee-nationale.fr/dyn/15/questions/QANR5L15QE6382.pdf
    (seen in search results 2026-12-21)
