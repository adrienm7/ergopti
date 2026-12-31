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
- Memory decides the design: the word data are mapped from the file, not copied (section 4).

## 4. One engine or two

The word engine is 1,700 lines of Java, the hotstring engine 220. Three ways to have them on iOS, tried on 26 December
2026 with the French and English data, on a 4-core Linux machine: an iPhone will give other times, in the same order.

|                                                | Swift port                                      | Java translated by J2ObjC                                                       | One core in Rust                                                 |
| ---------------------------------------------- | ----------------------------------------------- | ------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| What was tried                                 | the whole word engine                           | nothing ran: see below                                                          | opening the data and ranking the endings of a prefix             |
| Same answers as Java                           | 154 recorded ones and 5,169 more, no difference | expected, since it is the same source                                           | not tried                                                        |
| Opening two languages                          | 0.9 ms                                          | at best Java's: 222 ms here                                                     | 8 ms (reads the file instead of mapping it)                      |
| Memory it owns                                 | 0.5 MB                                          | at best Java's: 13 MB                                                           | 9.3 MB, 0.5 MB if mapped                                         |
| One key: suggestions, next letters, correction | 0.12 ms median, 1.3 ms at the 99th percentile   | not measured                                                                    | not measured                                                     |
| Size added to the app                          | 0.3 MB of code; Swift itself is part of iOS     | the Java library linked in: several MB, to measure                              | 0.3 MB for each processor                                        |
| Kept working by                                | the recorded cases, replayed by both engines    | Google; version 3.1 has no ready-made archive, it is built from source on a Mac | us, plus a Rust toolchain in the Android, iOS and desktop builds |

The Swift figures come from the form of the data more than from the language. The app is built with an image of each
vocabulary, already numbered and sorted (3.6 MB in English, 5.8 MB in French), that the keyboard maps. Such pages belong
to the file: the system does not count them as the keyboard's own memory and takes them back when it needs them. A
translated Java engine reads, sorts and copies everything each time the keyboard's process starts.

**Recommendation: the Swift port**, held to the recorded cases of `context.cases.json` by the same check as the Java
engine, and the web engine's answers for hotstrings. J2ObjC would bring Java's memory where memory is what we lack. One
core would be right if the desktop engines moved to it too; they are AutoHotkey and Lua, and moving them is a project of
its own. The image is a useful step towards it: Android could map the same file, and save its 222 ms.

Not proven here: any figure on an iPhone, and the size of a J2ObjC build.

## 5. Settings described once

The computers already have this description: a feature, its type and its default live in
[`manifest.toml`](../../src/common/settings/data/features/manifest.toml), and its row in
[`menu.toml`](../../src/common/menu/data/menu.toml), which `npm run build:menu` compiles into the JSON the three
drivers draw. The phones should read the same grammar rather than a second one. What it lacks for them:

| Addition                                                       | Why                                                     | Example                                           |
| -------------------------------------------------------------- | ------------------------------------------------------- | ------------------------------------------------- |
| `android` and `ios` in `platforms`                             | each row says where it exists, and `reason_key` why not | dictation: `["android"]`, the reason shown on iOS |
| `type = "int"` drawn as a slider: `min`, `max`, `step`, `unit` | heights, margins, durations                             | `hold_ms`: 150 to 800 by 25                       |
| `needs = ["full_access"]`                                      | iOS grays the row and leads to the switch               | clipboard history                                 |
| `scope = "screen"`                                             | one value for a narrow screen, two for a wide one       | height, split, bottom row                         |
| `family = "touch"`                                             | the desktop menus skip these features                   |                                                   |

A feature and its row would read:

```toml
[[features.touch]]
id = "hold_ms"
type = "int"
default = 300
min = 150
max = 800
step = 25
unit = "ms"
description_key = "touch.hold"
platforms = ["android", "ios"]

[[menu.touch_press]]
type = "slider"
path = "touch.hold_ms"
```

What a row opens that is no plain value (the layout list, the theme editor, the bottom row editor) stays a `list` or a
`command` whose screen each platform draws. The iOS app follows this from the start with its own file; Android moves to
it when its owner decides. The names already stored on phones are kept through a `stored_as` key, so that nobody loses
a setting.

## 6. A physical keyboard

Read on 27 December 2026. **Apple** and **documentation** mark a page that was read; **reported** marks what
developers wrote on Apple's forums, seen as search extracts only because the site refused to serve the threads.

| Question                                   | Answer                                                                                                                                                                                                      | Source                                                            |
| ------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| Do its keys reach a keyboard extension?    | Nothing says they do: the system sends key presses to the responder chain « of the active app », and the class of the extensions names no hardware keyboard. `pressesBegan` is reported never called there. | [Apple][presses], [the class][controller]; [reported][forum-keys] |
| Is our keyboard shown beside it?           | Reported impossible to switch to while such a keyboard is in use. To measure.                                                                                                                               | [reported][forum-shown]                                           |
| Can our own app read its keys?             | Yes, in its own views, press and release. A page to try layouts or to train is possible there, and nowhere else.                                                                                            | [Apple][presses]                                                  |
| Can the user change its layout?            | Yes, for one of Apple's, by language: Settings, General, Keyboard, Hardware Keyboard.                                                                                                                       | Apple, [iPad][ipad-layout] and [iPhone][iphone-layout]            |
| Can an app supply a layout, as on Android? | No interface for it was found. To confirm on each new version.                                                                                                                                              | absent from the pages above                                       |
| Can the modifiers change?                  | Yes on iPad, Command and others such as Caps Lock, each to an action of Apple's list. No second role when held.                                                                                             | [Apple][ipad-modifiers]                                           |
| Can the keyboard itself do it?             | A programmable one can hold tap-hold keys and layers: QMK and ZMK describe a key that is a modifier when held.                                                                                              | documentation, [QMK][qmk-tap], [ZMK][zmk-tap]                     |
| Can its firmware write any sign?           | Not by itself: QMK lists a Unicode method for macOS, Linux, Windows and Emacs, none for iOS. It writes what the chosen Apple layout has.                                                                    | documentation, [QMK][qmk-unicode]                                 |

What follows:

- Our layouts, hotstrings, corrections and suggestions cannot serve a physical keyboard on iOS. The app should say so
  rather than show a setting that does nothing.
- The one path for a layout is a programmable keyboard: letters moved in its firmware, over an Apple layout that has the
  signs. Hotstrings stay out of reach there. Generating such firmware files from the library is a separate project.
- To measure on a real iPad: whether the extension can stay on the screen beside a keyboard, and which layouts Apple
  offers for French.

## 7. Without a paid account

Read on 29 December 2026, to let someone try the keyboard before any store: a free Apple account signs the app for
its own devices, through SideStore, AltStore or Sideloadly. **Read** means in their public source, at the commit linked.

| Question                          | Answer                                                                                                                                                                                                              | Source                                                                    |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| How long, how many?               | 7 days for a signature, 3 apps on a device, 3 devices, 10 App IDs that end after 7 days. The app, its keyboard and its widgets take three App IDs.                                                                  | [Apple][free]                                                             |
| Do extensions count among the 3?  | Only below iOS 13.5, by their source (`activeAppLimitIncludesExtensions`): not for us, who start at iOS 16. Both offer to remove the extensions, which here are the keyboard and the widgets. Their own app counts. | read, [AltStore][alt-extensions], [SideStore][side-extensions]            |
| May a free account share a group? | Yes: App Groups is ticked in the column of accounts without a membership.                                                                                                                                           | [Apple][capabilities]                                                     |
| And hold a keyboard?              | No capability is named for it, so none is refused. To try on a real device.                                                                                                                                         | absent from [Apple][capabilities]                                         |
| Where are the rights read?        | In the signature of each program. A build without any would lose the group and nobody would be told: ours carries a signature without identity that holds them.                                                     | read, [AltStore][alt-group], [SideStore][side-group]                      |
| What becomes of the group?        | The identifier of the team is added at its end, by both.                                                                                                                                                            | read, [AltStore][alt-group], [SideStore][side-group]                      |
| How does the app learn its name?  | AltStore writes `ALTAppGroups` in each Info.plist. SideStore, at this commit, does not. Its signer leaves `embedded.mobileprovision` in the app and in the extension, which names the groups.                       | read, [AltStore][alt-info], [SideStore][side-info], [its signer][altsign] |
| What does Sideloadly do?          | Not known: its source is closed and its pages do not speak of groups. The profile, which iOS needs, should name them.                                                                                               | [its questions][sideloadly]; to try                                       |
| And without a group?              | iOS answers nil for a group the app has no right to. The keyboard then types with its first settings, and the app says that its settings do not reach it.                                                           | [Apple][container]                                                        |

`SharedGroup` chooses the group from these places. It refuses one without our name in it: other applications could read
what the keyboard writes there. Nothing here was tried on a device yet.

[create]: https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard
[open]: https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard
[interface]: https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface
[text]: https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards
[guide]: https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html
[review]: https://developer.apple.com/app-store/review/guidelines/#extensions
[clipboard]: https://developer.apple.com/documentation/uikit/uipasteboard
[dictation]: https://developer.apple.com/documentation/uikit/uiinputviewcontroller/hasdictationkey
[controller]: https://developer.apple.com/documentation/uikit/uiinputviewcontroller
[presses]: https://developer.apple.com/documentation/uikit/handling-key-presses-made-on-a-physical-keyboard
[forum-keys]: https://developer.apple.com/forums/thread/650883
[forum-shown]: https://developer.apple.com/forums/thread/766595
[ipad-layout]: https://support.apple.com/guide/ipad/choose-an-alternative-keyboard-layout-ipad191d26a9/ipados
[iphone-layout]: https://support.apple.com/guide/iphone/choose-an-alternative-keyboard-layout-iph3814bb7d5/ios
[ipad-modifiers]: https://support.apple.com/guide/ipad/use-shortcuts-ipaddf61a0c2/ipados
[qmk-tap]: https://docs.qmk.fm/mod_tap
[qmk-unicode]: https://docs.qmk.fm/features/unicode
[zmk-tap]: https://zmk.dev/docs/keymaps/behaviors/hold-tap
[free]: https://developer.apple.com/support/compare-memberships/
[capabilities]: https://developer.apple.com/help/account/reference/supported-capabilities-ios
[container]: https://developer.apple.com/documentation/foundation/filemanager/containerurl(forsecurityapplicationgroupidentifier:)
[alt-extensions]: https://github.com/altstoreio/AltStore/blob/56854e66fef2eac32dad88dcbad1dc131d430e60/AltStore/My%20Apps/MyAppsViewController.swift#L1214-L1227
[alt-group]: https://github.com/altstoreio/AltStore/blob/56854e66fef2eac32dad88dcbad1dc131d430e60/AltStore/Operations/FetchProvisioningProfilesOperation.swift#L385-L442
[alt-info]: https://github.com/altstoreio/AltStore/blob/56854e66fef2eac32dad88dcbad1dc131d430e60/AltStore/Operations/ResignAppOperation.swift#L126-L128
[side-extensions]: https://github.com/SideStore/SideStore/blob/a6cb0e7b5cbe8ab5feef2a357dc9a6bdd6ad5aa0/SideStore/Handlers/PipelineHandler.swift#L104-L121
[side-group]: https://github.com/SideStore/SideStore/blob/a6cb0e7b5cbe8ab5feef2a357dc9a6bdd6ad5aa0/SideStore/Core/Operations/PipelineOperations/FetchProvisioningProfilesOperation.swift#L302-L454
[side-info]: https://github.com/SideStore/SideStore/blob/a6cb0e7b5cbe8ab5feef2a357dc9a6bdd6ad5aa0/SideStore/Core/Operations/PipelineOperations/ResignAppOperation.swift#L120-L190
[altsign]: https://github.com/SideStore/AltSign/blob/35b68f1aafaa038fd012b11d5acb71e6394c9c25/Sources/ALTSigner.swift#L101-L104
[sideloadly]: https://sideloadly.io/faq.html
