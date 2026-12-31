<!-- apps/ergoptia/docs/research/conversion_input.md -->

# Japanese, then Chinese and Korean, on the phone keyboards

For one decision: whether to add a language whose text is **chosen**, not only
typed. Read on 31 December 2026. **M** was measured (size of the file asked of
its server, lines counted), **E** is our estimate, **U** could not be verified.
Nothing was tried on a phone, and no conversion was judged.

## The answer in short

- **Feasible, and without a server:** a small converter of ours, in the shared
  engine, over the open data of Mozc. Its licenses ask for notices only.
- **Cost:** two to three months for both phones (E), 16 to 28 MB on the phone (E),
  and a memory that fits an iOS keyboard, by the one report we found.
- **The first risk is iOS**, not the dictionary: the text not yet committed
  (`setMarkedText`) was reported broken in some applications. Try it first.
- **Korean first** is the cheap way to try it: one to two weeks (E), no dictionary.

## How it works

1. **Letters to kana:** a small table, the longest match first; « k » waits, « ka »
   gives か. No dictionary.
2. **Kana to kanji:** every word of the dictionary that fits is a step of a graph.
   The best path has the least cost of words and of
   [neighbors](https://zenn.dev/azookey/articles/abeeb27c248e22) (Viterbi).
3. **Candidates:** the next best paths. The user takes one, or moves the
   [limits of a segment](https://raw.githubusercontent.com/ueno/libkkc/master/README.md).
4. **Not committed yet:** the text is underlined in the application until it is
   chosen: [`setComposingText`](https://developer.android.com/reference/android/view/inputmethod/InputConnection)
   on Android, [`setMarkedText`](<https://developer.apple.com/documentation/uikit/uitextdocumentproxy/setmarkedtext(_:selectedrange:)>)
   on iOS 13 and later.
5. **Learning:** the choices made lower the cost of their words, on the phone only.

## The data

| Data                                                                                       | License                                                                                                                       | To download              | Words         | Verdict            |
| ------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------- | ------------------------ | ------------- | ------------------ |
| [Mozc](https://github.com/google/mozc/tree/master/src/data/dictionary_oss) words and costs | [NAIST and ICOT notices](https://raw.githubusercontent.com/google/mozc/master/src/data/dictionary_oss/README.txt), code BSD-3 | 10.4 + 2.0 MB packed (M) | 1,281,963 (M) | **Take it**        |
| [SudachiDict](https://github.com/WorksApplications/SudachiDict) small, core, full          | [Apache-2.0](https://raw.githubusercontent.com/WorksApplications/SudachiDict/develop/README.md)                               | 42, 72, 127 MB (M)       | not found     | Too large          |
| [IPAdic](https://pypi.org/project/ipadic/)                                                 | NAIST and ICOT                                                                                                                | 13 MB (M)                | 392,126 (M)   | Of 2007            |
| [UniDic](https://clrd.ninjal.ac.jp/unidic/download.html)                                   | GPL, LGPL or BSD, at our choice                                                                                               | 696 MB (M)               | 1,027,505 (M) | Too large          |
| [JMdict](https://www.edrdg.org/edrdg/license.html)                                         | CC BY-SA 4.0                                                                                                                  | 10.7 MB (M)              | 219,593 (M)   | Meanings; no costs |
| [SKK](https://skk-dev.github.io/dict/SKK-JISYO.L.gz)                                       | GPL-2 or later                                                                                                                | 1.8 MB (M)               | 175,791 (M)   | No: license        |

Of the engines, [Mozc](https://github.com/google/mozc) is the best but is C++, its
Android application is [deprecated](https://github.com/google/mozc/blob/master/docs/build_mozc_for_android.md)
and no iOS port was found. [AzooKey](https://github.com/azooKey/AzooKeyKanaKanjiConverter)
is MIT and Swift only, and its dictionary does not say where its data comes from.
libkkc and the dictionaries of anthy are GPL.

## A good first version

| Part                                                  | Weeks (E) |
| ----------------------------------------------------- | --------- |
| The file of the dictionary, made once for both phones | 2         |
| Letters to kana, and the twelve keys with slides      | 2         |
| Graph, best path, candidates                          | 2 to 3    |
| Row of candidates, limits of the segments             | 2         |
| Text not committed, tried in many applications        | 2         |
| Learning, private and erasable                        | 1         |
| Review by somebody who writes Japanese                | 1 to 2    |

- **Size:** about 16 MB if packed as Mozc's authors describe
  ([13.3 MB for the words, 2.9 MB for the neighbors](https://aclanthology.org/W11-3503.pdf), 2011),
  28 MB with the neighbors as they are. It would come by the application's own
  downloader, like the words of the other languages.
- **Memory:** 5 to 10 MB beside the pages of the file really read (E). Apple gives no
  figure for a keyboard. Developers report
  [48 MB](https://reactnative.dev/docs/app-extensions),
  [about 60 MB](https://speakerdeck.com/miwa_keita/iosnokeyboard-extensionderi-ben-yu-ru-li-dekirukibodoapuriwozuo-rou-iosdc2023)
  or [a stop at 66 MB](https://qiita.com/ensan_hcl/items/0aefbe9c0dbbadd0ee4e). The author of
  azooKey, who uses the same method, reports
  [about 20 MB](https://qiita.com/ensan_hcl/items/0aefbe9c0dbbadd0ee4e). That the pages of a
  mapped file do not count against the limit is U.
- **Weaker than Mozc** on dates, numbers and rare names (E).
- **Kana alone**, without kanji, takes three to four weeks (E) but serves nobody as
  a main keyboard.

## Chinese, in three lines

The same graph over pinyin: most of the engine serves again, four to six weeks after Japanese (E).
Google's old data is [Apache-2.0](https://android.googlesource.com/platform/packages/inputmethods/PinyinIME/+/refs/heads/main/NOTICE), 65,105 words, 1.07 MB (M), about thirteen years old.
[rime-ice](https://github.com/iDvel/rime-ice) is GPL-3.0; [CC-CEDICT](https://www.mdbg.net/chinese/dictionary?page=cc-cedict) is CC BY-SA and has no frequencies.

## Korean, in three lines

A syllable is a sum of its letters (0xAC00 + (initial × 21 + vowel) × 28 + final): no dictionary, almost no memory.
One to two weeks for both phones (E), and it needs the same text not committed: the best first trial of iOS.
Hanja are optional: [a list](https://raw.githubusercontent.com/libhangul/libhangul/main/data/hanja/hanja.txt) of 6.5 MB (M), under a notice like BSD.

## What the keyboards already foresee

A language says how it is written: `letters`, or `conversion`
(`keyboards.json` of the touch-keyboard package). A keyboard with English and
Japanese then has two ways to write and a key between them; the list of
keyboards, what is stored and the backups do not change. No language declares
`conversion` today, and nothing converts.

## To decide

1. **Korean, then Japanese** once iOS is proved (recommended).
2. Japanese at once.
3. Neither before 3.0.
