---
type: post
slug: corpora-decide-layouts
locale: en
title: 'Corpora decide layouts: how the text moves a ranking'
summary: Every layout score is measured on some text, called a corpus. Change the text and the numbers change, sometimes the ranking too. Many published layout figures name no corpus, or one nobody can download. Ergopti Lab ships its corpora with their licenses and shows one ranking on several of them.
description: Why the text a layout is measured on changes its scores, which published corpora can be downloaded, and one ranking measured on four corpora.
related_terms:
  - corpus
  - n-gram
  - character-frequency
  - layout-analyser
  - same-finger-bigram
  - weighted-score
related:
  - post:how-ergopti-scores-a-layout
  - post:how-we-measure-sfb
  - post:reading-a-layout-readme-critically
  - article:typing-metrics-explained
keywords:
  - keyboard layout corpus
  - which corpus for keyboard layout analysis
  - why do layout analyzers disagree
  - monkeyracer corpus
  - french corpus keyboard layout
pages:
  - lab-compare
  - ergopti-benchmarks
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: '## 16. Corpora decide layouts'
sources:
  - title: La question du corpus (Ergopti benchmarks)
    url: https://ergopti.fr/ergopti/benchmarks
    publisher: Ergopti
    accessed: 2026-12-21
  - title: Layout analysis engine (Built-in corpora, blendNgrams)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Built-in corpora list (corpora.json)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/catalog/common/corpora.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Gallium README
    url: https://raw.githubusercontent.com/GalileoBlues/Gallium/main/README.md
    publisher: GalileoBlues/Gallium
    accessed: 2026-12-21
  - title: Recurva README
    url: https://raw.githubusercontent.com/GalileoBlues/Recurva/main/README.md
    publisher: GalileoBlues/Recurva
    accessed: 2026-12-21
  - title: Reflection on Semimak, 3 months later
    url: https://www.semilin.dev/blog/reflection-on-semimak
    publisher: semi (semilin)
    accessed: 2026-12-21
  - title: genkey config.toml
    url: https://raw.githubusercontent.com/semilin/genkey/master/config.toml
    publisher: semilin/genkey
    accessed: 2026-12-21
  - title: Keyboard Genetics README
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/README.md
    publisher: Nikolay Nemshilov (kaievns/keyboard-genetics)
    accessed: 2026-12-21
  - title: The Workman Keyboard Layout Philosophy
    url: https://workmanlayout.org/
    publisher: OJ Bucao
    accessed: 2026-12-21
  - title: FrequencyWords README
    url: https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/README.md
    publisher: Hermit Dave
    accessed: 2026-12-21
  - title: Tatoeba downloads
    url: https://tatoeba.org/en/downloads
    publisher: Tatoeba
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A layout's score is never just about the layout. It is about the layout typing
a particular text, called a [corpus](term:corpus). A novel, a set of news
articles, film subtitles and chat messages all use letters differently. So the
same layout gets different numbers on each, and two close layouts can swap
places. This post looks at which texts sit behind published figures, and at
one ranking measured on four corpora.

## Why the text matters so much

An analyzer does not watch you type. It counts letters, pairs and triples in a
text, the [n-grams](term:n-gram), and then asks how a layout would type them.
The post on [how we measure SFB](post:how-we-measure-sfb) shows the steps.

So anything that changes the counts changes the result. Ergopti's own
benchmarks page gives three French examples. A corpus with lots of dialogue
has many "je". A more formal one has more `z`, because of the polite "vous"
forms. A corpus about trains has more `w`, because of "wagon". Its conclusion
is the right one: treat benchmark results as general trends. A layout that is
better by a small margin on one corpus is not better by that margin in
general.

## The corpora behind published numbers

Layout authors publish many figures. Far fewer say which text they used, and
fewer still let you download it. A short tour, from the layouts' own pages:

| Layout or tool | Corpus named                                     | Can you get it?                            |
| -------------- | ------------------------------------------------ | ------------------------------------------ |
| Colemak        | none on its statistics pages                     | no                                         |
| Halmak         | "a series of articles from various online media" | no: the author could not share them        |
| Workman        | Project Gutenberg books, such as _Don Quixote_   | yes, but the exact editions are not pinned |
| genkey         | `shai-iweb`, its configured default              | ships with the tool                        |
| Recurva        | "Shai corpus"                                    | the README does not say where              |
| Gallium        | Monkeytype word lists, for its own caveat        | Monkeytype's lists, not a pinned file      |

The research behind this post found the same pattern in most of the layouts
it surveyed. A published number can only be reproduced with the same tool, the
same version, the same corpus file and the same fingering. The
[README reading checklist](post:reading-a-layout-readme-critically) turns that
into four questions.

## Rare words and contractions: two designers' warnings

Two AKL designers wrote down what their corpus hid.

**Gallium and rare words.** Its README says Gallium "does particularly poorly at
much more complex words such as Monkeytype's 450k wordlist setting but still
does fine at 10k and below". The reason is same-finger pairs: `HY`, `PY`, `PH`
and `PF` "occur much more commonly in that wordlist". In other words, a list of
the 10,000 most common words and a list of 450,000 words reward different
layouts. If you write technical or specialized text, the long list may be
closer to your reality.

**Recurva and other corpora.** In Recurva's README, the same designer notes
that the `IY` pair Semimak uses does even better on "other corpora" such as
Monkeytype's 10k and 450k lists, and adds, fairly: "relevance to real-world
application is up for debate".

**Semimak and contractions.** Three months after release, semilin wrote that
words like "you're", "you'll" and "I'll" were "abyssmal" on Semimak, "because
they include bad SFBs on the left ring finger". That led to Semimak JQ, about
two months after the original. The reflection does not blame the corpus, but
the lesson for French is clear: contractions such as `l'`, `d'` and `qu'` are
everywhere in French, and the apostrophe has to be in the counts.

## What Ergopti Lab ships

The [Comparer in Ergopti Lab](page:lab-compare) runs on built-in corpora whose
license, source and attribution are recorded in a register. The build refuses a
text with no register entry. The families include:

- **Encyclopedia and news:** a million sentences each of Wikipedia and of news,
  from the Leipzig Corpora Collection, in French, English and other languages.
- **Books:** public-domain novels from Project Gutenberg and French Wikisource,
  each rebuilt from a file pinned by its hash.
- **Spoken language:** subtitle word frequencies from the FrequencyWords
  project, built from OpenSubtitles.
- **Everyday sentences:** every sentence of Tatoeba's exports.
- **Word lists:** Google Books 1-grams and Peter Norvig's English word counts.
- **Chat and code:** written dialogs, French text messages, and JavaScript,
  Python and Rust files.

One detail matters for comparisons. A word list is counted word by word, so its
pairs stay inside words. A text is counted as running text, so its pairs also
cross from one word to the next. The page says so under the corpus picker.

You can also **blend** up to three corpora with your own weights. Each part is
scaled to its share of a million characters, whatever its size, so a short
chat corpus is not drowned by a long novel. The idea comes from the Layouts
Wiki playground's corpus blends.

## One ranking on four corpora

Here are five French-capable layouts measured on four French corpora by our
analyzer, with its default settings on an ISO board. The value is the **mark**,
an index where QWERTY reads 100 on every corpus, so higher is better. The post
on [how Ergopti scores a layout](post:how-ergopti-scores-a-layout) explains it.

| Layout  | Wikipedia                                      | News                                      | Subtitles (words)                                 | Tatoeba sentences                             |
| ------- | ---------------------------------------------- | ----------------------------------------- | ------------------------------------------------- | --------------------------------------------- |
| AZERTY  | {{data:analysis.azerty.mark.fr_wikipedia_1m}}  | {{data:analysis.azerty.mark.fr_news_1m}}  | {{data:analysis.azerty.mark.fr_subtitles_words}}  | {{data:analysis.azerty.mark.fr_tatoeba_all}}  |
| BÉPO    | {{data:analysis.bepo.mark.fr_wikipedia_1m}}    | {{data:analysis.bepo.mark.fr_news_1m}}    | {{data:analysis.bepo.mark.fr_subtitles_words}}    | {{data:analysis.bepo.mark.fr_tatoeba_all}}    |
| Optimot | {{data:analysis.optimot.mark.fr_wikipedia_1m}} | {{data:analysis.optimot.mark.fr_news_1m}} | {{data:analysis.optimot.mark.fr_subtitles_words}} | {{data:analysis.optimot.mark.fr_tatoeba_all}} |
| Ergo-L  | {{data:analysis.ergol.mark.fr_wikipedia_1m}}   | {{data:analysis.ergol.mark.fr_news_1m}}   | {{data:analysis.ergol.mark.fr_subtitles_words}}   | {{data:analysis.ergol.mark.fr_tatoeba_all}}   |
| Ergopti | {{data:analysis.ergopti.mark.fr_wikipedia_1m}} | {{data:analysis.ergopti.mark.fr_news_1m}} | {{data:analysis.ergopti.mark.fr_subtitles_words}} | {{data:analysis.ergopti.mark.fr_tatoeba_all}} |

And the same for five English layouts on the English versions of those
corpora:

| Layout     | Wikipedia                                         | News                                         | Subtitles (words)                                    | Tatoeba sentences                                |
| ---------- | ------------------------------------------------- | -------------------------------------------- | ---------------------------------------------------- | ------------------------------------------------ |
| QWERTY     | {{data:analysis.qwerty.mark.en_wikipedia_1m}}     | {{data:analysis.qwerty.mark.en_news_1m}}     | {{data:analysis.qwerty.mark.en_subtitles_words}}     | {{data:analysis.qwerty.mark.en_tatoeba_all}}     |
| Dvorak     | {{data:analysis.dvorak.mark.en_wikipedia_1m}}     | {{data:analysis.dvorak.mark.en_news_1m}}     | {{data:analysis.dvorak.mark.en_subtitles_words}}     | {{data:analysis.dvorak.mark.en_tatoeba_all}}     |
| Colemak    | {{data:analysis.colemak.mark.en_wikipedia_1m}}    | {{data:analysis.colemak.mark.en_news_1m}}    | {{data:analysis.colemak.mark.en_subtitles_words}}    | {{data:analysis.colemak.mark.en_tatoeba_all}}    |
| Colemak-DH | {{data:analysis.colemak_dh.mark.en_wikipedia_1m}} | {{data:analysis.colemak_dh.mark.en_news_1m}} | {{data:analysis.colemak_dh.mark.en_subtitles_words}} | {{data:analysis.colemak_dh.mark.en_tatoeba_all}} |
| Workman    | {{data:analysis.workman.mark.en_wikipedia_1m}}    | {{data:analysis.workman.mark.en_news_1m}}    | {{data:analysis.workman.mark.en_subtitles_words}}    | {{data:analysis.workman.mark.en_tatoeba_all}}    |

How to read these tables:

1. **Read down a column** to rank the layouts on one kind of text.
2. **Read across a row** to see how much one layout depends on the text. The
   QWERTY row is always 100 by design.
3. **Watch the order, not only the values.** When two layouts swap places from
   one column to the next, the corpus alone made that difference.
4. **Remember the word-list caveat.** The subtitles column counts pairs inside
   words only, so it is not running text.

These marks are ours. They are not comparable with another analyzer's figures,
even on a corpus with the same name, because tools divide by different totals
and model different keys.

## What to take away

- No score exists without a corpus. A figure that does not name its text cannot
  be checked.
- Pick a corpus that looks like what you type: prose, chat, code, or a blend.
- Small gaps between good layouts often depend on the text more than on the
  layout.
- Rare words and contractions can hide a layout's weak spots, as Gallium and
  Semimak's designers found.

The [Ergopti benchmarks](page:ergopti-benchmarks) page shows how Ergopti
compares on the built-in corpora, with the same caveats.
