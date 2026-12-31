<!-- packages/features/dictionary/docs/next-word-model.md -->

# The next word: counts and a small model

What the bar offers before the first letter of a word comes from the counts of
`context.txt`: the pairs and triples of words of the sentences the data learn
from. More counts barely help, so a small model of the next word is learned
beside them. This page holds the study that chose it and how to make it again.

## The study

French, on the sentences kept aside (never learned), each word of them asked
for before its first letter: the first suggestion, and the three of the bar.

| What                                                   | First  | In three |
| ------------------------------------------------------ | ------ | -------- |
| The engine today (`Measure`)                           | 21.0 % | 33.9 %   |
| The same with 60 % more counts (2.0 MB of words)       | 21.1 % | 34.2 %   |
| English with 60 % more counts                          | +0.4   | +0.4     |
| Counts of the same sentences, as `train-next-word.py`  | 22.1 % | 35.6 %   |
| The model alone, 20 minutes of training                | 18.8 % | 30.7 %   |
| The model alone, 75 minutes of training                | 19.5 % | 31.1 %   |
| The counts and the model mixed half and half (75 min.) | 23.7 % | 37.3 %   |

The model alone is worse than the counts; mixed with them it adds 1.6 points
to the first word and 1.7 to the three of the bar, about four times what more
counts gave. A third of the model or two thirds did slightly worse.

The model: the 25,000 words of `context.txt`, 64 numbers each, shared with the
output; one recurrent layer (GRU) of 192. That is 1.8 million weights, 1.8 MB in
8 bits. A word costs about 1.8 million multiplications, nearly all for the
likelihood of every word of the vocabulary: 0.5 ms on one core of the build
machine (99 %: 0.8 ms). A slow phone is perhaps 5 to 10 times slower, once per
word and outside the key press; not measured on a phone yet. Its memory is the
mapped file and about 100 KB; its energy, a few microjoules a word.

## The languages

`train-next-word.py` measures each language on its own sentences kept aside, as
for French above: the counts alone, then the counts and the model mixed half and
half. `next_word.json` beside each `context.txt` holds these figures, and
`npm run test:next-word-models` refuses a model that finds no more words than the
counts, or that numbers other words than its `context.txt`. Trained on
2026-12-30 on 4 cores of a server, 20,000 steps, about 75 minutes each; French on
2026-12-31, longer for the cores it shared:

| Language   | Words asked | First, counts → mixed | In three, counts → mixed | Size    | A word, median / 99 % |
| ---------- | ----------- | --------------------- | ------------------------ | ------- | --------------------- |
| German     | 13,712      | 15.7 → 18.6 %         | 29.7 → 33.5 %            | 1.97 MB | 0.97 / 1.55 ms        |
| English    | 13,914      | 19.3 → 20.4 %         | 33.5 → 35.7 %            | 1.61 MB | 0.79 / 1.31 ms        |
| Spanish    | 12,805      | 17.7 → 19.1 %         | 30.2 → 31.7 %            | 1.61 MB | 0.96 / 1.77 ms        |
| Italian    | 10,708      | 21.7 → 23.0 %         | 37.9 → 38.8 %            | 1.61 MB | 0.90 / 1.34 ms        |
| Portuguese | 14,337      | 19.3 → 20.7 %         | 34.1 → 35.7 %            | 1.61 MB | 0.99 / 1.48 ms        |
| Dutch      | 12,556      | 17.8 → 21.3 %         | 29.4 → 33.6 %            | 1.61 MB | 0.81 / 1.29 ms        |
| French     | 14,329      | 21.4 → 24.4 %         | 35.8 → 39.4 %            | 1.97 MB | 1.14 / 1.57 ms        |

The model alone finds the first word as often as the mixed one in German (18.9 %)
and English (19.8 %), but fewer words in three. In Dutch it finds more than the
mixed one (21.5 % and 34.7 %). In Spanish, Italian and Portuguese it finds fewer
than the counts (16.8 % and 29.6 %, 19.6 % and 34.6 %, 18.8 % and 32.1 %), and
only mixed with them more. German and Dutch gain most, from the weakest counts.

Each release publishes a language's model beside its words, as
`<stem>-next-word-<code>.bin` (`tools/lib/published-words.cjs`), and
`word_downloads.json` gives its size and SHA-256 under `next_word`. No app
carries one, and neither does the npm package of the dictionary (`files` of its
`package.json`): a computer downloads the model of a language it writes in.

## The maintainer's choices

- A download of its own for each language, offered with the words of the
  language and on at first, which the user may remove. The 2 MB of the words
  stay their limit; the model has its own size, recorded in `next_word.json`.
- Trained for each of the seven languages, again the same way.
- Its inference goes into the shared core with the word engine.
- The coarse words of `never_suggested.txt` stay out of the counts, so they are
  never offered as the next word; they are offered while typed and corrected
  like any other word, and an application hides them on demand
  (`WordEngine.setCoarse`). Rebuilt with them, about forty figures moved by 0.1
  to 0.3 points, most of them down, and the right words changed rose.

## Make it again

```bash
npm run word-context:build -- --inputs <downloads> --learned <folder>
python3 tools/build/train-next-word.py --language fr --learned <folder>
```

The first writes the sentences the counts learn from, with what each counts
for, and those kept aside (`<language>.aside.txt`). The second learns from the
first and measures on the second, then writes beside `context.txt`:

- `next_word.bin`: « ENW1 », the SHA-256 of the words of `context.txt` it
  numbers, one a line and the marks left out, so that its other sections can be
  built again without the model; then the number of words, the sizes 64 and 192,
  the version 3 and the hash of the same words (each byte added to 257 times
  the hash, modulo 4,294,967,291), that a reader computes without SHA-256, four
  bytes each; the embeddings, the two matrices of the recurrent layer and
  the projection, each row a float scale and then bytes from -127 to 127; last
  the biases as floats. The first three words are a word no list has, the start
  of a sentence and what cuts it, as in `Context.java`.
- `next_word.json`: its steps, size, SHA-256, the pin and the hash of its words,
  and the figures of the model, of the counts and of both mixed.

A fixed seed, a fixed number of steps and of threads, and deterministic
operations give the same file on the same machine; another processor may round
otherwise.

## Reading it

`common/engine/words/data/next_word.lua` reads a model in the Lua of the computers, 5.4
and LuaJIT alike. The hash is there for it: no Lua common to both computes a
SHA-256, and the hash is exact in a double, so in Java and Swift too. It is the
hash of the words as `context.txt` writes them, « Dieu » and « PR » with their
capitals: a vocabulary that keeps its words in lower case hashes their written
forms, or every model of real words is refused. A model
is refused whole, with a line that says why, and the words then rank by the
counts alone:

| The model                                          | The line                                                   |
| -------------------------------------------------- | ---------------------------------------------------------- |
| Not one                                            | not a next-word model                                      |
| Of format 1 or 2                                   | a next-word model of format 1, this version reads format 3 |
| Cut short, too long, or for one word more or fewer | a next-word model cut short or of other sizes              |
| For other words, or the same in another order      | a next-word model of other words than this language's      |
| A weight that is no number                         | a damaged next-word model                                  |

It weighs again only the words the counts rank first (`next_word.candidates`
of `context.toml`), each taking the share of the model (`next_word.mixed`) and
that of the counts, both over the candidates. A word the model does not number
keeps the share of the counts. Measured on the sentences kept aside, 50
candidates keep the whole gain in every language, and more than the whole in
German, English and Dutch:

|            | Counts        | Mixed over every word | Mixed over 50 | Over 200      |
| ---------- | ------------- | --------------------- | ------------- | ------------- |
| French     | 21.4 / 35.8 % | 24.3 / 39.3 %         | 24.1 / 40.1 % | 24.2 / 40.0 % |
| English    | 19.3 / 33.5 % | 20.4 / 35.7 %         | 22.4 / 36.4 % | 22.4 / 36.5 % |
| German     | 15.7 / 29.7 % | 18.5 / 33.5 %         | 20.8 / 33.4 % | 21.0 / 33.6 % |
| Spanish    | 17.7 / 30.2 % | 19.1 / 31.7 %         | 19.0 / 31.6 % | 19.1 / 31.8 % |
| Italian    | 21.7 / 37.9 % | 23.0 / 38.9 %         | 22.9 / 38.9 % | 22.8 / 39.0 % |
| Portuguese | 19.3 / 34.1 % | 20.8 / 35.7 %         | 20.6 / 35.6 % | 20.7 / 35.6 % |
| Dutch      | 17.8 / 29.4 % | 21.3 / 33.5 %         | 21.4 / 37.0 % | 21.3 / 37.2 % |

The first word right, then the right word among three, of the 8-bit model as
shipped. Almost all the time is one step of the recurrent layer, once for each
word of the sentence, kept; weighing the candidates costs little. In German on
a server, quiet, a step and 50 candidates took 2.17 ms (2.80 ms for 99 % of
them) in Lua 5.4, 1.72 ms (2.43) in LuaJIT interpreted and 0.23 ms (0.63)
compiled; a language held 6.2 MB in Lua 5.4 and 4.4 MB in LuaJIT, the
embeddings read from the file as they are needed.

On macOS and Linux the word engine completes a word and corrects it, and has
no bar of next words: the model weighs again the completions of a word from
the words before it. The step runs on a turn of its own once a word is typed
(`word_owner.lua`), never on the key, and a completion is weighed only once the
step of its sentence is done; the weighing alone is far under the 2 ms of a
word with two mistakes. The Linux driver keeps `next_word.lua` compiled: only
the modules under `dictionary.engine.words` run interpreted. The setting
`hotstrings.dictionary.next_word` lists the languages whose model is kept, on
at first on both, and the menu says each one's size before it is downloaded.
Windows has none yet: its resident word host reads text files only, and its
menu says so.

Every reader replays `tests/common/unit/next_word_vectors.json`, written by
`tools/build/write-next-word-cases.py`: a small model in hexadecimal, the order
of the words after a few sentences and their shares, which torch computed from
the same 8-bit weights in double precision, and each model to refuse with its
line.
