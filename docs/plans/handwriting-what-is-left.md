# Handwriting on the phone keyboards: what is left

State on 1 January 2027: the engine, the writing area, the settings and the
tests of both phones are in the commit before this file. Delete this file once
the list is empty.

1. Model: `model.bin` is interim (6,663 steps, no « nor », glues some words).
   Train 30,000 steps with `tools/codegen/handwriting/train_handwriting.py`
   (about 7 hours on 4 cores, nothing is saved before the end). Keep the result
   only if it reads better; add `sha256` to `model.json` by hand; record the
   cases again. A first run was killed after step 24,000, out of memory, while
   the phone suites ran: run nothing beside it. It read 51.6 % of never seen
   words and 63.0 % of known ones, without a dictionary, against 52.0 % of never
   seen ones for the interim model.
2. Measure with a dictionary: French, English and German are measured on
   machine-made ink (75.5, 77.8 and 75.0 % of the words); Spanish, Italian,
   Portuguese and Dutch are not.
3. ICROW-03 is an exam: run it once, on the final model, and choose nothing from
   it. Leave out the `NIC-Pc95` files and the word « saskia ».
4. The UIKit files of iOS were never compiled: build them with Xcode, then run
   `testWritesByHand`. On Android, try the area on an emulator.
5. Opening on the area: `openWith` is on android-actions-rest (947aacab7b); add the
   panel « handwriting » (`choices.opening`, `Opens`, `opening.cases.json`) and
   « with a stylus ». `tool14` stays the button of the bar.
6. Settings: say which languages are read, and dim the others with the reason.
7. Privacy sentence to approve: « L’encre est lue sur l’appareil, puis oubliée :
   elle n’est ni gardée ni envoyée ».
8. The light app carries the model (341 KiB): decide whether it downloads it.
9. With a real pen: delay under the pen, refused palm (40 pt), left hand, and
   whether a Pencil opens the area from the keys on iOS.
