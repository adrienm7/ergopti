<!-- packages/layout/layouts/docs/research/recurva.md -->

# Recurva

## Summary

Recurva is an English 30-key layout by GalileoBlues (Bryson James, per the
Layouts Wiki), who also designed Gallium [1][2]. It is published at
`GalileoBlues/Recurva`, and the Layouts Wiki dates it to 2023 [1][2]. The README
tells its history in months. Work began after Gallium was finished in January
2023, and the step from the "Pycnantha" draft to Recurva came about two months
after July. That puts the release around September 2023, an inference from the
README (unverified) [1]. Its stated aim is narrow: the best possible same-finger
bigram (SFB) and same-finger skipgram (SFS) figures that are still usable, with
roughly equal hand balance [1]. The designer claims a new low for SFS, below
Semimak's [1]. The Layouts Wiki agrees, calling it the lowest SFS "of its time"
and noting the influence of Whorf, Semimak and Pine [2]. The name comes from
_Eucalyptus recurva_, a critically endangered plant found only in a tiny part of
New South Wales [1].

## Genesis

- **Ruthenium.** After Gallium, the designer and Richard Davison, creator of
  Graphite, worked together on a layout with `R` on the pinky and an `LHM`
  column. The designer had pointed out that `HL` beats `RL` when taken alone.
  The result, Ruthenium, "doesn't really accomplish anything significant", but
  it pointed toward Recurva [1].
- **Pine and Halmak.** The designer wanted `RN` as a column, inspired by
  ClemenPine's Pine layout, which has `RN` on the left middle finger. As far as
  the designer knows, the first layout to use `RN` and `LHM` together was Halmak
  [1].
- **March 2023:** experiments combining `RN`/`LHM` with Semimak-style vowels
  produced Tungsten, Argon, Sulfur and Cobalt. They came close to Semimak but
  never beat it [1].
- **July 2023:** "Pycnantha" used Whorf-style vowels. It aimed to cut Whorf's
  scissors and to imitate features the designer liked in Oxey's Sturdy [1].
- **Discovery:** Recurva was found "accidently" by swapping letters in Oxey's
  Layout Playground, a website with live statistics [1].

## Goals and design principles

- Focus only on the "rudimentary statistics" the designer considers most
  important: SFBs, SFS, and roughly equal hand balance [1].
- Choose letters by column composition. The README argues that `R` and `L` are
  hard letters to pair. `L` has the highest same-letter repeat rate (`ll`
  0.713%) and pairs well only with `R`, `H`, `N` and `M`. `R`'s natural partners
  create many SFS, so `R` usually ends up alone on the pinky or in an `RL`
  column [1].
- Use the AKL "Keyboard Layout Doc" as the theory reference. The README points
  readers to it for composition theory [1].

## Key decisions and their rationale

- **`RN` and `LHM` columns instead of `RL` and `HNB`.** Whorf and Semimak use
  `RL` and `HNB` to reach very low SFB and SFS. Recurva takes columns that are
  worse on their own (`rn`+`nr` SFS 0.941% vs `rl`+`lr` 0.546%) but give a
  better whole [1]. Pair statistics quoted in the README (Shai corpus):

  ```text
  SFBs  rl+lr 0.087%   hl+lh 0.017%   nl+ln 0.073%
  SFS   rl+lr 0.377%   hl+lh 0.252%   nl+ln 0.576%
  ```

  [1]

- **`H` as the vowel-hand index letter.** The README calls this "the main
  innovation". It is only possible by turning `RL, HNB` into `RN, LHM`. With
  Semimak-style vowels, period can then share the `H` index column and still
  give fewer SFBs and SFS than Semimak's `DC` index [1].
- **Semimak-style vowels, with `IY` on the pinky.** The README explains that
  Semimak beats Whorf on SFS largely because `IY` works better than `CY`. It
  quantifies this as a 0.165% SFS and 0.177% SFB difference in `Y` interactions.
  Semimak pays for it by putting comma below `E` and apostrophe on the index
  [1].
- **Last step from Pycnantha.** `K` makes unavoidable SFBs with the `H` index,
  and `B` pairs well in a `C` index. Recurva removes `Y` from the `C` index,
  moves `B` into it, and moves `K` into the `T` column [1].
- **Base layer** (README) [1]:

  ```text
  f r d p v  q j u o y
  s n t c b  . h e a i
  z x k g w  m l ; ' ,
  ```

  The Layouts Wiki's generated file has `/` in place of `'` on the right bottom
  row and `'` on the key right of `i` [3].

- **Column-stagger variants** change only lateral stretch bigrams, and no
  installers are provided because such boards are assumed to be programmable
  [1]:

  ```text
  recurva-colstag            recurva-colstag2
  f r d p v  q m u o y       f r d p v  q l u o y
  s n t c b  . h e a i       s n t c b  m h e a i
  z x k g w  j l ; ' ,       z x k g w  j . ; ' ,
  ```

## Tools, corpus and metrics used to design it

- **Corpus:** "All statistics presented here use Shai corpus unless specified"
  [1]. The README does not say where to get it. The `shai-iweb` corpus is the
  default in semilin's genkey, which suggests the same family, though this was
  not verified [4].
- **Tool:** Oxey's Layout Playground, which is where the layout was found [1].
  The statistics use the playground's vocabulary (Sfb, Dsfb, Scissors, Lsbs,
  Inrolls, Outrolls, Onehands, Alternates, Redirects). The README never names
  the tool that produced its tables (unverified) [1].
- **Metrics:** SFB, SFS (labelled "Dsfb" in tables), scissors, lateral stretch
  bigrams, and the trigram classes (rolls, one-hands, alternates, redirects)
  [1].

## Published metrics claims

All rows below are the designer's own, on the Shai corpus, with the tool not
named [1]. The Layouts Wiki rows are secondary [2].

| Metric                     | Value           | Tool         | Corpus              | Source |
| -------------------------- | --------------- | ------------ | ------------------- | ------ |
| Recurva SFB                | 0.767%          | not named    | Shai                | [1]    |
| Recurva SFS ("Dsfb")       | 5.624%          | not named    | Shai                | [1]    |
| Recurva scissors           | 0.641%          | not named    | Shai                | [1]    |
| Recurva LSBs               | 1.540%          | not named    | Shai                | [1]    |
| Recurva inrolls / outrolls | 22.80% / 25.16% | not named    | Shai                | [1]    |
| Recurva total rolls        | 47.96%          | not named    | Shai                | [1]    |
| Recurva onehands           | 2.145%          | not named    | Shai                | [1]    |
| Recurva alternates         | 35.64%          | not named    | Shai                | [1]    |
| Recurva redirects          | 5.393%          | not named    | Shai                | [1]    |
| Semimak JQ SFB / SFS       | 0.798% / 5.688% | not named    | Shai                | [1]    |
| Whorf SFB / SFS            | 0.605% / 6.049% | not named    | Shai                | [1]    |
| Ruthenium SFB / SFS        | 0.916% / 6.596% | not named    | Shai                | [1]    |
| Pycnantha SFB / SFS        | 0.709% / 6.048% | not named    | Shai                | [1]    |
| Recurva SFB, different key | 0.52%           | Layouts Wiki | Monkeyracer English | [2]    |
| Recurva SFS, different key | 3.28%           | Layouts Wiki | Monkeyracer English | [2]    |
| Recurva trigram roll       | 57.52%          | Layouts Wiki | Monkeyracer English | [2]    |
| Recurva Fspeed (Genkey)    | 32.67           | Layouts Wiki | Monkeyracer English | [2]    |

The README also gives full tables for Tungsten, Argon, Sulfur and Cobalt [1].

## Known weaknesses and criticisms

- **Weaker fingers do more.** The designer admits Recurva beats Semimak "on
  almost all fronts except for usage of less domininant fingers" [1].
- **Remaining SFBs** come mostly from `UE`, `OA`, `RN`, `Y,` and the period with
  the `H` keys [1].
- **Outward rolls exceed inward rolls** (25.16% vs 22.80%) [1].
- **Single-corpus claims.** The record claims are measured on Shai. The README
  itself notes that rankings shift on other corpora (Monkeytype 10k and 450k
  lists), and that their real-world relevance "is up for debate" [1].
- **Higher lateral stretch** on the Layouts Wiki's skipgram measures (5.07% vs
  4.35% for Gallium on the same page) [2][5].

## Relevance to Ergopti

Recurva shows column composition as a design method. Instead of placing letters
one by one, the designer picks which letter sets share a finger, using the SFB
and SFS of each pair. For French, the same pair tables can be built from a
French corpus (for example for `qu`, `ou`, `ai`, and accented vowels), and they
would give very different columns. The README's habit of publishing pair-level
numbers and the tables of rejected drafts is a good model for traceable design
decisions.

## Sources

1. GalileoBlues/Recurva README — https://github.com/GalileoBlues/Recurva
   (accessed 2026-12-21)
2. Recurva, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2023/recurva/ (accessed 2026-12-21)
3. Layouts Wiki generated Kanata file for Recurva —
   https://layouts.wiki/layouts/gen/kanata/recurva.0.kbd (accessed 2026-12-21)
4. genkey config.toml —
   https://raw.githubusercontent.com/semilin/genkey/master/config.toml (accessed
   2026-12-21)
5. Gallium, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2023/gallium/ (accessed 2026-12-21)
