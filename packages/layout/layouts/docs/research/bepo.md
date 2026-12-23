<!-- packages/layout/layouts/docs/research/bepo.md -->

# Bépo

## Summary

Bépo is a community-designed French keyboard layout built on the method of
August Dvorak, started in 2003 on the Dvorak-fr mailing list and wiki, frozen
as version 1.0 in 2008–2009, revised as version 1.1 for the AFNOR standard,
and published in April 2019 as the normative "BÉPO" annex of NF Z71-300
[1][2][3]. It targets French first, with support for other Latin-alphabet
European languages, Greek and programming, on ISO 105-key boards [3][4]. It
is maintained by the association Ergodis, created on 2 August 2014 [1], and is
still the reference "alternative French layout" against which Optimot, Ergo-L
and Ergopti measure themselves [5][6][7].

## Genesis

- **Predecessors.** Francis Leboutte's Dvorak-fr layout (version 1 dated
  15 May 2002) is the main French Dvorak predecessor [8]. The bépo history
  page records that co-founder Thomas Tempé judged Leboutte's dvorak-fr a very
  good piece of work, while the community went on to design its own layout
  [1]. Claude Marsan's 1991 layout
  is cited by the Ergo-L authors as an even earlier optimised French layout
  (1,400 m vs AZERTY 3,216 m of finger travel per 100,000 keystrokes) [9].
- **Start (2003).** In May/June 2003 Thomas Tempé and Fabien Jobin launched
  the project and a wiki to archive decisions; the dvorak-fr mailing list
  shows its first activity in June 2003 [1]. The brief's "2005 mailing list"
  date could not be confirmed: the history page gives 2003 for the list and
  March 2004 for a relaunch; no 2005 milestone appears [1].
- **Relaunch (2004).** In March 2004 Nicolas Dumoulin and Nicolas Chartier
  restarted the work; Chartier is credited as the main architect of the base
  of the current layout [1].
- **Road to 1.0 (2007–2009).** Version numbering moved to 0.6.x in May 2007
  "in view of a final 1.0"; 0.6.5.1 drivers came out on 20 March 2008, 0.6.6
  on 1 June 2008, and a community vote for 0.6.7 ran from 3 to 13 July 2008
  (topics included the H and X positions) [1]. On 5 August 2008 0.6.7 became
  1.0rc1 and the simplified map was frozen; 1.0rc2 followed on
  26 October 2008 for Windows, macOS, Linux and BSD, and the final 1.0 in
  March 2009 (rc3 was nearly identical to rc2) [1].
- **Version 1.1 (AFNOR revision).** 1.1 is described by the wiki as a "minor
  evolution" of 1.0 made for inclusion in the future French standard, with
  the simplified map kept frozen [2]. The macOS release of 1.1 is labelled
  1.1rc2, and the xkeyboard-config `fr(bepo_afnor)` variant is documented as
  "Version 1.1rc2 ... normalized by the AFNOR NF Z71-300 norm" [10][11].
- **Normalisation.** AFNOR first contacted the community on 6 October 2014;
  the June 2017 public enquiry received more than 3,000 comments, and NF
  Z71-300 was published on 4 April 2019 per the bépo wiki [1], or 2 April 2019
  per AFNOR's press kit [12]. See [azerty-afnor.md](azerty-afnor.md).

## Goals and design principles

The informative annex "Élaboration de la disposition BÉPO" of the 2017 draft
standard (written with the Ergodis community) is the most complete primary
statement of the method [3]. Its steps were:

1. rank key accessibility by "duels": a panel compared keys two by two;
2. build a corpus from Wikipedia articles and personal texts (emails, chat
   logs);
3. compute symbol, bigram and trigram statistics;
4. generate a first layout by algorithm from accessibility, statistics and
   placement rules;
5. correct by hand where rules could not be automated;
6. let the community build drivers and test for several months;
7. iterate on the algorithm or the manual corrections;
8. validate [3].

The placement rules listed in that annex [3], echoed by the bépo presentation
page [4]:

- maximise left/right hand alternation;
- concentrate typing on and around the home row;
- spread the load over all fingers, without overloading the pinkies, which
  already carry Shift, Ctrl and Enter [4];
- every capital is on level 2 of its lowercase letter;
- paired characters `()`, `{}`, `<>`, `«»`, `[]`, `“”` sit on adjacent keys,
  opener on the left;
- basic maths operators are grouped, with a variant (`/` and `÷`) on the same
  key in group 2;
- dead accents are in group 2 (AltGr) on the most mnemonic key, and never on
  AltGr+Shift on the right hand, "to guarantee that they are really usable";
- quality French typography independent of software: « », em dash, ellipsis,
  frequent accented capitals in direct access, and the no-break space on
  Shift+Space, with `; : ! ?` also on Shift;
- all programming characters reachable "without reducing ease of use for
  French (which requires some concessions)" [3].

The presentation page adds that AltGr was preferred over dead keys because it
exists on every keyboard, is pressed by the strong right thumb and adds no
extra keystroke [4].

## Key decisions and their rationale

Base layer of bépo 1.1rc2 (ISO, unshifted), from the bépo wiki and the
xkeyboard-config `bepo_afnor` symbols [2][11]; `^` is the circumflex dead key:

```text
$ " « » ( ) @ + - / * = %
  b é p o è ^ v d l j z w
  a u i e , c t s r n m ç
ê à y x . k ’ q g h f
```

- **Vowels and frequent punctuation on the left home row (`a u i e ,`),
  frequent consonants on the right (`c t s r n`)** → hand alternation, the
  Dvorak principle [3][4]. The home row `auie tsrn` covers about 62% of
  character frequency against 29% for AZERTY's `qsdf jklm` (Aspell French
  dictionary count) [13].
- **`o` and `l` off the home row** although above 5% frequency: the wiki's
  frequency synthesis notes this explicitly [14]. The exact rationale (loss of
  alternation or SFB trade-off) is not stated on the pages fetched;
  unverified.
- **`É` in direct access on the top row (ring finger) and `È`, `À`, `Ê` in
  direct access** → accented letters between 0.5% and 2% get direct keys; `é`
  is 1.807% of the Tempé corpus [14]. The rationale for the exact É key was
  not found on the wiki pages fetched (tried `Présentation`, `Statistiques`,
  `Fréquence_des_caractères`, `Historique`); unverified.
- **Guillemets « » unshifted on the number row next to each other** → rule on
  adjacent pairs and on direct French typography [3][4].
- **Digits on Shift of the number row** → the number row carries frequent
  symbols instead; this matches the AZERTY habit. No explicit rationale was
  found on the fetched pages; unverified. Ergopti's site criticises this
  choice (see Relevance) [7].
- **Only `^` is a direct dead key; 17 dead keys on AltGr, 5 on AltGr+Shift,
  11 more by double press** → access to a large Unicode repertoire by
  composition; variants of a diacritic are reached by pressing its key twice
  [15].
- **AltGr layer for symbols and rare letters** (`œ` on AltGr+o, `æ` on
  AltGr+a, `ù` on AltGr+u) → mnemonic placement on the related letter [11].
- **Version 1.1 changes**: the straight and typographic apostrophes swapped
  (`’` becomes the base character), no-break and narrow no-break spaces
  swapped, `≤ ≥` replaced by `⩽ ⩾`, new dead keys (acute and grave on
  AltGr+é/è, Latin extended on AltGr+s, Greek on AltGr+g), the inscribed
  diacritic split into oblique and horizontal bar keys [2].
- **Rejected alternatives**: positional Ctrl-Z/X/C/V shortcuts were not
  preserved, following Dvorak [6]; English received no specific
  optimisation, and the Ergo-L authors call bépo poorly suited to English
  [19].

## Tools, corpus and metrics used to design it

- **Accessibility grid**: built by pairwise key duels judged by users [3].
- **Corpora**: Wikipedia articles plus personal texts [3]; the wiki's
  frequency page uses the "Thomas Tempé corpus", 1,616,343 characters over 72
  distinct characters, linked from gpl.insa-lyon.fr (download not confirmed)
  [14]; the statistics page also cites a Nicolas Chartier corpus, the Aspell
  French dictionary (629,569 entries), lexique.org lists and a frequency
  table from apprendre-en-ligne.net [13].
- **Tools**: shell (`aspell`, `awk`, `egrep`), Perl one-liners, and a Java
  applet adapted from the Colemak comparator comparing bépo, AZERTY,
  Dvorak-fr and Dvorak-US [13]. ConfigGenerator (Python and Perl) generates
  drivers from layout files; it is not an optimiser [16].
- **Generator algorithm**: the annex says the first layout was "created by
  algorithm" [3], but no page describing that program was found
  (`bepo.fr/wiki/Algorithme` returned 404); unverified.

## Published metrics claims

| Metric                                   | Value                                    | Tool            | Corpus                         | Source  |
| ---------------------------------------- | ---------------------------------------- | --------------- | ------------------------------ | ------- |
| Home-row share, bépo                     | 61.7%                                    | wiki stats      | Tempé corpus                   | [13]    |
| Home-row share, AZERTY                   | 21.9%                                    | wiki stats      | Tempé corpus                   | [13]    |
| Home-row share, bépo                     | 62%                                      | wiki stats      | Nicolas C. corpus              | [13]    |
| Row share home/top/bottom/number, bépo   | 69.03 / 22.17 / 7.35 / 1.45%             | wiki stats      | Nicolas C. corpus              | [13]    |
| Row share home/top/bottom/number, AZERTY | 23.33 / 56.36 / 15.67 / 4.64%            | wiki stats      | Nicolas C. corpus              | [13]    |
| Hand balance right/left (likely bépo)    | 49.55 / 50.45%                           | wiki stats      | Nicolas C. corpus              | [13]    |
| Frequency of `e` / `é`                   | 13.980% / 1.807%                         | wiki stats      | Tempé corpus (1,616,343 chars) | [14]    |
| Home row share (presentation)            | about two thirds vs just over 20% AZERTY | wiki            | unstated                       | [4]     |
| Finger travel vs AZERTY                  | about half                               | wiki            | unstated                       | [4]     |
| SFB (SFU), French                        | 2.55%                                    | Ergo-L analyser | Ergo-L `fr` corpus             | [6][17] |
| SFB (SFU), English                       | 3.01%                                    | Ergo-L analyser | Ergo-L `en` corpus             | [6][17] |
| Left-index load, French                  | above 23%                                | Ergo-L analyser | Ergo-L `fr` corpus             | [6]     |
| Right-pinky load                         | above 11% FR, 13.7% EN                   | Ergo-L analyser | Ergo-L corpora                 | [6]     |

Notes: the two home-row values for the Nicolas C. corpus (62% and 69.03%)
appear on the same wiki page without explanation [13]. The Tempé corpus
link is given but its availability was not checked. The Ergo-L corpora are
downloadable from the Ergo-L repository (`corpus/fr.txt`, `corpus/en.txt`,
Project Gutenberg texts) [17][18]. As a cross-check, Ergopti's own analyser
records bépo at SFB 2.553% on its Don Quichotte French corpus
(`apps/ergoptia/src/_shared/tests/corpus/layout_analysis/library_golden.json`,
corpus `fr_don_quichotte`), matching the published 2.55% to rounding.

## Known weaknesses and criticisms

- **Right pinky overload and outer columns** (Ergo-L authors): `m`, `z`, `w`
  and `ç` sit in the right outer columns, often in lateral extension; the
  right-pinky load is above 11% in French and 13.7% in English; this makes
  bépo almost unusable on six-column ergonomic boards [6].
- **Left index overload**: above 23% of French load and about half of the
  SFBs [6].
- **English**: bigrams such as `wh` are judged unacceptable, mainly due to
  the `w` placement [6][19].
- **Shortcuts**: Ctrl-Z/X/C/V lose their positional grouping [6].
- **AltGr for frequent French characters** (`ù`, `œ`, `æ`, ellipsis) [6].
- **Optimisation basis**: a long-time user on LinuxFr calls the optimisation
  metrics somewhat arbitrary and questions the representativeness of the
  corpus (forum opinion, not a formal evaluation) [20].
- **Digits on Shift** are criticised by Ergopti's author [7].

## Relevance to Ergopti

Bépo shows that a community process (accessibility duels, corpus statistics,
an algorithmic first draft, then votes and hand corrections) can reach
standardisation, and that explicit, written placement rules (pairs adjacent,
capitals on Shift, dead keys never on right-hand AltGr+Shift) survive longer
than any single score. Its known costs, an overloaded right pinky, outer
columns and weak English, are the exact points its successors attacked;
Ergopti started as a bépo user's reaction through Optimot [7].

## Sources

1. Historique — bépo wiki — https://bepo.fr/wiki/Historique (accessed
   2026-12-21)
2. Version 1.1 — bépo wiki — https://bepo.fr/wiki/Version_1.1 (accessed
   2026-12-21)
3. NF Z 71-300 draft for public enquiry (June 2017), annex "Élaboration de la
   disposition BÉPO" — https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf
   (accessed 2026-12-21)
4. Présentation — bépo wiki — https://bepo.fr/wiki/Présentation (accessed
   2026-12-21)
5. Optimot, présentation — https://optimot.fr/presentation.html (accessed
   2026-12-21)
6. Bépo (Ergo-L site) — https://ergol.org/bepo/ (accessed 2026-12-21)
7. Ergopti repository,
   `apps/site/src/web/routes/ergopti/informations/genese_sources.svelte`
   (local file, read 2026-12-21); public page
   https://ergopti.fr/ergopti/informations (accessed 2026-12-21)
8. Dvorak-fr : disposition de clavier ergonomique — https://algo.be/ergo/dvorak-fr.html
   (accessed 2026-12-21)
9. Analyse et optimisation — Ergo-L — https://ergol.org/articles/analyse_et_optimisation/
   (accessed 2026-12-21)
10. Ergopti repository, `packages/layout/layouts/catalog/common/bepo/meta.toml`
    (local file; cites https://cdn.bepo.fr/macosx/fr-dvorak-bepo-macosx-1.1rc2.dmg),
    read 2026-12-21
11. xkeyboard-config `symbols/fr`, variants `bepo` and `bepo_afnor` (local
    copy `/usr/share/X11/xkb/symbols/fr`, Ubuntu xkb-data 2.41), read
    2026-12-21
12. AFNOR, Dossier de presse « Clavier informatique », 2 April 2019 —
    https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf
    (accessed 2026-12-21)
13. Statistiques — bépo wiki — https://bepo.fr/wiki/Statistiques (accessed
    2026-12-21)
14. Fréquence des caractères — bépo wiki — https://bepo.fr/wiki/Fréquence_des_caractères
    (accessed 2026-12-21)
15. Touches mortes — bépo wiki — https://bepo.fr/wiki/Touches_mortes
    (accessed 2026-12-21)
16. ConfigGenerator — bépo wiki — https://bepo.fr/wiki/ConfigGenerator
    (accessed 2026-12-21)
17. Ergo-L, présentation (SFU table) — https://ergol.org/presentation/
    (accessed 2026-12-21)
18. Ergo-L corpus directory — https://github.com/Nuclear-Squid/ergol/tree/main/corpus
    (accessed 2026-12-21)
19. Alternatives — Ergo-L — https://ergol.org/alternatives/ (accessed
    2026-12-21)
20. Optimiser une disposition de clavier, ça consiste en quoi ? — LinuxFr —
    https://linuxfr.org/users/fpolux/liens/optimiser-une-disposition-de-clavier-ca-consiste-en-quoi
    (seen in search results 2026-12-21; summary from search snippet)
