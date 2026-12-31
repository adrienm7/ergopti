<!-- packages/features/dictionary/CHANGELOG.md -->

# @ergopti/dictionary

## 0.1.0

- While the typing statistics are on, the computers offer the words written often in the last months, without a setting
  or a file more. A word that looks like a mistake is never offered, and turning the statistics off or erasing them
  makes every one of them go at once.
- Windows, macOS and Linux have the choices of the phones: a correction typed, only offered or never, how sure it must
  be, the grammar, how many times a word is written before it is offered, the word that usually follows, and no coarse
  word.
- Enter, Tab and the shortcuts that send correct the last word first, and the Backspace after Enter gives it back.
- A letter erased twice at the same place is trusted as typed, and a site, a file or the start of an address keeps its
  letters.
- A mistake is weighed by the keys around it on the keyboard in use: on macOS and Linux too, and on any system layout.
- A verb agrees with its subject once the next word is known, in French and English, on the phones and the computers
  alike: « tu a fait » is « tu as fait », « ils est » is « ils sont », « he want to » is « he wants to ». A setting
  turns it off.
- In French, the subjunctive (« il faut que tu fais »), « nous » and « vous » (« vous manger »), a noun that is the
  subject (« la voiture vont ») and the ending of a participle (« elle est parti ») are put right, a whole group in one
  go: « les voiture son rouge. » is « les voitures sont rouges. ».
- In Spanish, Italian, Portuguese, German and Dutch, a verb agrees with its subject (« tú tiene » is « tú tienes », « ich
  hast » is « ich habe ») and a word with its article (« las casa » is « las casas », « mit einem neue » is « mit einem
  neuen »). In English the verb stays bare after « doesn’t » or « can ».
- In German, an adjective takes the ending « der » or « das » leaves it where they can only be articles: « mit der
  kleiner Katze » is « mit der kleinen Katze ».
- In German, an adjective after « die » or « ein » takes the ending its noun asks for, and in Dutch « de » becomes
  « het » before a noun of « het »: « die schönen Frau » is « die schöne Frau », « ein schönes Abend » is « ein schöner
  Abend », « in de ziekenhuis » is « in het ziekenhuis ». A noun of two genders, or one the lists lack, stays as it is.
- In German, « ihr » is a subject: « ihr habe recht » is « ihr habt recht », while « mit ihr reden » stays.
- In Spanish, « tú » after « más que » or « menos que » is no subject: « nadie más que tú puede » stays.
- On Linux, the word engine runs interpreted: 99 words in 100 with two mistakes are answered in 1.91 ms instead of
  3.48 ms on a server, the compiled traces of a word being seldom of use to the next one.
- In Spanish and Portuguese, a verb typed without its accent takes its subject's person: « yo esta aquí » is « yo
  estoy aquí », « eu esta aqui » is « eu estou aqui », no longer « yo esto aquí ».
- In Italian, a noun takes the number « lo », « la », « le » or « gli » gives it where they can only be articles: « con
  gli amico » is « con gli amici ».
- Canadian English has its own spelling: « colour » and « centre », with « realize » and « aluminum ».
- The word at the cursor offers its other forms: its plural, its feminine, the persons of a verb.
- On macOS and Linux, a model of the next word, downloaded for each language written, orders the ends of a word from
  the words before it: in German the first word offered is right 20.8 times in 100 instead of 15.7, in French 24.1
  instead of 21.4. The menu says its size before it comes, and each language can do without it. A model of an older
  format, cut short or of other words is refused with a line that says why, and the counts alone rank the words.
- On the computers, a word with two mistakes is looked for about five times faster, with the same answers.
- On the computers, the words a correction weighs are looked up once in each language rather than for each candidate:
  a word with two mistakes takes 0.67 ms instead of 0.86 in the middle, 1.99 ms instead of 2.17 at the slowest
  hundredth, with the same answers.
- French, English, German, Spanish, Italian, Portuguese and Dutch carry a model of the next word beside their words, for
  the engines to read once the shared core does: mixed with the counts, it finds the first word 24.4 % of the time
  instead of 21.4 % in French, 18.6 % instead of 15.7 % in German, 20.4 % instead of 19.3 % in English, 19.1 % instead of 17.7 % in Spanish, 23.0 % instead of
  21.7 % in Italian, 20.7 % instead of 19.3 % in Portuguese, 21.3 % instead of 17.8 % in Dutch.
- In English, « u » written alone is « you » and « i » is « I », with a capital where a sentence starts; a French text
  never changes.
- The computers correct with the word engine of the phones alone, in seven languages. The older engine, which looked at
  one word without those before it, is gone: until the words of the languages written are here, nothing is corrected.
- The menu of the computers says which words are still being downloaded, and a computer that starts without a network
  gets them once it has one.
- The computers have a switch that stops learning the words typed; it is on at first, as on the phone, and passwords are
  never learned.
- Windows asks the word engine the phones use, as macOS and Linux do: a mistake is corrected from the words before it,
  a word taken back with Backspace is kept, and what is typed is learned on the computer. It answers once a release
  publishes the words of the languages written; until then the lists shipped with the application do.
- Words written on keys of several letters are ordered with the kinds of words before them: one word in a hundred more
  is the first one on nine keys.
- Corrections read the kinds of words around, in the seven languages: « j’ai manger », « il sont », « vous aver »,
  « je ne dais pas », « tout a fait » are put right once the next word or the end of the sentence is known.
- A space too many (« bon jour ») is found, and an apostrophe left out that wrote another word (« elle ma dit »).
- The end offered to a word being typed fits the words before it: four to seven keys more saved out of a hundred.
- Twice as many words with two mistakes are repaired before the next word, and right words change less often.
- A word written as it is heard is found: « restorant », « farmacie ».
- British spellings are right in English, and « a » is known.
- First version on npm: `listLanguages` and `openDictionary`, with the word lists.
- Words, pairs of words and e-mail addresses typed often: one Lua source decides what is learned,
  offered and forgotten, and the Windows and Android files are generated from it. The Android
  keyboard uses it: it no longer writes down a code typed before a word. The desktop drivers do
  not use it yet.
- Words in context: the next word, completion and correction ranked from the words before them,
  with learning on the device, for the Android keyboard. In French they also learn from free
  conversations and from how often words come up in text messages.
- A touch is measured from where the user's fingers fall for each key, when the keyboard has learned it, so a touch
  between two keys costs less to correct.
- German words, predicted, completed and corrected in context: data for the Android keyboard.
- German, Spanish, Italian, Portuguese and Dutch words, predicted, completed and corrected in
  context: data for the Android keyboard.
- Words written on purpose in messages (« mdr », « tkt », « lol ») are known, so never corrected.
- Moved out of the application: the shared engine, the word lists and each driver's layer.
