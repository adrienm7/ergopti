<!-- docs/plans/competitor_features.md -->

# What the competitors have, against ours

Asked by the maintainer on 31 December 2026: at least every feature and every setting of the competitors. This page is
the second table of [common_features.md](common_features.md), which compares our own systems and holds the lots.

## How to read it

- **Have:** ours does it; the name of the setting, or of the file, follows.
- **Other form:** the need is met another way, which is said.
- **Missing:** possible, and searched for in the code without success. Its number (M for phones, K for computers) is in
  the lots at the end.
- **Refused:** left out on purpose, with the reason. Three reasons were given by the maintainer beforehand:
  advertising, an account, a text sent to a server.

Settings were checked by reading the code on 31 December 2026: `origin/android-actions-rest` for Android,
`origin/ios-boards-rest` for iOS, `origin/computers-joined` for the computers. Nothing here was tried on a real device.
The words in `code` are the ids of `packages/features/touch-keyboard/catalog/common/settings/pages.json`.

The names of the competitors are kept in the first column: they are the words people know, for the page of settings
(`phone_settings`).

## The settings of the maintainer's pictures (SwiftKey)

| SwiftKey                                                      | Android                                                                             | iOS                                     |
| ------------------------------------------------------------- | ----------------------------------------------------------------------------------- | --------------------------------------- |
| Auto-correct                                                  | Have: `correct` (correct, offer only, off), strength in `wordsBold`                 | Have, the same                          |
| Backspace gives back the word before a correction             | Have: `undo`                                                                        | Have: `undo`                            |
| Quick prediction insert: Space writes the middle word, always | **Missing M1:** `learnTake` takes Space only while a word is unfinished             | **Missing M1**, the same                |
| Quick period: two spaces make a period                        | Have: `point`                                                                       | Have: `point`                           |
| Auto capitalize, after a period and the like                  | Have: `caps`, `listCase`                                                            | Have, the same                          |
| Auto space after punctuation                                  | **Missing M2:** only the space after a suggestion, moved after the sign             | **Missing M2**, the same                |
| Cursor control: long press on Space                           | Other form: `glide`, `glideFar`, a slide on Space without waiting                   | Other form, the same                    |
| Quick delete: slide from Backspace to select and erase        | Other form: `backSlide` erases word by word, and gives back on the way back         | Other form, the same                    |
| Flow or gestures, as a choice                                 | Have both: `glideWords`, `swipe`, and an action for each direction                  | Have both                               |
| Flow through Space: several words without lifting             | **Missing M3**                                                                      | **Missing M3**                          |
| A space around a drawn word                                   | Have: written before the next word                                                  | Have, the same                          |
| Suggestions shown after a drawn word                          | Have: the other readings of the line                                                | Have, the same                          |
| Physical keyboard: its own layout and settings                | Have: `physical`, `physicalBar`, `physicalPick`, `physicalCaps`                     | Impossible: iOS gives it to no keyboard |
| System corrections and grammar suggestions                    | Have, as our own: `grammar`, and `speller`, which underlines in every field         | Have `grammar`; underlining is of iOS   |
| Erase what was learned                                        | Have: one word, or all, with a page to see, search and add                          | Have, the same                          |
| Resize, by dragging the edges                                 | Other form: sliders for height, width, margins, each screen. Drag: **M4**           | Other form, the same: **M4**            |
| Number row                                                    | Have: `digits`, `digitsBelow`                                                       | Have, the same                          |
| Digits of the page of signs: row, or pad on the left or right | Other form: `pad`, a page of digits, placed by `padPlace`. Beside the signs: **M5** | Other form, the same: **M5**            |
| Long-press signs always shown on the keys                     | Have in part: `cornerShift`, `cornerAlt`, `cornerBoth`. The accents: **M6**         | Have in part, the same: **M6**          |
| Accented characters: all the accents on a long press          | Other form: the most frequent ones, and a choice key by key. All: **M6**            | Other form, the same: **M6**            |
| Arrow keys                                                    | Have: the arrows are among the keys of `row` and of `beyond`                        | Have, the same                          |
| Pop-up of the pressed key                                     | Have: `bubble`                                                                      | Have: `bubble`                          |
| Larger text on the keys                                       | Have: `text`, `heavy`, `capitals`                                                   | Have, the same                          |
| Extended layout: left and right arrows on a wide screen       | Have: `before`, `beyond`, `center`, and a `row` for each screen                     | Have, the same                          |
| Long-press duration                                           | Have: `hold`                                                                        | Have: `hold`                            |

Result: 6 things to add out of 25, and none is large.

## Phones: typing and correction

| Feature or setting                                   | Who                                        | Ours                                                                                                     |
| ---------------------------------------------------- | ------------------------------------------ | -------------------------------------------------------------------------------------------------------- |
| Strength of the correction, off to very strong       | HeliBoard, AnySoftKeyboard, FUTO           | Have: `wordsBold`                                                                                        |
| Correction for each language                         | HeliBoard                                  | Have: `wordsFix_fr`, `wordsFix_en`                                                                       |
| Never correct a word typed with a capital            | HeliBoard                                  | Have in part: a known name is left alone. An option for any capital: **M7**                              |
| A small set of fixes for the first language          | AnySoftKeyboard                            | Have: the hotstrings of corrections                                                                      |
| A word cut in two, or two words in one               | AnySoftKeyboard, Gboard                    | Have for two words made one: `wordsWhole`                                                                |
| Next word                                            | all                                        | Have: `learnNext`                                                                                        |
| Correction shown in the text, before Space           | iOS, FUTO                                  | Other form: `learnTake` shows in the bar what the key will do                                            |
| Predictions in gray in the text                      | iOS, Gboard (Smart Compose)                | Impossible on iOS (`setMarkedText` would write it); Android has no sign to draw it without writing it    |
| Several languages at once                            | SwiftKey (5), Gboard, iOS, FUTO, Typewise  | Have: the languages of the page of words                                                                 |
| Slide on Space changes the language                  | SwiftKey, FUTO, AnySoftKeyboard, HeliBoard | Other form: no change is needed for words; the layout has a button and actions (`layouts`, `lastlayout`) |
| Language of the sentence on Space                    | Gboard, HeliBoard                          | Have: `languageCue`                                                                                      |
| Personal dictionary: see, add, forget                | all                                        | Have: page of learned words                                                                              |
| Personal dictionary of the system read               | HeliBoard, FlorisBoard, Gboard             | Have on iOS (`requestSupplementaryLexicon`). **Missing M8** on Android                                   |
| Word list of the user imported from a file           | HeliBoard, FUTO                            | **Missing M9**                                                                                           |
| Names of the contacts                                | HeliBoard, AnySoftKeyboard, Gboard         | Have: `nameContacts`                                                                                     |
| Coarse words hidden                                  | Gboard, HeliBoard, FUTO, FlorisBoard       | Have: `wordsMild`                                                                                        |
| Long press on a suggestion removes it                | SwiftKey, Gboard, FUTO                     | Have, for any word: it is never offered again                                                            |
| Private mode                                         | SwiftKey, Gboard, HeliBoard, FlorisBoard   | Have: nothing learned where the application asks for it. By a button: **M11**                            |
| Leave my text alone                                  | none                                       | Have: `quiet`                                                                                            |
| Hotstrings, or shortcuts                             | iOS, SwiftKey, Samsung, Typewise           | Have, and further: `lessons`, `hotLinks`                                                                 |
| Phone number or place offered after « My number is » | iOS                                        | The number: P3 of the first table. The place: refused, it asks for the position of the phone             |
| Smart punctuation                                    | iOS                                        | P4 of the first table                                                                                    |
| No-break space of French                             | none                                       | Have: `frenchSpace`, `unitSpace`                                                                         |
| Capital kept locked from one field to the next       | FlorisBoard                                | **Missing M12**                                                                                          |
| Result of a sum                                      | Grammarly, Gboard                          | Have: `sums`                                                                                             |
| Number, time and telephone written the right way     | Grammarly                                  | Other form: `clipParts` for what is copied; the rest is P4                                               |
| Signs offered in the bar                             | HeliBoard, AnySoftKeyboard, FlorisBoard    | **Missing M13**                                                                                          |
| Back to the letters after a sign                     | HeliBoard, Typewise, Gboard                | Have: `lettersBack`                                                                                      |
| Slide from ?123 to a sign                            | Gboard, FUTO                               | Have: `signSlide`                                                                                        |
| Tap a word already written to correct it             | Gboard, SwiftKey, iOS                      | Have: the bar follows the word at the cursor                                                             |
| Correction checked in the whole text, one tap        | Gboard (Proofread), Grammarly, Samsung     | Other form: `grammar` as one types. The whole text: P20, with the AI after 2.0                           |

## Phones: gestures

| Feature or setting                              | Who                                     | Ours                                                                 |
| ----------------------------------------------- | --------------------------------------- | -------------------------------------------------------------------- |
| Drawn words, with the line shown                | all but Unexpected Keyboard, Typewise   | Have: `glideWords`                                                   |
| Length of the line, sensitivity, cooldown       | HeliBoard, FUTO                         | **Missing M14**                                                      |
| Backspace takes back a drawn word whole         | FlorisBoard, iOS                        | Have: `glideBack`                                                    |
| Slide up, left, right, down on the keys         | SwiftKey, Fleksy, Typewise, FlorisBoard | Have: an action for each direction, chosen among 40                  |
| Two fingers left or right undo and redo         | Samsung                                 | Have: gestures of two and three fingers. Offered ready-made: **M15** |
| Two fingers, pinch and stretch                  | AnySoftKeyboard                         | Pinch: **M15**                                                       |
| Slide down on the bar hides the keyboard        | HeliBoard                               | **Missing M15**                                                      |
| Whole keyboard as a touchpad                    | HeliBoard, iOS                          | Other form: `glideFar` goes to the lines above and below             |
| Space up, down, or held: a chosen action        | HeliBoard, FlorisBoard, FUTO            | **Missing M16:** Space only moves the cursor                         |
| Backspace: letters or words, by a slide or held | FUTO, FlorisBoard, Gboard               | Have: `backSlide`, `backWords`, `backSpeed`                          |
| How far and how fast a slide must go            | FlorisBoard, AnySoftKeyboard            | Other form: `bigSlide` for the big keys                              |
| Signs by a slide to a corner of a key           | Unexpected Keyboard                     | Have: `swipe`, and the big keys                                      |
| Ctrl, Alt, Fn, Esc and Tab keys                 | Unexpected Keyboard, AnySoftKeyboard    | Have: `Modifiers.java`; iOS lets no keyboard send a key              |
| Circle or back and forth on a key               | Unexpected Keyboard                     | **Missing M17**                                                      |
| Volume keys move the cursor                     | AnySoftKeyboard                         | **Missing M18** on Android; iOS gives them to no keyboard            |
| Double tap on Shift locks the capitals          | all                                     | Have                                                                 |

## Phones: keys, size and look

| Feature or setting                                       | Who                                        | Ours                                                                             |
| -------------------------------------------------------- | ------------------------------------------ | -------------------------------------------------------------------------------- |
| One hand                                                 | all                                        | Have: `stand`                                                                    |
| Floating                                                 | SwiftKey, Gboard, Samsung, HeliBoard, FUTO | Have on Android, with `floatSolid`; on an iPad it is that of iOS                 |
| Split                                                    | SwiftKey, Gboard, Samsung, HeliBoard, FUTO | Have: `split`, `split_gap`, `split_row`                                          |
| Sizes apart for each screen                              | SwiftKey, FUTO, AnySoftKeyboard            | Have: `sizesApart`, `openApart`                                                  |
| Space between the keys, margins, bottom                  | HeliBoard, FlorisBoard, Unexpected         | Have: `space`, `lines`, `side`, `below`                                          |
| Height of the bottom row alone                           | HeliBoard                                  | **Missing M19**                                                                  |
| Size of the small signs apart                            | HeliBoard, AnySoftKeyboard                 | **Missing M19**                                                                  |
| Row of digits: signs on it, thin, digits of the language | HeliBoard, FUTO, Gboard                    | Have for the signs: `cornerShift`. Thin: **M19**                                 |
| Extra row above or below                                 | AnySoftKeyboard, Unexpected                | Have: `row`, `before`, `beyond`                                                  |
| Key of the user on the keyboard                          | HeliBoard, FUTO, Unexpected, Grammarly     | Have: `row`, with text, a key or an action                                       |
| Keys of an address: `/`, `.com`                          | HeliBoard, AnySoftKeyboard                 | Have: `fieldKeys`                                                                |
| Order of the long-press signs                            | HeliBoard, FUTO, FlorisBoard               | Have: `heldByUse`, and key by key                                                |
| Main currency and others                                 | HeliBoard                                  | Other form: the layer `currency` of the layout, and the long press key by key    |
| Layouts of the user                                      | HeliBoard, FlorisBoard, FUTO, Unexpected   | Have: a `.keylayout` or `.json` file                                             |
| Layout for each application                              | HeliBoard, AnySoftKeyboard                 | Have on Android; iOS does not tell the application                               |
| Themes, day and night, by the hour                       | all                                        | Have: `theme`, `themeNight`. By the hour: the system does it                     |
| Colors, picture, borders, shapes, animations             | SwiftKey, HeliBoard, FUTO, FlorisBoard     | Have: `cBack` to `cEnter`, `back`, `edge`, `keyShape`, `keyMotion`               |
| Picture moved, zoomed, darkened                          | SwiftKey                                   | Have for the veil: `veil`. Moved and zoomed: **M20**                             |
| Theme sent to someone                                    | FUTO, FlorisBoard                          | Have: a theme is a text to copy                                                  |
| Font of a file                                           | HeliBoard, FUTO                            | **Missing M21** for the letters; Android has it for the emojis                   |
| Text of the user on Space                                | HeliBoard                                  | **Missing M22**                                                                  |
| Icons of the bar changed                                 | HeliBoard                                  | Refused: a setting of a drawing, for nobody we know of                           |
| Buttons of the bar chosen and ordered                    | all                                        | Have: `toolN`                                                                    |
| Bar hidden, or below                                     | HeliBoard, FUTO, Samsung                   | Have: `bar`, `barBelow`                                                          |
| High contrast                                            | Samsung                                    | Have: a theme, and `edge` follows Android                                        |
| Vibration and sounds: kind, force, volume, each key      | FlorisBoard, FUTO, SwiftKey, Gboard        | Have: `vibrate…`, `sound…`                                                       |
| Vibration while « Do not disturb » is on                 | HeliBoard                                  | Other form: `vibrateKind` follows Android or not                                 |
| Do less on a low battery                                 | AnySoftKeyboard                            | Have: `lowBattery`                                                               |
| Picture of the keyboard hidden to touch-typists          | FUTO, Fleksy                               | Have in part: `solid`, `look` « Letters without a key ». Nothing at all: **M22** |
| Full-screen field when the phone is on its side          | FlorisBoard, AnySoftKeyboard               | Refused: it hides the application; ours keeps it in sight                        |

## Phones: pages and tools

| Feature or setting                                    | Who                                       | Ours                                                                               |
| ----------------------------------------------------- | ----------------------------------------- | ---------------------------------------------------------------------------------- |
| Clipboard: history, pins, time kept, number, pictures | all but iOS                               | Have, and further: `clip…`                                                         |
| Screenshots offered                                   | FUTO                                      | Have on Android: `captures`                                                        |
| Any file in the clipboard                             | HeliBoard                                 | Pictures only. Files: **M23**                                                      |
| Clipboard shared with a computer                      | SwiftKey                                  | Refused: an account and a server                                                   |
| Emojis: search, tones, recent ones, offered           | all                                       | Have; the tone is kept for each emoji. One tone for all: **M24**                   |
| `:cat` offers the emoji                               | HeliBoard, AnySoftKeyboard                | **Missing M24**; `emojiTips` offers it from the word alone                         |
| Size of the emojis                                    | Gboard, HeliBoard                         | **Missing M24**                                                                    |
| Text faces                                            | FUTO, Unexpected, Gboard                  | **Missing M24**: searched for « ASCII » faces in the page of emojis                |
| GIFs, stickers, own stickers                          | SwiftKey, Gboard, Samsung, Fleksy         | Have on Android; P5 of the first table on iOS                                      |
| Two emojis mixed, stickers or pictures by an AI       | Gboard, iOS, SwiftKey, Samsung            | Refused: a server, or drawings that belong to Google and Apple                     |
| Decorated letters                                     | FUTO (WordStyles)                         | **Missing M25**                                                                    |
| Web search, news                                      | SwiftKey, Gboard, Fleksy                  | Other form: an action opens the search in the browser. News: refused, advertising  |
| Translation                                           | Gboard, SwiftKey, Samsung, Typewise       | P20: a text sent to a server today; with an AI on the phone after 2.0              |
| Rewriting, tone, longer, shorter, own prompt          | Gboard, SwiftKey, Samsung, Grammarly, iOS | P20, after 2.0                                                                     |
| Answer offered from the message read                  | Gboard, FUTO                              | Refused: it reads the screen. Those Android offers in the bar are shown            |
| Passwords and codes offered                           | SwiftKey, Gboard, FUTO, FlorisBoard       | Have: `Autofills.java`; iOS does it alone                                          |
| Voice                                                 | all                                       | Have on Android: `dictation…`; iOS opens the microphone to no keyboard             |
| Handwriting, a word at a time                         | Gboard, iOS, Samsung                      | Other form: one letter at a time (`Pen`). Whole words: after 2.0, a model to train |
| Morse                                                 | Gboard                                    | Have, and braille, and one button                                                  |
| Page to move, select and copy                         | FUTO, HeliBoard, Unexpected, Gboard       | Other form: actions on keys and gestures. A page: **M10**                          |
| Date and time by a key                                | HeliBoard                                 | Hotstrings of the date; P2 on iOS                                                  |
| Text of a picture                                     | Gboard, iOS                               | P26 of the first table                                                             |
| Count of the keys and speed                           | SwiftKey, Fleksy                          | Have: `stats`, `statsBar`                                                          |
| Settings: search, try, back to the start, profiles    | HeliBoard, FUTO, Samsung                  | Have                                                                               |
| Settings saved in a file                              | HeliBoard, FUTO, FlorisBoard              | Have; a file, never an account                                                     |
| Settings and words from another keyboard              | FUTO (guides)                             | **Missing M9**                                                                     |
| Screen reader: letter at the lift, passwords said     | iOS, Gboard                               | Have: `spokenLift`, `spokenState`, `spokenSecret`                                  |
| Account, synchronization, premium version             | SwiftKey, Grammarly, Typewise, Gboard     | Refused: an account                                                                |
| Report of the texts typed, to train a model           | HeliBoard, Gboard, SwiftKey               | Refused: a text sent to a server                                                   |

## Computers: texts and hotstrings

| Feature or setting                                    | Who                                                                | Ours                                                                       |
| ----------------------------------------------------- | ------------------------------------------------------------------ | -------------------------------------------------------------------------- |
| Trigger at once, after a sign, inside a word, by case | Espanso, AutoHotkey, TextExpander, aText, Typinator                | Have                                                                       |
| Date with sums, clipboard, cursor, keys, conditions   | Espanso, TextExpander, Alfred, Raycast, Typinator, Text Blaze      | Have: templates                                                            |
| Choice among several texts                            | Espanso, PhraseExpress                                             | Have: `alternatives`                                                       |
| Form that asks for values                             | Espanso, TextExpander, aText, Typinator, PhraseExpress, Text Blaze | **Missing K1**                                                             |
| Bold, links or a picture in a text                    | aText, TextExpander, Espanso, Alfred                               | **Missing K2**                                                             |
| Trigger that is a pattern (regex)                     | Espanso, Typinator                                                 | **Missing K3**; the filters of a template have patterns                    |
| Window that searches the texts                        | all                                                                | Have                                                                       |
| By application, off in one, only in another           | TextExpander, Espanso, Alfred, Raycast                             | Have: `disabled_apps`, `personal_only_apps`                                |
| Script                                                | Espanso, TextExpander, Typinator, aText                            | Have                                                                       |
| Backspace gives back                                  | Espanso                                                            | Have                                                                       |
| Import from the others                                | Typinator, Raycast, Rocket Typist                                  | Have: 17 formats                                                           |
| « This text had an abbreviation »                     | Circut                                                             | Have: `reminder_mode`                                                      |
| Time saved                                            | TextExpander, Circut                                               | Have for each family, in the statistics                                    |
| Packages to download                                  | Espanso (Hub)                                                      | **Missing K4**: a shared folder of texts, without an account               |
| Texts shared by a team, synchronization               | TextExpander, Typinator, Text Blaze, Alfred, Raycast               | Refused: an account. A folder of the user's own cloud: backups, being made |
| Correction of common mistakes                         | AutoHotkey, Typinator, aText                                       | Have, and grammar                                                          |

## Computers: keys

| Feature or setting                                              | Who                                           | Ours                                                                  |
| --------------------------------------------------------------- | --------------------------------------------- | --------------------------------------------------------------------- |
| Two roles, home row, other hand, quick tap, tap dance, one-shot | Kanata, QMK, ZMK, keyd, Karabiner             | Have                                                                  |
| Any key changed, on every keyboard                              | Karabiner, PowerToys, Kanata, keyd            | In part: a fixed list on all keyboards, any key on one (macOS, Linux) |
| One keyboard apart, on Windows                                  | AutoHotkey, in part                           | O5 of the first table                                                 |
| Several layers                                                  | Kanata, QMK, ZMK, keyd, xremap, Karabiner     | **Missing K5:** one layer of navigation                               |
| Two letters pressed together                                    | Kanata, QMK, ZMK, keyd, Karabiner             | **Missing K6:** modifiers only                                        |
| Keys by application                                             | Karabiner, xremap, PowerToys, BetterTouchTool | **Missing K7** for the two roles; shortcuts and hotstrings have it    |
| Leader key and sequences                                        | QMK, Kanata                                   | Have: `shortcuts/engine/sequences`                                    |
| Shift at once for a click                                       | QMK, ZMK, Karabiner                           | To check with its owner: no trace under that name                     |
| Mouse driven by the keys                                        | QMK, Kanata, Karabiner                        | In part: clicks, wheel, center. The pointer moved by the keys: **K8** |
| Buttons of the mouse changed                                    | Karabiner, BetterTouchTool, AutoHotkey        | **Missing K8**                                                        |
| Keyboard of the laptop off when another is plugged in           | Karabiner                                     | **Missing K9**                                                        |
| Accents by a held letter                                        | PowerToys (Quick Accent), macOS               | C5 of the first table                                                 |
| Shortcuts of the application shown                              | PowerToys (Shortcut Guide)                    | Other form: the map of our own keys                                   |
| Keys pressed shown on the screen, for a video                   | KeyCastr, Keyviz, Carnac                      | **Missing K11**                                                       |

## Computers: around the keyboard

| Feature or setting                                                                           | Who                                               | Ours                                                                              |
| -------------------------------------------------------------------------------------------- | ------------------------------------------------- | --------------------------------------------------------------------------------- |
| History of the clipboard                                                                     | Alfred, Raycast, PowerToys                        | Have                                                                              |
| Paste without formatting                                                                     | PowerToys, Raycast                                | Have: `paste_plain`                                                               |
| Paste as Markdown, JSON or a file                                                            | PowerToys (Advanced Paste)                        | **Missing K10**                                                                   |
| Emojis and signs, GIFs                                                                       | Raycast, Alfred, PowerToys                        | Have, being finished                                                              |
| Text read on the screen, color picked                                                        | PowerToys, Raycast                                | Have: `ocr_screenshot`, `pick_color`                                              |
| Windows moved, always on top                                                                 | PowerToys, Raycast, BetterTouchTool               | Have: halves, quarters, center, screens                                           |
| Workflows, with waits, pictures, conditions                                                  | Keyboard Maestro, Alfred, Raycast, Power Automate | Have                                                                              |
| Gestures of the touchpad                                                                     | BetterTouchTool, Touchégg                         | Have                                                                              |
| Statistics of the keys                                                                       | WhatPulse                                         | Have                                                                              |
| Dictation, notes, translation, AI, reading aloud                                             | Raycast, Grammarly, LanguageTool                  | Have; the texts stay on the computer when the model does                          |
| Computer kept awake                                                                          | PowerToys (Awake), Raycast                        | Other form: `activity_simulation`                                                 |
| Search of files and applications, bookmarks, contacts, calendar                              | Alfred, Raycast, PowerToys Run                    | **To decide:** another trade than the keyboard; Windows, macOS and Linux have one |
| Areas for windows, one mouse for several computers, names of files changed in number, rulers | PowerToys                                         | **To decide**, the same                                                           |

## What is missing, by use against work

« Hours » are those of a session, for both phones or the three computers, tests included. Every rule goes in the shared
data first, and both phones replay the same cases.

| No.           | What                                                           | Use  | Hours | Risk for typing                                                        |
| ------------- | -------------------------------------------------------------- | ---- | ----- | ---------------------------------------------------------------------- |
| M1            | Space always writes the middle suggestion                      | high | 2     | high when on, so off at first                                          |
| M6            | All the accents on a long press; the accents shown on the keys | high | 3     | none                                                                   |
| M15           | Slide down to hide, ready-made undo and redo, pinch            | high | 3     | low: two fingers may be fast typing                                    |
| M16           | An action for Space held, slid up or down                      | high | 3     | low; the cursor stays as it is                                         |
| M24           | Emojis: one tone for all, their size, `:cat`, text faces       | high | 4     | low: `:cat` waits for a tap                                            |
| M2            | A space by itself after a sign                                 | high | 5     | high: addresses, decimals, times, faces and French signs; off at first |
| M8, M9        | Words of the system and of a file; from another keyboard       | mid  | 5     | low                                                                    |
| M5            | Digits as a pad beside the signs, on the page ?123             | low  | 4     | none                                                                   |
| M3            | Several drawn words without lifting                            | mid  | 6     | middle: Space crossed by accident                                      |
| M11           | Button « Learn nothing »                                       | mid  | 2     | none                                                                   |
| M4            | Size by dragging the edges                                     | mid  | 5     | none                                                                   |
| M10           | Page to move and select                                        | mid  | 5     | none                                                                   |
| M19           | Bottom row, small signs and thin row of digits: their sizes    | mid  | 3     | none                                                                   |
| M7, M12, M13  | Capitals left alone, lock kept, signs in the bar               | low  | 4     | low                                                                    |
| M20, M21, M22 | Picture moved, font of a file, text of Space, no drawing       | low  | 6     | none                                                                   |
| M14, M17, M18 | Line of a drawn word, circles, volume keys                     | low  | 5     | middle for the circles                                                 |
| M23, M25      | Files in the clipboard, decorated letters                      | low  | 6     | none                                                                   |
| K1            | Forms                                                          | high | 8     | none: a window opens                                                   |
| K10           | Paste as Markdown, JSON or a file                              | mid  | 5     | none                                                                   |
| K6            | Two letters together                                           | mid  | 8     | high: it delays the letters; better in the Rust engine                 |
| K5, K7        | More layers, keys by application                               | mid  | 12    | middle; better in the Rust engine                                      |
| K2            | Bold and pictures in a text                                    | mid  | 8     | none                                                                   |
| K9            | Keyboard of the laptop off                                     | low  | 4     | the user could be left without a keyboard: a way back is needed        |
| K8            | Mouse by the keys, buttons changed                             | low  | 8     | none                                                                   |
| K4            | Texts to download                                              | low  | 6     | a text of a stranger may hold a script: to be refused                  |
| K11           | Keys pressed shown on the screen                               | low  | 6     | a password must never show                                             |
| K3            | Triggers by a pattern                                          | low  | 10    | high for speed: each key would try every pattern                       |

## Sources

All read on 31 December 2026.

- **SwiftKey:** the help of <https://support.microsoft.com/en-us/swiftkey>, 32 articles.
- **Gboard:** <https://support.google.com/gboard/>, 16 articles, for Android and iOS.
- **iOS keyboard:** the chapter « Enter, select, and revise text » of <https://support.apple.com/guide/iphone/>, iOS 27.
- **Samsung Keyboard:** <https://www.samsung.com/us/support/answer/ANS10001592> and
  [the page of its features](https://www.samsung.com/latin_en/support/mobile-devices/how-to-find-the-useful-features-of-the-samsung-keyboard-on-your-galaxy-phone/).
- **HeliBoard 4.2, FlorisBoard 0.5.2, AnySoftKeyboard 1.13, Unexpected Keyboard 2.2.1:** the settings in their published
  source, from <https://f-droid.org/packages/>. Facts only: no code was copied.
- **FUTO Keyboard:** <https://docs.keyboard.futo.tech/print.html> and the names of its settings in its public source.
- **Grammarly:** <https://apps.apple.com/app/id1158877342> and <https://www.grammarly.com/mobile/android>.
- **Typewise:** <https://apps.apple.com/us/app/id1470215025>. Its own site says it is a keyboard no more.
- **Computers:** the `competitors.json` of each package, checked on 21 to 24 December, with
  <https://learn.microsoft.com/en-us/windows/powertoys/>, <https://manual.raycast.com/llms.txt>,
  <https://www.alfredapp.com/help/features/>, <https://espanso.org/docs/matches/basics/>,
  <https://ergonis.com/typinator/features> and <https://karabiner-elements.pqrs.org/docs/>.
- **Reviews of users:** [keyboard-reviews.md](https://github.com/adrienm7/ergopti/blob/android-actions-rest/apps/ergoptia/docs/research/keyboard-reviews.md).

What could not be read, so what may be missing here:

- **Fleksy:** its site could not be reached from here, and its pages in both stores answered « not found ». Only an
  [article of 2014](https://www.macrumors.com/2014/12/17/fleksy-gains-new-extensions/) was read.
- **Samsung:** no page lists every setting. High contrast, custom symbols, the delay of the long press and the
  modules of Good Lock were found on none of them.
- **SwiftKey and Gboard:** their code is closed. A setting that no article names is not in the tables.
- Raycast and Alfred: the lists of features, not each page.

`feature-gaps.md` (21 December) is out of date for three lines: quick tap, tap dance and leader key exist now.
