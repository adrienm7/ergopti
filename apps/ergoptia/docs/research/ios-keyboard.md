<!-- apps/ergoptia/docs/research/ios-keyboard.md -->

# What iOS allows our keyboard to do

Read on 26 December 2026, for an iOS version of the Android keyboard. **Apple** marks what Apple's documentation
states, with its link; **to measure** marks what it leaves unsaid, so nothing may be promised on it before a real iPhone
has answered. Apple's pages are quoted as they stood that day; the archived guide dates from iOS 8 and says so where it
is the only source.

Sources: [creating a custom keyboard][create], [open access][open], [the interface][interface],
[the text][text], [the archived guide][guide], [review guidelines][review] (4.4.1), [the clipboard][clipboard].

## 1. The limits

| Subject             | What holds                                                                                                                                                                                              | Source                                    |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| Memory              | The keyboard runs in its own process, which the system ends above a limit that differs between models. No figure is published. Developers report anything from 30 MB (2015) to more on recent versions. | [Apple][create]; to measure               |
| Microphone          | None. A key that dictates is impossible. iPhones with Face ID may show the system's own dictation key under the keyboard, as long as ours does not claim to have one.                                   | [Apple][open], [dictation key][dictation] |
| Password fields     | The system keyboard replaces ours while the field is in use.                                                                                                                                            | [Apple][interface]                        |
| Phone number fields | Same for the `phonePad` and `namePhonePad` types. The other number fields stay ours.                                                                                                                    | [Apple][interface]                        |
| Apps that refuse    | An app may forbid every keyboard but the system's; many banks do.                                                                                                                                       | [Apple][interface]                        |
| Network             | None without « full access ». We never ask the network anything.                                                                                                                                        | [Apple][open]                             |
| Full access         | A switch in the system settings. Without it, the keyboard reads the container it shares with its app but cannot write there; it keeps its own private folder. The keyboard must stay useful without it. | [Apple][open], [Apple][review]            |
| Clipboard           | Read and written with full access only, as developers report. Since iOS 14 the system announces a read of another app's text; since iOS 16 it may ask.                                                  | [Apple][clipboard]; to measure            |
| Screenshots         | The photo library needs full access, then the user's permission. The keyboard inserts text only: a picture can at best be copied, then pasted by the user.                                              | [archived guide][guide]                   |
| Height              | Ours to choose, with a constraint on the view. The width is the system's.                                                                                                                               | [Apple][interface]                        |
| Drawing             | Only inside the keyboard's own rectangle: the enlarged key of the top row must fit below its edge. Nothing floats over the app.                                                                         | [archived guide][guide]                   |
| Undo                | No access to the undo of the app, nor to its Cut, Copy and Paste menu.                                                                                                                                  | [archived guide][guide]                   |
| Selection           | The keyboard reads the selected text and moves the cursor by characters. It cannot select.                                                                                                              | [Apple][text], [archived guide][guide]    |
| Next keyboard       | A key for it is required whenever the system says it shows none of its own.                                                                                                                             | [Apple][create], [Apple][review]          |
| Other apps          | The keyboard may open the system settings and no other app. A key may not do something unrelated to typing.                                                                                             | [Apple][review]                           |
| Bluetooth keyboard  | No interface gives its keys to a keyboard extension.                                                                                                                                                    | absent from [the class][controller]       |

## 2. Each Android feature

Same: works as on Android. Different: the need is met in another way. Impossible: iOS gives no means.

| Android feature                                                 | On iOS     | Why, or how                                                                     |
| --------------------------------------------------------------- | ---------- | ------------------------------------------------------------------------------- |
| 800 layouts, import, search, sorting by performance             | same       | data of the repository, read by the app and the keyboard                        |
| Changing one key of a layout                                    | same       |                                                                                 |
| Layers, dead keys, `★`, keyboard shapes, last column, digit row | same       |                                                                                 |
| Bottom row, center and side columns of the user's choice        | same       | minus the buttons that are impossible below                                     |
| Side columns, margins, one hand, height, split keyboard         | same       | inside the system's width                                                       |
| Narrow and wide screens with their own settings                 | same       | the iPad and a phone on its side count as wide                                  |
| Floating keyboard                                               | different  | the iPad has the system's own; ours adapts to its width                         |
| Hotstrings: shipped, the user's own, undo with Backspace        | same       | the keyboard deletes and inserts                                                |
| Suggestions, correction, languages, next letter, touched word   | same       | same word data and same recorded cases                                          |
| Correcting around the cursor in a long text                     | different  | the app gives a part of the text, whose length is its choice: to measure        |
| Learned words and addresses                                     | different  | kept in the keyboard's private folder; the app shows them only with full access |
| No learning in private windows                                  | different  | iOS has no such sign; a switch pauses the learning                              |
| Number pad                                                      | same       | for number fields, except telephone ones                                        |
| Password fields                                                 | impossible | the system keyboard takes over                                                  |
| Emojis, skin tones, search, most used                           | same       | drawn with Apple's font                                                         |
| Themes, colors, transparent keys, still background              | same       | the app writes the picture, the keyboard reads it                               |
| Animated or video background                                    | different  | a still image first: decoding costs memory. To measure                          |
| Clipboard history                                               | different  | full access, and only while the keyboard is open                                |
| Source app of a copied text                                     | impossible | iOS does not tell                                                               |
| Last screenshot                                                 | different  | full access and photos; copies it, the user pastes                              |
| Copy                                                            | different  | copies the selection with full access                                           |
| Cut, paste                                                      | different  | full access; cut removes the selection it has just copied                       |
| Undo and redo keys                                              | different  | takes back what this keyboard has written since the field opened, nothing else  |
| Select a word, a line, everything                               | impossible | the keyboard cannot select                                                      |
| Arrows left and right, by word                                  | same       |                                                                                 |
| Arrows up and down, start and end of line                       | different  | computed from the visible text; approximate on wrapped lines                    |
| Dictation                                                       | impossible | no microphone; the system's key stays                                           |
| Reading aloud                                                   | different  | full access gives the speaker: to measure                                       |
| Gestures of several fingers, slides, long press                 | same       | the system keeps the bottom and side edges of the screen                        |
| Key sound                                                       | same       | Apple's own click, if the user has turned it on                                 |
| Vibration                                                       | different  | developers report it needs full access: to measure                              |
| Bluetooth or USB keyboard                                       | impossible | the keys never reach us                                                         |
| Settings opened from the keyboard                               | different  | the common ones inside the keyboard, the rest in the app, which the user opens  |
| Export and import of settings                                   | same       | through the Files app                                                           |
| Screen reader                                                   | same       | each key is an accessible element                                               |
| Private: no network permission                                  | different  | the system guarantees it only while full access is off                          |

## 3. What follows from it

- Everything that matters works with full access off: layouts, hotstrings, suggestions, themes. Full access is asked for
  the clipboard alone, and each feature that needs it says so.
- The app writes the settings and the keyboard reads them. What the keyboard learns stays in its private folder.
- Memory decides the design: the word data are mapped from the file, not copied.

[create]: https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard
[open]: https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard
[interface]: https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface
[text]: https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards
[guide]: https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html
[review]: https://developer.apple.com/app-store/review/guidelines/#extensions
[clipboard]: https://developer.apple.com/documentation/uikit/uipasteboard
[dictation]: https://developer.apple.com/documentation/uikit/uiinputviewcontroller/hasdictationkey
[controller]: https://developer.apple.com/documentation/uikit/uiinputviewcontroller
