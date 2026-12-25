<!-- packages/features/dictionary/docs/word-context.md -->

# Words in context: how it works and what it is worth

One ranking serves the next word, the completion and the correction: how likely
a word is after the one or two before it, minus what the mistakes between it and
the typed letters cost. The rules are in `catalog/languages/context.toml`, the
engine in `src/android/engine/`. Which data may be used, and what other keyboards
do: [phone keyboards](../../../../apps/ergoptia/docs/research/touch-keyboards.md).

## Data

Pairs and triples of words, counted in the sentences of Tatoeba (CC BY 2.0 FR),
in the frozen release of OPUS of 2023-04-12: 555,000 French sentences and
1,778,000 English ones. The words come from the dictionaries of this package, so
a spelling mistake of the corpus is not offered unless a dictionary lists it.

| Language | Words  | File    | Compressed |
| -------- | ------ | ------- | ---------- |
| French   | 20,000 | 0.97 MB | 0.40 MB    |
| English  | 20,000 | 1.76 MB | 0.74 MB    |

The files are not mounted in the desktop applications.

## Measured quality

On 2026-12-25, normal strength, on sentences the data never learned from: one
Tatoeba sentence out of fifty (2,000 per language, committed), then another kind
of text (1,200 sentences of French news; 80 English dialogs of Taskmaster-1).
« Today » is the shared Lua engine on the same words. In per cent, except the
last line.

|                                   | French | French news | English | English dialogs |
| --------------------------------- | ------ | ----------- | ------- | --------------- |
| Next word, first choice right     | 20.6   | 11.1        | 19.7    | 13.6            |
| Next word, among three            | 32.8   | 18.5        | 31.7    | 22.8            |
| Keys saved, one suggestion        | 32.6   | 18.4        | 33.5    | 28.7            |
| Keys saved, one suggestion, today | 13.3   | 13.2        | 11.3    | 11.8            |
| Keys saved, three suggestions     | 41.8   | 26.3        | 43.1    | 37.9            |
| Mistakes repaired                 | 79.1   | 76.8        | 75.6    | 78.0            |
| Mistakes repaired, today          | 56.8   | 58.4        | 50.6    | 53.1            |
| Mistakes turned into another word | 2.0    | 2.4         | 2.4     | 2.0             |
| The same, today                   | 2.2    | 2.3         | 2.1     | 1.8             |
| Accents restored                  | 71.0   | 74.1        |         |                 |
| Accents restored, today           | 70.5   | 73.7        |         |                 |
| Right words changed               | 5      | 33          | 13      | 68              |
| Right words changed, today        | 39     | 232         | 114     | 115             |

How to read it:

- The mistakes are simulated, one per word, half of them a key beside, on AZERTY
  for French and QWERTY for English. The engine knows that keyboard and today's
  engine only knows Ergopti's: real typing will gain less.
- The keys saved assume that every right suggestion is taken, at the price of one
  key. Most of the gain comes from offering earlier and offering the next word:
  under today's own rule (three letters typed, two to gain), the context adds
  almost nothing.
- News holds many names. Prediction is worth less there, and nothing here tells
  how it does in text messages.
- The next letter, for key areas that follow it: the likeliest one is right for
  61.0 % of the letters in French and 58.4 % in English, and the right one is
  among three for 80.1 % and 78.1 %.
- Letters wrong after typing, with simulated touches spread around each key (a
  slip in one French word out of five): 5.1 % with the nearest key alone, 1.5 %
  when the areas follow the next letter, 1.1 % with the correction too. In French
  news: 5.1, 2.2 and 1.9 %. The engine is told the true spread, which a phone does
  not know, and real touches also lean to one side.
- Telling a correction where the finger fell helps little: of the words with a
  simulated slip, 63.0 % are repaired against 62.2 % in French, 77.0 % against
  75.3 % in English.
- A question takes 0.01 to 0.03 ms in the middle, and under 0.25 ms 99 times out
  of 100; loading a language takes about a quarter of a second and 4.3 MB of
  memory. That is a
  server's processor: a phone is to be measured.

`npm run test:word-context` measures the first and third columns again and
refuses a figure worse than the recorded one.
