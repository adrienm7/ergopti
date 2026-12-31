<!-- apps/ergoptia/docs/research/ios-parity.md -->

# The iOS keyboard beside the Android one

Every feature of the Android keyboard (its sources and the pages of settings both phones share), and what iOS does
of it. **Has**: the same, from the same data. **Apple's**: iOS does it by itself. **Missing**: possible, not written yet.
**Impossible**: iOS gives no means, with the source. What iOS allows is studied in [ios-keyboard.md](ios-keyboard.md).

Each setting of the shared pages is either on iOS or named with its reason in
[`data/settings.toml`](../../src/ios/data/settings.toml): the build stops at one that is in neither place, so this table
tells the features and that file the settings.

## Keys and layers

| Android                                                          | iOS        | How, or why not                                                                                                       |
| ---------------------------------------------------------------- | ---------- | --------------------------------------------------------------------------------------------------------------------- |
| Layouts of the library, dead keys, layers, `★`                   | has        | the files of the Android build                                                                                        |
| Shapes: compact, ISO, ANSI, column keyboards                     | has        |                                                                                                                       |
| Boards of big keys, groups of letters found by the words         | has        | the files and the cases of Android ([boards](../../../../packages/features/touch-keyboard/docs/boards.md))            |
| Morse, braille, drawn letters, loops, chords                     | has        | the same ([ways](../../../../packages/features/touch-keyboard/docs/ways.md)); the training of the gestures is missing |
| Writing with one button                                          | has        | the button is the keys on the screen; iOS gives a keyboard no key of a switch ([Apple][controller])                   |
| Row of digits, last column, middle key, digits under the letters | has        |                                                                                                                       |
| Side columns, the key of the layout left of 1                    | has        | `before`, « La touche à gauche du 1… »                                                                                |
| Bottom row and keys between the hands of the user's choice       | has        | the row is arranged by touch; the keys between the hands are chosen among the models                                  |
| Page of signs, number pad, order of its digits, its size         | has        | telephone fields get Apple's pad ([Apple][interface])                                                                 |
| Code just copied, offered in a field of numbers                  | has        | with full access only; also taken out of a longer message                                                             |
| Digits of a secret code in another order each time               | impossible | iOS puts its own keyboard in such a field ([Apple][interface])                                                        |
| Shapes and letters of the number pad                             | has        |                                                                                                                       |
| Tools beside the number pad                                      | missing    |                                                                                                                       |
| Settings of the shape apart for a wide screen                    | missing    | the sizes are apart; the shape is one for all screens, the split aside                                                |
| Layer kept while its key is held                                 | has        |                                                                                                                       |
| Backspace that deletes forward on Shift                          | has        | and what the other keys that write nothing do on each layer; none selects, which iOS lets no keyboard do              |
| Changing one key of a layout, importing a layout                 | has        | the files of macOS and those of the library; the same names on both phones, for a backup                              |
| Row of Ctrl, Alt and Escape                                      | impossible | a keyboard inserts text, it sends no key ([Apple][text])                                                              |
| Keys of a Bluetooth or USB keyboard                              | impossible | they never reach a keyboard extension ([Apple][controller])                                                           |
| Learning where the fingers fall                                  | missing    | the likely letter already widens the areas                                                                            |

## Size and place

| Android                                                 | iOS     | How, or why not                                                                                                                               |
| ------------------------------------------------------- | ------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| Height, width, position, margins, gaps, size of letters | has     | a value for each way of showing it: narrow, two hands, whole; a phone on its side, an iPad or the inner screen of a foldable may have its own |
| The same apart on a screen on its side                  | has     | each follows the upright one until it is changed                                                                                              |
| One hand, at the left or at the right                   | has     | the strip beside the keys has its own touches; the `stand` key opens and closes it                                                            |
| Floating keyboard                                       | Apple's | pinch the keyboard of an iPad; ours then gets a narrow width. None on an iPhone                                                               |
| Keyboard cut in two, its gap                            | has     |                                                                                                                                               |
| Margins of the keys between the hands                   | missing |                                                                                                                                               |
| Bar under the letters, height of the bar                | has     |                                                                                                                                               |
| No bar at all, name of the layout in it                 | has     | a page over the keys keeps the bar, which leads back to the letters                                                                           |
| Choosing the buttons of the bar                         | missing |                                                                                                                                               |

## Look

| Android                                     | iOS        | How, or why not                                                                                 |
| ------------------------------------------- | ---------- | ----------------------------------------------------------------------------------------------- |
| Themes, light, dark, following the system   | has        | one of its own for the dark mode; shared as a text both phones read                             |
| Own colors, ready sets, accents             | has        | a text the user made unreadable moves to the nearest shade that reads                           |
| Colors of the wallpaper                     | impossible | iOS tells no application the colors of its wallpaper                                            |
| Styles, edges, relief, corners, star, Enter | has        | and the shape and the motion of the keys                                                        |
| Font of the keys                            | has        | the nearest of iOS for each name                                                                |
| Picture behind the keys                     | has        | a picture, made small by the application; an animated one or a video would take too much memory |

## Writing

| Android                                                  | iOS        | How, or why not                                                                                                                                                                                             |
| -------------------------------------------------------- | ---------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Hotstrings, own ones, Backspace that takes them back     | has        | the cases of the web engine                                                                                                                                                                                 |
| Space after `★` and after a suggestion                   | has        | the shared cases, on at first                                                                                                                                                                               |
| Two spaces for a period, capital of a sentence           | has        |                                                                                                                                                                                                             |
| Capitals left out after « etc. », and those refused once | has        | the same rules and titles                                                                                                                                                                                   |
| Names of sites, files and users kept as typed            | has        |                                                                                                                                                                                                             |
| A letter typed back twice is meant                       | has        |                                                                                                                                                                                                             |
| « Laisser mon texte tranquille »                         | has        | a button of the bar, until the keyboard closes                                                                                                                                                              |
| Case of a word with Shift                                | has        |                                                                                                                                                                                                             |
| A sign around the selection                              | has        | the shared cases; the text cannot stay selected ([Apple][text])                                                                                                                                             |
| Other changes of a selection, `★` that makes a hotstring | missing    |                                                                                                                                                                                                             |
| Select a word, a line, everything                        | impossible | a keyboard moves the cursor and cannot select ([guide][guide])                                                                                                                                              |
| Suggestions, correction, next letter, emojis of a word   | has        | French and English                                                                                                                                                                                          |
| Correcting some languages only, spelling of a country    | has        | English and French                                                                                                                                                                                          |
| Coarse words hidden                                      | has        | the shared lists                                                                                                                                                                                            |
| German, Spanish, Italian, Portuguese, Dutch              | missing    | the size of the application                                                                                                                                                                                 |
| Result of a sum                                          | has        |                                                                                                                                                                                                             |
| Words drawn with a finger                                | has        |                                                                                                                                                                                                             |
| Learned words, the next word, `★` or Space to take one   | has        | the application shows them with full access only, and the keyboard does what is asked there when it opens; a long press on an offer forgets it without                                                      |
| The end of a learned word in gray in the text            | impossible | the bar shows it, with the key that writes it: a keyboard draws only in its own view, « near the insertion point » nothing ([Apple][guide])                                                                 |
| Typing statistics: keys, speed, errors, time             | has        | numbers alone; the application shows them with full access only                                                                                                                                             |
| Widgets of the home screen                               | has        | the list of both phones but the applications, the dictation and the choice of the keyboard; the numbers with full access only; also on the lock screen, and three buttons in the Control Center from iOS 18 |
| Names of the contacts                                    | has        | given by iOS without access to the contacts                                                                                                                                                                 |
| Names of the applications, settings for one application  | impossible | iOS tells a keyboard neither ([Apple][controller])                                                                                                                                                          |
| Addresses recognized and offered                         | has        | the shared stories; in a text one stands behind the words                                                                                                                                                   |
| Undo                                                     | has        | the last replacement and its return; iOS gives no keyboard the undo of the application                                                                                                                      |
| Prediction by a model                                    | missing    | memory                                                                                                                                                                                                      |
| Spell checker for the other applications                 | impossible | iOS has its own and lets none be added                                                                                                                                                                      |
| Password fields, codes from messages                     | Apple's    | the system keyboard takes over ([Apple][interface])                                                                                                                                                         |

## Pages over the keys

| Android                                                          | iOS        | How, or why not                                                                                                                                                  |
| ---------------------------------------------------------------- | ---------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Emojis: groups, search, most used, skin tones                    | has        | the search and its order are the same                                                                                                                            |
| Layouts: search, filter, sort by the analysis                    | has        | over the keys and in the application                                                                                                                             |
| Copied texts: search, pins, every limit, three ways to show      | has        | with full access only ([Apple][open]); a copy is seen when the keyboard opens; pinned ones have a name that offers them, and an order                            |
| Parts of a copy, several copies together, links without trackers | has        | the rules of the shared file and the cases of Android                                                                                                            |
| Groups of copies, a copy changed or shared                       | missing    |                                                                                                                                                                  |
| Copied pictures, their limits                                    | has        | kept in the keyboard; none may insert one ([guide][guide]), so a tap puts it back among the copies of iOS, ready to paste                                        |
| Private copies kept for a time, encrypted                        | has        | those an application marks as managers of passwords do ([convention][concealed]); they leave when the keyboard opens next, since iOS runs none in the background |
| Copies of private windows, passwords typed                       | impossible | iOS tells no keyboard that a window is private, and puts its own in the fields of passwords ([Apple][interface])                                                 |
| Application a text was copied from                               | impossible | iOS does not tell ([Apple][clipboard])                                                                                                                           |
| Screenshots, GIFs                                                | impossible | a keyboard inserts text only ([guide][guide])                                                                                                                    |
| Settings opened from the keyboard                                | impossible | it may open no application but the system settings ([Apple][review])                                                                                             |

## Touches, voice, access

| Android                                                | iOS     | How, or why not                                                                                                           |
| ------------------------------------------------------ | ------- | ------------------------------------------------------------------------------------------------------------------------- |
| Slides on a key, long press, slide on Space            | has     | the signs of a long press are chosen key by key, and the usual ones come first on request                                 |
| Backspace held by words, its speed, its slide          | has     | the same steps; what an application shows of its text is all that a slide can read                                        |
| Keys of a site or of an address beside Space           | has     | a long press on « .com » gives other endings                                                                              |
| Enter that says what it does                           | has     | the sign and the name; Android writes a new line with a long press, and iOS gives a keyboard one character for both       |
| Letters back after a sign                              | has     |                                                                                                                           |
| Wider aim during a walk                                | has     | off at first; reads the accelerometer while the keyboard is open                                                          |
| Gestures of several fingers                            | has     | the same moves and actions, but for those that iOS lets no keyboard do and a text of the user's own                       |
| Sound of the keys                                      | has     | Apple's click, when iOS has it on ([Apple][click])                                                                        |
| Vibration                                              | has     | with full access only, as developers report: to feel on a real iPhone                                                     |
| Dictation                                              | Apple's | no microphone for a keyboard ([Apple][open]); the key of iOS stays                                                        |
| Reading aloud                                          | has     | the voices of iOS; the text that iOS shows around the cursor when nothing is selected                                     |
| Screen reader                                          | has     | each key, its layer and its state; the pages say their titles and their actions                                           |
| Doing less while the battery is low                    | has     | or in the low power mode of iOS                                                                                           |
| Settings: search, rare ones apart, ready-made profiles | has     | the pages, the profiles and the words are those of the shared data                                                        |
| Backup                                                 | has     | one file for both phones: what one lacks is kept for the other; what a file, a profile or a reset changes is shown before |

## Full access

Nothing that types needs it. It gives the copied texts, Copy, Cut and Paste, the vibration, and the typing statistics
and the learned words to the application. Without it iOS lets the
keyboard write only in its own folder: what is chosen over the keys (the layout, the hand, the skin tones) stays there, so
the application does not show it and a backup does not hold it.

[interface]: https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface
[text]: https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards
[open]: https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard
[guide]: https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html
[review]: https://developer.apple.com/app-store/review/guidelines/#extensions
[clipboard]: https://developer.apple.com/documentation/uikit/uipasteboard
[controller]: https://developer.apple.com/documentation/uikit/uiinputviewcontroller
[concealed]: https://nspasteboard.org
[click]: https://developer.apple.com/documentation/uikit/uidevice/1620050-playinputclick
