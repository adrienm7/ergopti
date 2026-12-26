<!-- apps/ergoptia/docs/research/touch-keyboards.md -->

# Phone keyboards: what exists, what to take, which data may be used

Survey of 2026-12-25 for the Android and iOS keyboard. The work it leads to is
listed in the section « Android and iOS keyboard » of [TODO.md](../../../../TODO.md);
this note keeps the facts behind it: who does what, under which licence, and
which language data may be shipped. The open source keyboards were read in a
checkout of the day (commit given); the closed ones through their help pages and
published papers.

## Licence rule

Our code is MIT. From a GPL, AGPL, LGPL or source-available project we take
**ideas only**: no line of code, no word list, no table of costs. Apache-2.0,
MIT and BSD code may be reused with its notice. A fact (« Backspace undoes a
correction ») belongs to nobody.

## Open source keyboards

| Keyboard                  | Read at | Licence              | Reuse | What it does best                                                                                                                   |
| ------------------------- | ------- | -------------------- | ----- | ----------------------------------------------------------------------------------------------------------------------------------- |
| AOSP LatinIME (LineageOS) | a765bfe | Apache-2.0           | yes   | The reference decoder: touch distance, omission, insertion, swap and missing space each have a cost; learned words fade when unused |
| HeliBoard                 | 1063863 | GPL-3.0              | ideas | LatinIME made customizable: correction confidence, multilingual typing, blocked words, contact and app names, clipboard history     |
| OpenBoard                 | c3772cd | GPL-3.0              | ideas | Parent of HeliBoard, last commit in 2022                                                                                            |
| LeanType                  | 9f0160d | GPL-3.0              | ideas | HeliBoard plus per-app profiles, a learning threshold, a sum computed at « = », one-time codes kept out of the clipboard history    |
| FlorisBoard               | 9093de6 | Apache-2.0           | yes   | Theme engine, gesture choices, glide typing without machine learning; word suggestions still planned for 0.6                        |
| AnySoftKeyboard           | 2ceab52 | Apache-2.0           | yes   | Next words learned from the user only, power saving mode, a gesture for every direction, a keyboard remembered per app              |
| FUTO Keyboard             | 0e0389a | Source First 1.1     | ideas | A small transformer ranks the words, and can be fine-tuned on the phone; inline autofill; non-commercial licence                    |
| CleverKeys                | d1b8ebf | GPL-3.0              | ideas | Swipe typing with a 2.9 MB model, and a benchmark that types the same words into five keyboards                                     |
| Unexpected Keyboard       | b61b092 | GPL-3.0              | ideas | Eight more characters per key by swiping to a corner, compose key, circle gesture, dictionaries installed on demand                 |
| Thumb-Key                 | 1a448f0 | AGPL-3.0             | ideas | Nine large keys and swipes, drag and return for the capital, cursor speed curves                                                    |
| 8VIM                      | 03214b7 | Apache-2.0           | yes   | Letters drawn by circling around a centre                                                                                           |
| Traditional T9            | 8f1d031 | Apache-2.0           | yes   | Words from nine keys, usable with a real keypad; each word list has a file with its source and licence                              |
| Fcitx5 for Android        | c190bae | LGPL-2.1             | ideas | One engine for the computer and the phone, input methods as plugins                                                                 |
| Trime (Rime)              | 04fe9cf | GPL-3.0              | ideas | The whole keyboard described in a text file, with a diagnosis of the settings it cannot use                                         |
| Hacker's Keyboard         | 9202d9d | Apache-2.0           | yes   | The five rows of a computer keyboard on a phone: Ctrl, Alt, Esc, Tab, arrows                                                        |
| Fossify Keyboard          | 84fc7c6 | GPL-3.0              | ideas | Small; pinned clips                                                                                                                 |
| Simple Keyboard           | 6d20056 | Apache-2.0           | yes   | Tiny, no permission; only a layout and a height                                                                                     |
| KeyboardKit (iOS)         | 29865c8 | commercial, binary   | no    | Ready-made iOS keyboard; completion and correction are in the paid part                                                             |
| Scribe (iOS, Android)     | 6b12363 | GPL-3.0              | ideas | Verb conjugation, plural and gender of the noun just typed, from Wikidata                                                           |
| Hamster (iOS, Rime)       | 6fdc80b | MIT, older parts GPL | no    | A complete engine inside an iOS keyboard extension; the licence of each file has to be checked                                      |
| giellakbd (iOS)           | 6f21395 | Apache-2.0 or MIT    | yes   | Layouts generated from one description for every system, close to our own way of working; split keyboard on tablets                 |
| azooKey (iOS)             | e5c31f1 | MIT                  | yes   | Keys and tabs made by the user in the app; live conversion of the whole sentence                                                    |
| SymSpell (library)        | 91fe939 | MIT                  | yes   | Finds every word two mistakes away with deletions only; costs memory                                                                |

Nobody shows the layouts of a large catalogue from one shared description, and
nobody runs the same hotstrings on the phone and the computer. That stays our
own ground.

### A measurement to copy

CleverKeys injected the same 40 real misspellings into five keyboards on three
phones (its own benchmark, December 2026,
`docs/eval/2026-12-21-keyboard-bench.md` of its repository). Corrected:
CleverKeys 85 %, HeliBoard 80 %, SwiftKey 65 %, FUTO 52 %, Gboard 48 %; correct
sentences left alone: 100 % for all. The author also makes one of the five. The
method is worth redoing with French, whatever its ranking.

## Closed keyboards and research

Figures are those of the source.

### Where the finger lands

- Key areas that follow the next letter must keep a protected centre, so that
  every key can always be typed (Gunawardana, Paek, Meek 2010,
  <https://doi.org/10.1145/1719970.1719986>; read in summary only).
- Move the areas, never the drawing: typing got faster with adapted areas behind
  a fixed drawing, not when the keys visibly moved (Findlater, Wobbrock 2012, ten
  fingers, <https://faculty.washington.edu/wobbrock/pubs/chi-12.03.pdf>).
- Each person touches beside the keys in their own way. A model of that shift
  learned from about 200 touches beats one shared by everybody (Weir et al. 2012,
  <https://www.dcs.gla.ac.uk/~rod/publications/WeiRogMur12.pdf>); Gboard reports
  small but significant gains (<https://arxiv.org/abs/2209.11311>).
- One thumb, two thumbs or a finger shift the touches differently: 20.6 % fewer
  errors when the keyboard knows (ContextType,
  <https://mynkgoel.github.io/pdfs/contexttype.pdf>).
- Correcting for the movements of a walk: 45.2 % fewer errors left (WalkType,
  <https://mynkgoel.github.io/pdfs/WalkType.pdf>).

### Prediction

- Gboard combines, at each touch, the position of the finger with a model of the
  words (<https://arxiv.org/abs/1704.03987>). The model must stay under 5 to
  10 MB. A later version holds 64,000 words with context, 170,000 without
  (<https://arxiv.org/abs/2410.15575>).
- Its next word is right 12.5 % of the time with word counts and 15.8 % with a
  neural network trained on its users (<https://arxiv.org/abs/1811.03604>). That
  is the order of magnitude to expect from counts alone.
- Picking words in the bar is slow. Over 37,000 people, those who use automatic
  correction type faster and those who pick suggestions type slower
  (<https://userinterfaces.aalto.fi/typing37k>). In another study a pick saved
  3.43 characters per phrase and cost about 2 seconds
  (<https://vvise.iat.sfu.ca/user/data/papers/autocorrectfrustration.pdf>). The
  bar must stay quiet, and offer only words long enough to be worth the look.

### Correction

- Correcting the previous word once the next is known (« food luck » → « good
  luck ») lowered word errors from 5.78 % to 5.07 % on taps; the authors advise a
  short delay and a high confidence (<https://arxiv.org/abs/1704.03987>).
- A wrong correction takes about 5.5 seconds to repair (same study of
  frustration as above): one Backspace must undo it.
- 38 % of the words a one-language keyboard wrongly corrected were right in
  another language of the user (<https://arxiv.org/abs/2101.03963>). Our guard
  languages already answer this.
- iOS underlines a corrected word for a moment, and a touch gives the original
  back (<https://support.apple.com/en-us/104995>). It also stops offering a
  correction refused a few times
  (<https://support.apple.com/guide/iphone/use-predictive-text-iphd4ea90231/ios>).
- Typing the right word at the end of the text and letting the keyboard find
  the wrong one: 12.8 % faster than moving the cursor (JustCorrect,
  <https://suwzhu.github.io/papers/uist20.pdf>).

### Learning

- A reverted correction and a picked suggestion are the two signals Gboard
  learns from
  (<https://research.google/blog/the-machine-intelligence-behind-gboard/>).
- Words typed by a person can be recovered from the updates a phone sends for
  shared training (<https://arxiv.org/abs/2210.16947>). Learning therefore stays
  on the device, with nothing sent.

## Limits of iOS

Apple's guide
(<https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html>)
says a custom keyboard is replaced by the system's in password and phone number
fields, cannot select text, cannot draw above its top edge and has no network
unless the user grants open access. It serves the on-screen keyboard only. Its
memory limit is not written there: measure it on a device before choosing the
size of the data.

## Language data

« Yes » means it may be shipped in a free MIT application with its attribution.
Share-alike data stays in a file of its own, under its own licence, as
`fr.txt` and `en.txt` already do.

| Source                             | Licence, where read                                                                                                                                                                                            | Use                                                              | What it is worth                                                                                                   |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| Tatoeba sentences                  | CC BY 2.0 FR, some CC0 (<https://tatoeba.org/en/downloads>)                                                                                                                                                    | yes                                                              | Everyday sentences, French and English, by the hundred thousand                                                    |
| 88milSMS (French)                  | CC BY 4.0 (corpus register, read on Ortolang)                                                                                                                                                                  | yes                                                              | 88,522 real text messages: the best register for a phone; accents are often missing, so never a source of spelling |
| Taskmaster-1 (English)             | CC BY 4.0 (corpus register)                                                                                                                                                                                    | yes                                                              | 7,708 typed dialogs                                                                                                |
| Google Books n-grams, 2020         | CC BY 3.0 (<https://storage.googleapis.com/books/ngrams/books/datasetsv3.html>)                                                                                                                                | yes                                                              | Pairs and triples of words in French and English; bookish, and very large to download                              |
| Leipzig sentences                  | CC BY 4.0 (corpus register)                                                                                                                                                                                    | yes, checked again if used                                       | News and Wikipedia; the site refuses automated clients                                                             |
| Global Voices                      | CC BY 3.0 (<https://globalvoices.org/about/global-voices-attribution-policy/>)                                                                                                                                 | yes, already used                                                | 467,000 sentences of French articles in a frozen release of OPUS                                                   |
| Claire, French dialogues           | CC BY-SA 4.0 for SUMM-RE, ACSYNT, ParisStories and LINAGORA (<https://huggingface.co/datasets/OpenLLM-France/Claire-Dialogue-French-CC-BY-SA>); OTG and UBS ask to be contacted, TheatreGratuit states nothing | share-alike, already used (SUMM-RE, ACSYNT; LINAGORA to measure) | Transcripts of free talk and meetings, about a million words: the nearest free text to messages                    |
| MASSIVE (commands to an assistant) | CC BY 4.0 (<https://github.com/alexa/massive>)                                                                                                                                                                 | no                                                               | Tried: helped only its own kind of sentence                                                                        |
| Wikinews                           | CC BY 2.5, older texts in the public domain (<https://dumps.wikimedia.org/legal.html>)                                                                                                                         | yes                                                              | News, small                                                                                                        |
| Wikipedia, Wiktionary              | CC BY-SA 4.0 and GFDL (same page)                                                                                                                                                                              | share-alike                                                      | Encyclopaedic, far from what one types on a phone                                                                  |
| Lexique 4                          | CC BY-SA 4.0 (<http://www.lexique.org/>)                                                                                                                                                                       | share-alike, already used                                        | French words and frequencies of film subtitles                                                                     |
| FrequencyWords (OpenSubtitles)     | CC BY-SA 4.0 (corpus register)                                                                                                                                                                                 | share-alike, already used                                        | Words alone, no pairs                                                                                              |
| OpenSubtitles itself               | not established: the subtitles belong to their authors                                                                                                                                                         | no                                                               | Would be the best spoken register                                                                                  |
| AOSP word lists (LatinIME)         | Apache-2.0 for the repository, which holds the lists; nothing said on their origin                                                                                                                             | avoid                                                            | 190,425 French words with frequencies, no pairs of words                                                           |
| HeliBoard's dictionary repository  | not read: its server refused our requests                                                                                                                                                                      | no, until read                                                   | Many languages, uneven quality                                                                                     |
| Grammalecte                        | GPL-3.0 (<http://grammalecte.net/>)                                                                                                                                                                            | no                                                               | French grammar                                                                                                     |
| Common Corpus                      | free licences, stated per document (<https://huggingface.co/datasets/PleIAs/common_corpus>)                                                                                                                    | yes, with a filter                                               | Huge; mostly old books and official texts                                                                          |
| FUTO swipe traces                  | MIT (<https://huggingface.co/datasets/futo-org/swipe.futo.org>)                                                                                                                                                | yes                                                              | Real swipes on a QWERTY keyboard, in English: the way to measure swipe typing                                      |

## What follows for our engine

1. Counts of words and pairs of words come first. They fit in a few megabytes,
   run in every one of our languages and explain themselves; a neural model is a
   later, optional part.
2. Build them from Tatoeba and, in French, Global Voices and the free
   transcripts of Claire, in frozen releases, and take spelling from the existing
   dictionaries only. 88milSMS gives the frequency of words alone: its server
   refused our connections on 2026-12-25 and 26, so its pairs are missing.
   Taskmaster-1 stays aside to measure with.
3. Measure on sentences kept aside, with the present completion as the reference:
   first and third choice, keys saved, wrong corrections. The figures are in
   [words in context](../../../../packages/features/dictionary/docs/word-context.md).
