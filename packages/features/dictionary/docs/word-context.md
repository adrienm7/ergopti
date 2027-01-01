<!-- packages/features/dictionary/docs/word-context.md -->

# Words in context: how it works and what it is worth

One ranking serves the next word, the completion and the correction: how likely
a word is after the one or two before it, minus what the mistakes between it and
the typed letters cost. The rules are in `catalog/languages/context.toml`, the
engine in `src/android/engine/`. Which data may be used, and what other keyboards
do: [phone keyboards](../../../../apps/ergoptia/docs/research/touch-keyboards.md).
The next word also has a small model of its own: [the next word](next-word-model.md).

## Data

Pairs and triples of words, counted in frozen releases of free texts. In French,
where it was measured to help phone messages, speech is added to what is written:

| Text                                         | License      | French                         | English             | Counts |
| -------------------------------------------- | ------------ | ------------------------------ | ------------------- | ------ |
| Tatoeba of 2023-04-12 (OPUS)                 | CC BY 2.0 FR | 555,000 sentences              | 1,778,000 sentences | 4 / 1  |
| Global Voices of 2018 (OPUS)                 | CC BY 3.0    | 467,000 sentences              | brought nothing     | 1      |
| SUMM-RE and ACSYNT, transcripts, from Claire | CC BY-SA 4.0 | 980,000 words of talk          |                     | 4      |
| 88milSMS, its 1,000 most frequent words      | CC BY 4.0    | half of how frequent a word is |                     |        |

- A short Tatoeba sentence in the first or the second person, a greeting or an
  answer counts one and a half times: it reads like a message.
- Hesitations, unfinished words and what a transcript says twice in a row are
  taken out.
- Messages leave accents out, so a word that only accents tell from another (« a »,
  « à ») does not take its frequency from 88milSMS. Only the word counts of that
  corpus are here: its server refuses our connections, so its pairs are missing.
- The words come from the dictionaries of this package, so a spelling mistake of
  the texts is not offered unless a dictionary lists it. What people write on
  purpose in messages (« mdr », « tkt », « lol ») is in `typed_as_is.txt`, chosen by
  hand: known, so never corrected.

| Language | Words  | File    | Compressed | Memory |
| -------- | ------ | ------- | ---------- | ------ |
| French   | 25,000 | 2.55 MB | 1.02 MB    | 8.0 MB |
| English  | 20,000 | 1.88 MB | 0.79 MB    | 4.1 MB |

The files are not mounted in the desktop applications. Neither are the `words.txt` of the languages below. The
Android app holds no language: each is a file of 1.1 to 1.8 MB beside the APK in its release, which comes by itself
once its language is chosen. The app weighs 1.3 MB; with the seven languages it would weigh 12.

## Measured quality

On 2026-12-26, normal strength, on sentences the data never learned from: one
Tatoeba sentence out of fifty (2,000 per language, committed), then another kind
of text (1,200 sentences of French news of 2023; 80 English dialogs of
Taskmaster-1). « Today » is the shared Lua engine on the same words. In percent,
except the last two lines.

|                                   | French | French talk | French news | English | English dialogs |
| --------------------------------- | ------ | ----------- | ----------- | ------- | --------------- |
| Next word, first choice right     | 21.0   | 17.8        | 13.5        | 19.9    | 14.1            |
| Next word, among three            | 33.9   | 29.5        | 22.5        | 31.8    | 22.9            |
| Keys saved, one suggestion        | 33.3   | 32.5        | 22.4        | 34.0    | 29.1            |
| Keys saved, one suggestion, today | 13.3   | 11.0        | 13.2        | 11.3    | 11.8            |
| Keys saved, three suggestions     | 42.7   | 42.5        | 30.5        | 43.4    | 38.2            |
| Mistakes repaired                 | 80.0   | 79.2        | 80.0        | 76.8    | 79.8            |
| Mistakes repaired, today          | 56.7   | 54.0        | 58.3        | 50.5    | 53.1            |
| Mistakes turned into another word | 1.8    | 1.6         | 1.6         | 1.9     | 1.5             |
| The same, today                   | 2.2    | 1.8         | 2.2         | 2.1     | 1.8             |
| Accents restored                  | 71.0   | 70.4        | 74.8        |         |                 |
| Accents restored, today           | 70.1   | 70.4        | 73.2        |         |                 |
| Right words changed               | 4      | 18          | 27          | 9       | 60              |
| Right words changed, today        | 25     | 174         | 219         | 113     | 114             |

How to read it:

- The mistakes are simulated, one per word, half of them a key beside, on AZERTY
  for French and QWERTY for English. The engine knows that keyboard and today's
  engine only knows Ergopti's: real typing will gain less.
- The keys saved assume that every right suggestion is taken, at the price of one
  key. Most of the gain comes from offering earlier and offering the next word:
  under today's own rule (three letters typed, two to gain), the context adds
  almost nothing.
- News holds many names, so prediction is worth less there. Talk is the nearest free
  text to messages: learning from talk too brought the next word among three
  from 27.2 to 29.5 % there and the keys saved from 30.4 to 32.5 %, and cost news half
  a point of keys saved. Nothing here is measured on real messages.
- The next letter, for key areas that follow it: the likeliest one is right for
  61.6 % of the letters in French and 58.5 % in English, and the right one is
  among three for 80.4 % and 78.1 %.
- Letters wrong after typing, with simulated touches spread around each key (a
  slip in one French word out of five): 5.1 % with the nearest key alone, 1.5 %
  when the areas follow the next letter, 1.1 % with the correction too. In French
  news: 5.1, 1.9 and 1.5 %. The engine is told the true spread, which a phone does
  not know, and real touches also lean to one side.
- Telling a correction where the finger fell helps little: one or two more slips
  repaired out of a hundred.
- A question takes 0.01 to 0.08 ms in the middle, and under 0.5 ms 99 times out of
  100; loading a language takes about a quarter of a second. That is a
  server's processor: a phone is to be measured.
- On the computers, a word of six letters or more with two mistakes, typed before the next word,
  took 3.5 to 5.6 ms on average in Lua 5.4 and takes 0.5 to 0.8 ms; 99 times out of 100 it took
  6 to 11 ms and takes 1.2 to 2.2 ms (server's processor, the seven languages, collector of the
  macOS driver running; the ranges are languages and runs). A language takes 20 % longer to load
  and 1.5 MB more.
- `npm run bench:word-two-mistakes` times a word of five letters or more with two mistakes, a
  thousand drawn in each language, the same at every run, five times each in new interpreters.
  On 2026-12-30, on 4 cores of an Intel Xeon at 2.1 GHz under Linux, Lua 5.4.6 paced as the macOS
  driver paces it took 0.86 ms in the middle and 2.27 ms 99 times out of 100 (1.42 ms in English,
  1.90 in German, 2.04 to 2.09 in Portuguese, Italian and French, 2.52 in Spanish, 2.68 in Dutch).
  LuaJIT 2.1 took 1.05 and 3.48 ms with its compiler: a trace made for one word is seldom taken
  by the next. The Linux driver has it interpret the engine's modules alone
  (`dictionary/engine/word_interpreted.lua`), and the bench runs LuaJIT so: on 2026-12-31, 0.61
  and 1.91 ms (1.36 ms in German to 2.39 in Portuguese and 2.61 in Dutch), Lua 5.4 0.86 and
  2.25 ms. A real Mac is to be measured.
- Lua frees its memory while it allocates. Left alone in the Windows word engine,
  that made one question in several hundred last 10 to 30 ms. No memory is freed
  during a question any more: the driver asks « rest » once it has the answer, and one
  step of the collector is made then, 0.3 ms in the middle and 7.5 ms at most. Over
  8,000 questions in each of seven languages, 99.9 % of the answers take 1.3 to 1.8 ms
  at most (8.5 to 13.5 before), the longest 2.7 ms (36 before), and the memory peaks at
  34 to 45 MB (55 to 66 before).
- macOS and Linux do no such thing, because it would gain nothing. The macOS driver
  already spreads its collections (`collector_pacing.lua`): 1.7 ms 99.9 % of the time
  and 4.4 ms at most, measured with its settings. On Linux 99.9 % of the questions take
  2 to 3 ms with or without a step after each; one question of 14 to 18 ms comes once
  in the life of the process, not once per collection, and a step after each question
  does not always avoid it.

`npm run test:word-context` measures the first, second and fourth columns again and
refuses a figure worse than the recorded one.

## The kinds of words around

Pairs of words cannot say that a participle follows « j’ai » or a plural « les »: most pairs were
never seen. `tools/lib/word-grammar.cjs` learns it from the same texts and puts it in two sections of
`context.txt`:

- `@classes`: the class of each word, 128 in all. The 60 most frequent words are the tools of the
  grammar and have one each; the others share theirs with the words used like them.
- `@grammar`: how much a class three, two or one word before, or one after, speaks for each class. The
  tables are learned by telling each word of the texts from those a hand writes in its place.

It is 57 to 74 KB compressed per language, whole numbers only: four reads for each word compared. A file without
these sections is refused. The shares of each witness are in `[shares]` of `context.toml`: between two
forms of one word the grammar counts most, since a rare form that was never seen before the next word
proves nothing (« vous parlez allemand »).

The kinds of words also choose which end of a word to offer, but at the start of a sentence, which says too
little: « das Ha » offers « Haus » first. They brought nothing to the next word. Keys saved, in percent,
before and with them:

|                   | French      | French talk | English     | German      | Spanish     | Italian     | Portuguese  | Dutch       |
| ----------------- | ----------- | ----------- | ----------- | ----------- | ----------- | ----------- | ----------- | ----------- |
| One suggestion    | 33.3 → 38.9 | 32.5 → 36.6 | 34.0 → 37.4 | 29.5 → 33.4 | 27.7 → 32.7 | 35.7 → 39.5 | 31.6 → 36.3 | 31.6 → 34.4 |
| Three suggestions | 42.7 → 49.2 | 42.5 → 47.5 | 43.4 → 47.9 | 39.7 → 43.9 | 37.5 → 43.4 | 45.6 → 50.0 | 41.4 → 46.8 | 41.3 → 44.8 |

Tried and left out: 256 or 512 classes (one or two more words repaired out of a hundred, for three to
ten times the size), classes learned with the tables, positions further away, and tables of two
classes together, which brought nothing on sentences kept aside.

A language in the download, words included, compressed: French 1.75 MB, English 1.22 MB, German 1.96 MB, Spanish 1.98 MB, Italian 1.85 MB, Portuguese 1.70 MB, Dutch 1.96 MB.

## Each kind of mistake

`MeasureMistakes` makes each mistake alone, with touches that fall around the keys, on the sentences
kept aside. In percent, repaired once the next word or the end of the sentence is known, by the
engine of 2026-12-26 then by this one. The thresholds were chosen on other sentences, never learned
from either; some were then made stricter to keep the right words of these.

A finger may also miss a letter for the sign beside it: « ;e suis » is « Je suis »
where « ; » shares its key with « , », beside « j ». `WordEngine.mend` is asked
about all that stands since the last space when a sign or a digit is among its
letters. It only tries the letters of the keys around that sign, and weighs the word
against the sign itself, typed on purpose without its space (« fin,il »). Two signs
or more (an address, a time, a version) are never touched. `MeasureSigns` measures
it on Ergopti, AZERTY and QWERTY, with their digits, and holds what it must leave
alone (`signs.txt`).

|                               | French      | French talk | English    | German      | Spanish     | Italian    | Portuguese  | Dutch       |
| ----------------------------- | ----------- | ----------- | ---------- | ----------- | ----------- | ---------- | ----------- | ----------- |
| A letter left out             | 82 → 89     | 78 → 88     | 82 → 92    | 79 → 88     | 80 → 86     | 86 → 91    | 83 → 89     | 82 → 88     |
| A letter twice                | 99 → 99     | 99 → 99     | 98 → 100   | 99 → 100    | 99 → 100    | 99 → 100   | 99 → 100    | 99 → 99     |
| A letter three times          | 100 → 100   | 100 → 100   | 100 → 100  | 100 → 100   | 100 → 100   | 100 → 100  | 100 → 100   | 100 → 100   |
| Two letters swapped           | 95 → 97     | 95 → 98     | 96 → 98    | 95 → 97     | 93 → 95     | 96 → 97    | 95 → 96     | 95 → 97     |
| The key beside                | 93 → 95     | 96 → 97     | 95 → 98    | 96 → 97     | 92 → 94     | 96 → 97    | 95 → 96     | 95 → 96     |
| The key beside too            | 96 → 97     | 98 → 98     | 98 → 98    | 97 → 98     | 95 → 96     | 98 → 98    | 96 → 97     | 97 → 98     |
| Accents left out              | 79 → 88     | 77 → 87     |            | 83 → 86     | 70 → 77     | 78 → 85    | 86 → 91     |             |
| Apostrophe left out           | 80 → 92     | 84 → 97     | 67 → 98    |             |             | 65 → 92    |             |             |
| No space                      | 82 → 85     | 88 → 90     | 65 → 72    | 76 → 79     | 75 → 80     | 83 → 86    | 83 → 86     | 70 → 73     |
| A space too many              | 0 → 92      | 0 → 94      | 1 → 95     | 0 → 94      | 1 → 94      | 1 → 96     | 1 → 94      | 1 → 93      |
| Two mistakes                  | 48 → 61     | 46 → 62     | 51 → 61    | 44 → 54     | 45 → 57     | 53 → 63    | 49 → 60     | 47 → 55     |
| Words that sound alike        | 38 → 62     | 42 → 66     | 13 → 48    | 3 → 25      | 8 → 25      | 8 → 48     | 11 → 49     | 11 → 34     |
| Another word written          | 37 → 66     | 30 → 58     | 26 → 60    | 15 → 20     | 21 → 21     | 27 → 51    | 17 → 42     | 22 → 29     |
| A word of two letters         | 95 → 96     | 92 → 94     | 86 → 87    | 91 → 94     | 96 → 97     | 94 → 99    | 91 → 95     | 85 → 89     |
| Written as it is heard        | 20 → 92     | 20 → 95     | 51 → 94    | 65 → 87     | 56 → 90     | 83 → 95    | 62 → 94     | 55 → 90     |
| Right words changed, of 1,000 | 3.02 → 1.83 | 2.15 → 2.02 | 0.62 → 0.4 | 0.87 → 0.47 | 0.58 → 0.44 | 0.7 → 0.35 | 1.56 → 1.42 | 0.93 → 0.54 |

Two kinds are asked where a language names its persons and its endings in
`confused_words.txt`: the verb in the form of another person (« tu mangent »), and an
ending of the wrong gender or number after a verb that tells it (« elle est parti »).
Measured on 2026-12-30 on the same sentences, before the rules below and with them, once
the next word is known:

|                                        | French      | French talk | English   |
| -------------------------------------- | ----------- | ----------- | --------- |
| The form of another person             | 64 → 83     | 68 → 80     | 58 → 59   |
| The gender or the number of the ending | 32 → 50     | 41 → 63     |           |
| Right words changed, of 1,000          | 1.83 → 1.69 | 2.02 → 1.98 | 0.4 → 0.4 |

- The rules of grammar are lines of a language in `context.toml`: the persons and both
  moods of the verbs (« il faut que tu fasses »), « nous » and « vous » where a clause
  opens, a noun read as its pronoun (« la voiture va »), what a subject and its verb tell
  of a participle (« elle est partie »), and the plural after a noun (« des voitures
  rouges »).
- « les » and « l’ » tell no gender, so `noun_genders` does: endings (« -tion » is feminine),
  the frequent nouns they miss, those they would get wrong, and those of both genders. « les
  filles sont parti » is « parties ». It takes 5 KB, 0.1 % of the French download.
- A language may list `agreed_forms`: endings written as `silent_endings`, but looked for only
  where a word before calls for them (`agreed_by`, `bound_by`). « una bueno » can become
  « una buena » and « entrevistada » is no mistake elsewhere. The section below measures them.
- What the rules find right is left alone, however seldom it is written: « il faut que je
  voie », « les photos que j’ai prises ».
- The last word is judged again when an earlier one changed: « les voiture son rouge. » is
  « les voitures sont rouges. ». The computers wait for the space or the line after a dot,
  which may go on with a site or a file.
- The word at the cursor offers its accents, then its other forms (`other_endings`, the
  conjugation), then the words a mistake away.
- The mistakes the sentences hold themselves (`written_wrong.txt`) are not counted as right words.
- Before the next word is known, two mistakes are repaired for 39 % of the French words
  (20 before) and words that exist are hardly touched.
- A word written as it is heard (« restorant », « farmacie ») is looked for with the other ways to write its
  sounds (`sounds` of each language in `context.toml`). The sounds measured are another list, but by the same
  hand: real spelling mistakes are to be measured.
- « A space too many » needs a question of its own (`join`), which the keyboard has to ask.
- Nobody can tell some of the words that sound alike apart (« je suis arrivé », « arrivée »): 100 % is
  out of reach.
- A correction takes under a millisecond 99 times out of 100 on a server's processor, two mistakes
  included; a phone is to be measured.

## Agreement in the other languages

The same lines of `context.toml` hold the rules of English, German, Spanish, Italian, Portuguese and Dutch; no rule
stands in the code. They were tuned on some sentences the data never learned from and measured on others on
2026-12-30: one form of a word is typed for another, and the next word is known. The forms come from tables, so
this says what the rules reach, not how often people make such a slip. In percent, before and with the rules:

|                                          | Tried  | Repaired    | Made another wrong word |
| ---------------------------------------- | ------ | ----------- | ----------------------- |
| Spanish, person of the verb              | 1,611  | 0.9 → 60.4  | 0.3 → 1.2               |
| Spanish, number after an article         | 22,494 | 58.8 → 72.3 | 0.1 → 0.0               |
| Portuguese, person of the verb           | 3,720  | 13.0 → 68.8 | 1.6 → 2.2               |
| Portuguese, number after an article      | 4,438  | 65.8 → 74.4 | 0.3 → 0.2               |
| Portuguese, verb after « vou », « pode » | 533    | 20.8 → 71.9 | 8.1 → 6.9               |
| Italian, person of the verb              | 3,277  | 2.3 → 83.6  | 0.5 → 0.4               |
| Italian, gender and number of the noun   | 10,355 | 34.4 → 48.6 | 0.7 → 1.6               |
| English, verb after « doesn’t », « can » | 7,344  | 42.0 → 88.9 | 0.3 → 0.2               |
| German, person of the verb               | 4,294  | 16.9 → 78.2 | 0.5 → 0.7               |
| German, adjective after an article       | 3,413  | 13.5 → 38.1 | 0.4 → 0.5               |
| Dutch, person of the verb                | 1,008  | 11.7 → 45.5 | 0.8 → 0.9               |
| Dutch, plural after a number             | 857    | 6.9 → 7.5   | 0.7 → 0.7               |
| Dutch, participle in « d » or « t »      | 104    | 79.8 → 85.6 | 0.0 → 1.0               |

The right words of the same sentences that change:

|         | Spanish   | Portuguese | Italian   | English   | German    | Dutch  |
| ------- | --------- | ---------- | --------- | --------- | --------- | ------ |
| Read    | 208,889   | 48,961     | 71,826    | 333,437   | 57,396    | 12,460 |
| Changed | 425 → 432 | 173 → 174  | 138 → 138 | 903 → 904 | 114 → 112 | 5 → 5  |

Most of the Spanish ones are mistakes of the texts (« nuestras diferencia »). The person of the verb, drawn from the
short lists of `confused_words.txt` on the sentences kept in this repository, is repaired 0.8 → 75.4 % in Spanish,
4.2 → 73.9 in Italian, 24.3 → 72.4 in Portuguese, 14.0 → 61.6 in German (« sie » and « ihr » included) and
22.4 → 77.9 in Dutch: `test:word-context` holds these floors. German « ihr » is a person of its own since
2026-12-30, in the present, and but after a preposition (« mit ihr reden ») or its past forms (« möchtet ihr »): it
raised 53.7 % to 61.6 % here and 50.9 % to 58.4 % of 2,582 aside, with fewer other wrong words (2.0 → 1.4 %,
1.4 → 0.8 %), right words unchanged once its forms of the verbs a participle comes before were listed (« falls ihr
mich brauchen solltet »). In the past, « ihr könnte » may be « könnt » with an « e » too many as well as « könntet ».

German « die » and « ein » and Dutch « de » ask the noun after them since 2026-12-31: « die schönen Frau » is « die
schöne Frau », « ein schönes Abend » is « ein schöner Abend », « in de ziekenhuis » is « in het ziekenhuis ». The gender
comes from lists of nouns (`word-nouns.cjs`): german-nouns, compiled from the German Wiktionary, and the English
Wiktionary as kaikki.org extracts it, both CC BY-SA 4.0, credited in `NOTICE.txt`. The first comes from a branch that
moves and the second is replaced each week, so the build reads our copy of them, kept unchanged in a release of this
repository with its origin and its license: before a release, `npm run word-context:refresh-inputs -- --into <folder> --day <YYYY-MM-DD>`
copies every such origin again, pins the copies that changed in `context_sources.json` and prints the command that
publishes them. A wrong agreement is worse than
none, so a form has a class only where every reading of it agrees: a noun of two genders (« Teil »), a form that is a
plural too (« Lehrer » after « die »), a word the source lists as another part of speech (« werk ») or that the texts
write in lower case (« essen ») has none, and neither has a noun the vocabulary lacks. An adjective is a word of all
four endings (« die haben Zeit » stays), and « die » after a comma or a noun starts a relative clause. On the 12,824
German and 3,360 Dutch sentences kept aside, with the next word known, the ending of an adjective after an article is
repaired 16.0 → 23.3 % of 845 (other wrong words 3.4 → 3.4 %; 20.4 → 28.9 % of the 142 kept in this repository), « het » or « de » typed for the other 0 → 9.8 % of
1,291 (0.0 → 0.0 %), and the right words that change stay 0.82 in 1000 of 77,607 and 0.61 of 18,161. « het » stays: it
is a pronoun as often as an article. The nouns weigh 48.7 kB in German `context.txt` (26.5 kB compressed, 12,258
classes for 10,775 words) and 7.1 kB in Dutch (3.9 kB, 1,783 words).

Rules tried and left out, since they changed right sentences:

- Spanish and Portuguese: the gender after an article that is a pronoun too (« la », « los », « o », « a »), and
  Portuguese « dois » and « três ». « você são » may be « vocês são ».
- Italian « lo », « la », « le » and « gli » anywhere: « se le racconto ».
- German « sie », « es » and « man »: several forms are right after them. « ich kauft » may be « kaufe » or
  « kaufte ». « der » and « das » anywhere: they are pronouns too.
- Dutch « zij », « ze », « u » and « het », and an adjective after « de » or « het » (« de automatisch gemaakte lijst »).
  « het » for « de » before a noun of « de » changed 2 % of the right ones of the texts (« het » is a pronoun too), and
  the ending of an adjective after « een » 5 % (« een groot artiest », adjectives in « -en » that never change).
- English numbers, « this », « one », « both » and « few »: « a three-day event ».

German « der » and « das » tell the ending of the adjective after them where they can only be articles: at the start
of a sentence and after a preposition (« mit der kleiner Katze » is « kleinen », « Das neuer Auto » is « neue »).
Measured on 2026-12-30 with the endings « e en er es em » typed one for the other after « der », « die », « das » and
« ein » (`confused_words.txt`), once the next word is known:

|                                     | Tried | Repaired    | Made another wrong word | Right words changed, of 1,000 |
| ----------------------------------- | ----- | ----------- | ----------------------- | ----------------------------- |
| Sentences kept in this repository   | 142   | 11.3 → 20.4 | 1.4 → 2.1               | 0.47 → 0.47                   |
| Sentences kept aside from the build | 845   | 7.7 → 16.0  | 0.7 → 3.4               | 0.82 → 0.82                   |

« die » and « ein » in the same places repaired 33.1 % here, but made other mistakes wrong: the noun tells
« die politischen Zwerge » from « die politische Partei », and « ein » goes before an adverb (« ein rein zufälliges »,
« ein verrückt gewordener »). Anywhere, the four repaired 52 % but changed about five right words more in 77,607; after
« ist », « hat » or « gibt », « der », « die » and « das » changed some too.

Italian « lo », « la », « le » and « gli » tell it at the start of a sentence, after « con », « per », « tra » and
« fra », which never join them, and after « è », « sono », « era », « erano », « ha », « hanno », « abbiamo », « avete »
and « ho » (« con gli amico » is « amici », « Le ragazza sono » is « ragazze »). With « o a i e » typed one for the
other after them: repaired 22.5 → 26.0 % on the 204 of the sentences kept here, 26.0 → 31.8 % on the 1,168 kept aside,
right words unchanged but one in 76,719, « Le parola di », a mistake of the text. « la » lets « o e a » end its noun
(« la mano », « la notte »), so most of these stay as they were typed.

Known to be wrong: German « von dem verstehe » becomes « verstehen ».

Spanish « más que » and « menos que » come before no subject (« nadie más que tú puede » stays): measured on
2026-12-30, the person of a verb is repaired as before, 75.4 % of 126 here and 73.5 % of 456 aside, and one right word
fewer is changed in the 46,143 kept aside (1.00 → 0.98 in 1,000).

A verb typed without its accent takes the person of its own line: « yo esta aquí » is « estoy » and « eu esta aqui »
« estou », where the endings of « estar » made « esto », a word but no form of it. Only when the endings read the
typed word as a verb and give no form a verb's own line holds, and only an accent left out: « wir ware » stays
« waren », « ich wüssten » keeps its « ü ». Measured on 2026-12-30, the sentences hold almost none: Spanish is
unchanged, here and aside, and Portuguese repairs one verb fewer of the 1,573 aside (72.1 → 72.0 %), « ajudar você
estas tarde », whose « esta » the endings had found by chance.

## German

**Words**: the inflected forms of UniMorph (CC BY-SA 3.0, from the English
Wiktionary) and the words at least three sentences of Tatoeba use, ranked by film
subtitles (FrequencyWords, CC BY-SA 4.0): 200,817 words, 3.34 MB. **Pairs and
triples**: Tatoeba (640,000 sentences, counting three times) and Global Voices
(90,000): 2.62 MB, 1.11 MB compressed. In memory, 11.2 MB for the two.

Measured on 2026-12-26 on a QWERTZ keyboard with « ü », « ö » and « ä », on sentences
kept aside. The articles are 700 sentences of Global Voices, measured with data
built without them. Nothing is measured on conversation or on messages: no free
German text of that kind was found.

|                                      | German | Articles |
| ------------------------------------ | ------ | -------- |
| Next word, first choice right        | 14.8   | 8.1      |
| Next word, among three               | 25.3   | 16.7     |
| Keys saved, one suggestion           | 29.5   | 19.0     |
| Keys saved, three suggestions        | 39.7   | 27.5     |
| Mistakes repaired                    | 78.1   | 75.8     |
| Mistakes turned into another word    | 1.4    | 1.5      |
| Accents restored                     | 68.6   | 74.0     |
| Right words changed (15,265; 11,188) | 11     | 24       |

What an engine should know:

- A word is kept without its capital and shown, offered and corrected with the one the
  sentences give it most: « strasse » becomes « Straße ». « leben » and « Leben », « morgen »
  and « Morgen » are one word, shown one way.
- A noun has its capital inside a sentence too, where other languages only have names
  (`capital_nouns`): from five letters such a word is corrected, by another word with a
  capital only. Two letters swapped, 69 % of the nouns are repaired (none before) and 6
  right ones of 2,666 change; in the articles, full of foreign names, 31 of 6,645.
- « ß » reads « ss » without its accent, and its capital is « ẞ ». « gross », « weiss » and
  « strasse » are not words here, nor is the old « daß »: they become « groß », « weiß »,
  « straße » and « dass ». Swiss German, which never writes « ß », would need its own list.
  Where both spellings are words, both stay: « Masse » and « Maße », « Busse » and « Buße »,
  « schoss » and « Schoß », « floss » and « Floß ».
- These bare spellings are common words themselves, so only the sentence can tell:
  wurde/würde, hatte/hätte, schon/schön, konnte/könnte, wurden/würden, hatten/hätten,
  lasst/lässt, waren/wären, war/wär, hattest/hättest, halt/hält, konnten/könnten,
  warst/wärst, musst/müsst, musste/müsste, toten/töten, nahe/nähe, gute/Güte,
  wusste/wüsste, konntest/könntest, fahrt/fährt, Bruder/Brüder, wurdest/würdest,
  langer/länger, mussten/müssten, tote/töte, mochte/möchte, Falle/Fälle, Spuren/spüren,
  zahlen/zählen, alter/älter.
- These are words too, but so rare that the accented one is nearly always meant:
  ware/wäre, gluck/Glück, Hort/hört, spat/spät, gefallt/gefällt, wahrend/während,
  stuck/Stück, fallt/fällt, horte/hörte, mochtest/möchtest, schone/schöne, arger/Ärger,
  fuhrt/führt, lugen/Lügen, rucken/Rücken, naher/näher, hangen/hängen, Losung/Lösung,
  schoner/schöner, langst/längst, muhe/Mühe. « fur », « uber », « naturlich » are no words.

## Spanish, Italian, Portuguese and Dutch

**Words**, ranked by film subtitles (FrequencyWords, CC BY-SA 4.0): the verbs, and in
Spanish the nouns and adjectives, of UniMorph (CC BY-SA 3.0, from Wiktionary), or
for Dutch the list of OpenTaal (CC BY 3.0); the words four sentences of Tatoeba or
Global Voices use; the words only the subtitles have. The forms of a verb no text
uses are left out. **Pairs and triples**: Tatoeba (CC BY 2.0 FR), counting three
times (four in Spanish), and Global Voices (CC BY 3.0). Portuguese mixes Portugal and
Brazil.

|            | Words   | `words.txt` | Sentences         | `context.txt` | Compressed | Memory  |
| ---------- | ------- | ----------- | ----------------- | ------------- | ---------- | ------- |
| Spanish    | 230,807 | 3.51 MB     | 403,000 + 970,000 | 2.39 MB       | 0.95 MB    | 10.5 MB |
| Italian    | 163,569 | 2.59 MB     | 869,000 + 148,000 | 2.74 MB       | 1.11 MB    | 8.3 MB  |
| Portuguese | 182,638 | 2.81 MB     | 431,000 + 141,000 | 2.15 MB       | 0.89 MB    | 8.2 MB  |
| Dutch      | 229,897 | 3.46 MB     | 178,000 + 48,000  | 2.00 MB       | 0.88 MB    | 8.0 MB  |

Measured on 2026-12-26 on the usual QWERTY keyboard of each language, on 2,000
sentences of Tatoeba kept aside, then on 700 of Global Voices with pairs and triples
built without them (their words may be known from it, so these are a little
flattering). Nothing is measured on conversation or on messages. In percent, except
the last line.

|                                   | Spanish    | Italian    | Portuguese | Dutch      |
| --------------------------------- | ---------- | ---------- | ---------- | ---------- |
| Next word, first choice right     | 15.9, 17.4 | 21.0, 11.8 | 17.0, 11.6 | 17.3, 12.5 |
| Next word, among three            | 27.0, 29.0 | 33.5, 20.2 | 29.7, 21.8 | 29.1, 22.0 |
| Keys saved, one suggestion        | 27.7, 28.1 | 35.7, 24.2 | 31.6, 22.6 | 31.6, 23.4 |
| Keys saved, three suggestions     | 37.5, 36.6 | 45.6, 32.0 | 41.4, 30.4 | 41.3, 31.5 |
| Mistakes repaired                 | 76.5, 77.5 | 80.5, 79.7 | 80.1, 77.9 | 74.1, 73.8 |
| Mistakes turned into another word | 1.8, 1.2   | 0.9, 1.3   | 1.8, 1.7   | 1.2, 1.1   |
| Accents restored                  | 65.6, 78.1 | 84.8, 90.7 | 82.0, 86.3 | 72.0, 71.7 |
| Right words changed               | 6, 13      | 5, 16      | 14, 47     | 5, 9       |

What an engine should know:

- Texts lose accents, so a bare spelling they hardly have beside its accented form is
  no word here: « tambien », « dia », « nao », « voce », « perche », « cosi ». First persons
  of the present stay (« comento », « publico »), and so do words that differ by « ñ »
  (« ano », « campana »).
- Bare spellings that are common words, so only the sentence can tell. Spanish:
  que/qué, el/él, esta/está, si/sí, como/cómo, se/sé, mi/mí, solo/sólo, tu/tú,
  donde/dónde, estas/estás, quien/quién, cuando/cuándo, este/esté, cual/cuál,
  cuanto/cuánto, hacia/hacía, aun/aún, porque/porqué, te/té, papa/papá, and first person
  against past: paso/pasó, hablo/habló, llegue/llegué. Italian: e/è, si/sì, li/lì, la/là,
  ne/né, da/dà, te/tè, se/sé, papa/papà. Portuguese: e/é, nos/nós, a/à, esta/está,
  que/quê, as/às, tem/têm, da/dá, porque/porquê, estas/estás, de/dê, pais/país,
  para/pára, por/pôr, vem/vêm, faca/faça, sai/saí, pode/pôde. Dutch: een/één.
- Italian writes « l’ », « un’ », « dell’ » as words of their own, like French
  (`elisions`).

## Words stuck together

When no other mistake explains the letters, two words typed without their space are
parted. How freely is a line of each language (`glued`), measured on 2026-12-26 on
every pair of neighboring words of the sentences kept aside, stuck, then on the words
as written, which must stay whole (articles in brackets):

|            | Space costs | Least score | Pairs parted | Right words parted        |
| ---------- | ----------- | ----------- | ------------ | ------------------------- |
| Spanish    | -12         | 38          | 74 % (66)    | 0 of 7,290 (0 of 18,828)  |
| Italian    | -12         | 38          | 78 % (61)    | 1 of 6,290 (12 of 19,217) |
| Portuguese | -12         | 38          | 77 % (58)    | 0 of 8,095 (6 of 19,408)  |
| Dutch      | -6          | 42          | 67 % (55)    | 0 of 7,682 (5 of 19,548)  |
| German     | 0           | 45          | 46 % (28)    | 0 of 10,559 (9 of 21,639) |

German joins words and parts its verbs: with the values of French, 52 % are parted but
« anlegte », « vorsieht » and « bereitlegen » are cut too, 26 right words in all.
