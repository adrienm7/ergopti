# Writing a word by drawing it

One finger goes from letter to letter without leaving the screen, and the word is
written when it lifts. It works on any layout: the search only knows where the
keys are. On Android the search is `Glide.java`, the words are `Drawn.java`.

## How a trace becomes a word

1. The trace is cut into 32 points at equal distances, in key widths.
2. The words of the chosen languages are a tree by letters. Along each branch, the
   first key must lie near the beginning of the trace, each next key near a later
   point, and what lies between two keys near the line that joins them. What two
   words share at their beginning is computed once.
3. The end of the trace must lie near the last key. The length no word explains
   costs, and a frequent word costs less.
4. Among the ten best, the words the engine expects after the text before gain.

The words the user types often and the names, once they are turned on, are two small
trees of their own, made again when their list changes and never written to a file. A
name that is also a word comes after it: « rose », then « Rose ».

A letter with an accent may be drawn on its own key or on that of the plain letter,
a doubled letter is one place, and an apostrophe is not drawn.

What a language elides is drawn with the word after it, in one move: « c’est »,
« qu’elle », « d’Alice ». `catalog/common/drawn.json` says before which letters and at
what cost. The text before decides between two words of one trace: « je pense
qu’elle », but « quelle » after nothing that calls for « qu’ ». On the 277 traces of
`GlideTest.java` this changed no figure (231 first, 256 among three). iOS has it not
yet.

Backspace takes a drawn word back in one press as long as nothing was written after
it, however long ago it was drawn.

## Measures

The traces are those of [swipe.futo.org](https://huggingface.co/datasets/futo-org/swipe.futo.org)
(MIT license). The figures of the search were chosen on 2,551 swipes of its « dev »
set; everything below is on other swipes. The share is among the words our
dictionaries hold, 92 to 95 % of those drawn. One language, no text before:

| Layout, language           | Swipes |  First | Among three |
| -------------------------- | -----: | -----: | ----------: |
| QWERTY, English (« test ») |  2,719 | 88.2 % |      95.4 % |
| QWERTY, English (set 5)    |  3,694 | 83.9 % |      91.5 % |
| Clearflow, English         |  1,745 | 94.5 % |      98.2 % |
| Kasroz, English            |    597 | 96.1 % |      98.2 % |
| Dvorak, English            |    480 | 78.1 % |      81.9 % |
| AZERTY, French             |    419 | 84.2 % |      93.5 % |

Set 5 is not filtered: some of its swipes are not the word asked for. The text before
adds about one point (85.7 to 86.7 % on « dev »).

`GlideTest.java` replays 300 of these traces, none used to choose a figure, with French
and English at once: 83.7 % first, 92.8 % among three. This floor only rises. With 330
common names beside the words the two figures were the same.

## What it costs

The words are only read once the option is on: about 4 MB for French and English. A
search took 9 ms on average on a shared computer. **Not measured on a phone.**

## What is not known yet

- No public trace was drawn on Ergopti or BÉPO, nor on a keyboard cut in two.
- Names of which many are also words, or an address book of thousands.
