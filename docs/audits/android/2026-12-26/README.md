# Android keyboard, audit before publication

- Audited commit: `d853e23b2329f8317523fcb05d66e80ecf9f1b8f` (version 0.21.1, code 38).
- Scope: `apps/ergoptia/src/android` and `packages/features/dictionary/src/android/engine`.
- The number pad, the GIF search and the full suggestion bar came later: see « Second look », at commit
  `80fe7b48900d6a385d34a8148669637c277448fb` (version 0.30). All the rest describes the first commit.
- Nothing was fixed here. Four exploitable flaws went to the maintainer's orchestrator in private. They are
  counted below and not described; do not publish before they are closed.

**Verdict: not ready to publish.** A key can erase text with no finger on it, a common touch crashes the keyboard,
the privacy page says something false, and Google Play refuses the target version.

The table counts both looks.

| Severity | Here | Reported in private |
| -------- | ---: | ------------------: |
| High     |    7 |                   1 |
| Medium   |   19 |                   3 |
| Low      |   15 |                   0 |

## Evidence

The class `EvidenceTest` of `evidence.md`, beside this file, holds 28 tests that assert the right behavior. All 28 fail on the audited
commit. **Test** below names one of them; **trace** means the finding comes from reading the code; **documentation**
means a rule of Android or of a store. Nothing was run on a phone: the tests use Robolectric with Android 14, and
the times were measured on a desktop Java machine, so a phone's own times are unknown.

To run them, build once with `npm run test:android`, then save the class, and from `apps/ergoptia/src/android` compile it against
`out/test-classes`, `out/classes` and the libraries of `tools/libraries.json`, and give `keyboard.EvidenceTest` to
`org.junit.runner.JUnitCore` with the two `robolectric` options of `tools/run-tests.cjs`. A fix moves its test to
`KeyboardTest`.

Paths are relative to `apps/ergoptia/src/android/src/keyboard`. The guarantees G1 to G5 are those of the skill
`adversarial-audit`: no crash, no missing effect, no race, no lag, truthful preview.

## High

### AND-01 A key goes on erasing with no finger down (G1)

- **Where:** `KeyboardView.java:1225` and `:1212`; `up` (`:1426`) and `stop` (`:1146`).
- **Scenario:** hold Backspace and touch it, or another repeating key, with a second finger; a wide thumb is enough.
  Lift both. The text goes on disappearing, even after the keyboard closes.
- **Cause:** one field, `repeat`, holds the repeating task. The second finger overwrites it without cancelling the
  first task, which nothing can cancel any more.
- **Evidence:** tests `eraseStopsWhenBothFingersLift` and `eraseStopsWhenTheKeyboardCloses`, 118 letters erased in
  five seconds.
- **Fix:** cancel the current task before assigning another, and tie each task to its finger.

### AND-02 A suggestion tapped while a letter is held crashes, or writes another one (G1, G5)

- **Where:** `KeyboardView.java:1159` to `:1172`.
- **Scenario:** type fast: the finger of the last letter is still down when another taps a suggestion.
- **Cause:** `down` first types the held letter, which replaces `tips`. It then looks for the tap in `tipBoxes`, still
  those of the last drawing, and uses that index in the new list. A shorter list throws; a longer one gives another
  word. `parts()` checks the size, `down` does not.
- **Evidence:** test `suggestionTappedWhileALetterIsHeld`, `IndexOutOfBoundsException`.
- **Fix:** keep each box with its `Tip`, find the one tapped before typing the held letter, and run that one or nothing.

### AND-03 The keys stop writing after a rotation during a search (G1, G2)

- **Where:** `Clavier.java:123` (`onCreateInputView`), `:242`, `:387`, `:1245`.
- **Scenario:** open the copied texts or the emojis, start a search, then turn or unfold the phone. The keys write in
  the page that is gone, and Enter crashes.
- **Cause:** `onCreateInputView` clears `list` and not `typing`, and `closeList` does nothing without `list`. Android's
  `resetStateForNewConfiguration` restarts the input with `restarting` true, which skips `onFinishInputView`. It also
  passes on what `getCurrentInputConnection()` returns, which is the page here, so `field()` may return it too.
- **Evidence:** test `rotationDuringASearchOfThePage`; the framework's part was read in the bytecode of Android 14.
- **Fix:** close the page, with `typing`, at the start of `onConfigurationChanged`, before `super`. Give the keys their
  target through a method of our own rather than by overriding `getCurrentInputConnection()`.

### AND-04 Google Play refuses the target version

- **Where:** `../../AndroidManifest.xml:3`, target 34.
- **Documentation:** since 31 August 2026 a new application must target Android 16, API 36, and the extension ended on
  1 November ([target API level](https://support.google.com/googleplay/android-developer/answer/11926878)).
- **Fix:** target 36, with the changes listed under « What API 36 changes for us ».

### AND-05 The privacy page says that nothing typed is recorded

- **Where:** `Reglages.java:1843`: « n’enregistre rien de ce qui est tapé ».
- **Facts:** by default the keyboard keeps the words typed and their pairs (`Learned.java:107`), the e-mail addresses
  (`Mails.java:81`), the emojis used, and the copied texts and screenshots for 30 days (`Clips.java:99`).
- **Documentation:** Play asks for accurate disclosure, and for a privacy policy both in the Play Console and in the
  application, whatever it collects ([User Data](https://support.google.com/googleplay/android-developer/answer/10144311)).
  The application has no policy, neither text nor link.
- **Fix:** say what is kept, where, for how long, and how to erase it; add the policy; make the Data safety form agree.
  Since the dictation sends the voice to another application, say so before the microphone is asked for.

### AND-06 A long copied text freezes the keyboard (G4)

- **Where:** `KeyboardView.java:652` (`cut`), called from `:950`; the text comes from `Clavier.java:673`.
- **Scenario:** copy an article, then open the keyboard in an empty field within a minute.
- **Cause:** the text is shortened one character at a time and measured each time, at every drawing. The work grows
  with the square of the length, and a copy may have 100,000 characters.
- **Evidence:** test `longCopiedTextIsDrawnQuickly`, about 550 ms for one drawing of 5,000 characters.
- **Fix:** cut the label to some 100 characters in `tips()`, and use `Paint.breakText`.

## Medium

### Privacy

**AND-07 A copy made in a private window is kept.** `Clips.java:245` checks passwords only, not
`IME_FLAG_NO_PERSONALIZED_LEARNING`. Test `copyInAPrivateFieldIsNotKept`. Fix: let `Place` say whether the field may
be learned from, and skip the copy when it may not.

**AND-08 Words are learned in fields that refuse suggestions.** `Clavier.java:202` looks at `learns` only, although
`plain` already knows about `TYPE_TEXT_FLAG_NO_SUGGESTIONS`. Such fields often hold recovery phrases, user names or
codes. Test `wordsOfAFieldWithoutSuggestionsAreNotLearned`. Fix: learn nothing there.

**AND-09 One-time codes stay 30 days.** `ClipKind.java:19` recognizes them, and `Clips.add` keeps them like any text.
Trace. Fix: offer a code in the bar, and drop it from the history after some minutes.

**AND-10 An address the cursor only touches is learned.** `tips()` puts the word at the cursor in `token`
(`Clavier.java:669`), and `remember()` saves it when the field closes. The settings speak of addresses already typed;
those of other people enter the list too. Test `addressUnderTheCursorIsNotLearned`. Fix: set `token` only in `type()`.

**AND-11 The dictation listens in password fields, and may change engine silently.** `speak()` refuses passwords,
`voice()` (`Clavier.java:996`) does not. When the phone's own engine lacks the language, `Dictee.java:143` starts
Android's default one, which may use the Internet, without a word. Test `dictationInAPassword`; trace for the engine.
Fix: refuse as `speak()` does, and ask before the first change of engine.

**AND-12 Private files may follow to a new phone.** On some makers' phones `allowBackup="false"` does not stop a
transfer from one device to another
([Android 12](https://developer.android.com/about/versions/12/behavior-changes-12)). The copied texts, the screenshots
and the learned words would go with it. Documentation. Fix: `dataExtractionRules` that exclude everything from
`device-transfer`, once the build knows this attribute (AND-04).

**AND-13 Deleted and expired copies stay on the disk.** `Clips.sweep()` runs only when the service starts, and `trim()`
only at a start or a save. A deleted screenshot therefore stays, and a text past its limit is still listed. Tests
`deletedScreenshotLeavesTheDisk` and `expiredCopiesLeaveTheDisk`. Fix: trim when the keyboard opens, and sweep once
the time to undo is over.

**AND-14 An unreadable history goes to the log, and its screenshots are deleted.** The message of `JSONException`
quotes the whole file (`Clips.java:140`, and `Learned.java:84` for the words). Then `sweep()` finds no line that names
a screenshot and deletes them all, pinned ones included. Tests `corruptedClipsStayOutOfTheLog` and
`corruptedClipsKeepTheScreenshots`. Fix: log the class of the error only, set the file aside, do not sweep after a
failed read, and call `fsync` before `renameTo`.

### Robustness

**AND-15 Space does nothing in a field for a name or an address.** `Mails.java:50` takes any hint that contains
« e-mail » for an address field, and `Clavier.java:291` swallows its spaces. « Jean Dupont » cannot be typed under
« Nom ou e-mail ». Test `spaceInAFieldThatAlsoTakesAName`. Fix: swallow the space only for the two e-mail input types.

**AND-16 A screenshot that cannot be read stops the application.** `Captures.thumb` (`:151`) catches `IOException`
only, on a thread of its own. `Clavier.capture` (`:901`) has the same gap for a `SecurityException`, once the
permission is withdrawn. Each change of the photo library also starts a thread, so a synchronization starts hundreds,
and the copy of the whole picture runs on the main thread. Test `screenshotStillBeingWritten`; trace for the rest. Fix:
one worker thread, one pending request, and « Capture illisible » for every failure.

**AND-17 A broken file stops the settings.** `Reglages.onActivityResult` (`:1926`) expects `IOException` and
`JSONException`. A `.keylayout` without `<layout>` gives `IndexOutOfBoundsException` (`Keylayout.java:76`), and deeply
nested JSON a `StackOverflowError`. A provider may also answer null or refuse. Tests `keylayoutWithoutLayoutIsRefused`
and `deepJsonIsRefused`. Fix: check the structure and the depth, and refuse the file with the message that exists.

**AND-18 A settings file is not checked before use.** `Backup.read` (`Backup.java:54`) applies what the file holds.
Trace. Fix: check every value against the choices of this version before applying any.

**AND-19 The history of copies has no limit of size.** It is written whole, on the main thread, at each copy
(`Clips.java:168`), and read whole at the start. Test `copiesHaveALimit`: a hundred long copies make 10 MB and about
60 ms each. Fix: a limit in number and in size, and a write off the main thread.

**AND-20 One letter asks the application 13 blocking questions (G4).** `before()` asks again each time, in `type`,
`tips` and `corrections`, then all over in `onUpdateSelection`. A slow application makes each letter wait for all of
them. `History.read` (`:69`) also fetches the whole text at each word, and only then refuses more than 20,000
characters. Test `questionsAskedToTheApplicationForOneLetter`. Fix: read the text once per event and pass it on, and
stop asking for the whole text of a field once it proved too long.

### Store and tests

**AND-21 The permission to see every photo will probably be refused by Play.** `READ_MEDIA_IMAGES` is reserved for
applications whose main function a system picker cannot serve
([policy](https://support.google.com/googleplay/android-developer/answer/16558241)). Offering the last screenshot is a
side function; the decision is Google's. With « Sélectionner des photos », Android also answers that everything is
allowed, then withdraws it
([Android 14](https://developer.android.com/about/versions/14/changes/partial-photo-video-access)), so the page can say
that captures work when they do not. Fix: leave the function out of the Play build, or replace it with the picker.

**AND-22 `npm run test:android` is red on this commit.** Its 74 tests pass, then the coverage fails: 72.5 % of the
lines for a floor of 78.7 %. `tools/run-tests.cjs` measures `keyboard.*` only, while the report also counts the word
engine, at 0 %. The keyboard alone has 82.1 %. Fix: add `ergopti.dictionary.*` to `includes`, then read the new share
before touching the floor.

## Low

| Id     | Finding and place                                                                                                                                           | Evidence                                      | Smallest fix                                |
| ------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------- | ------------------------------------------- |
| AND-23 | A late error of the engine starts the microphone again with the keyboard closed (`Dictee.java:139`)                                                         | `lateErrorDoesNotListenAgain`                 | Ignore an error while `on` is false         |
| AND-24 | A key pressed during the dictation replaces the words heard so far (`Clavier.java:273`)                                                                     | `keyDuringDictationKeepsTheWordsHeard`        | Finish the composing text first             |
| AND-25 | Reading aloud goes on after the keyboard closes (`Clavier.java:215`)                                                                                        | `readingStopsWithTheKeyboard`                 | Stop it there                               |
| AND-26 | Without any voice engine, « Lire » explains it once, then does nothing (`Lecture.java:40`)                                                                  | `readingWithoutAnyVoiceEngineSaysSoEachTime`  | Drop the engine that failed                 |
| AND-27 | The learned words keep 9,000 entries and the engine 5,000: the first word learned after a start took about 250 ms (`Learned.java:38`, `UserWords.java:103`) | `hugeLearnedMemoryStartsQuickly`              | One limit for both, applied in `load`       |
| AND-28 | « Effacer un mot » after more than 40 emojis leaves half of one (`Clavier.java:253`)                                                                        | `wordOfManyEmojisKeepsWholeCharacters`        | Drop a lone half at the start of `before()` |
| AND-29 | Two imported layouts without Latin letters in their names replace each other (`Store.java:160`)                                                             | `twoImportedLayoutsKeepTheirFiles`            | Add a digest of the name                    |
| AND-30 | A very tall background picture is above the 100 MB Android agrees to draw (`Fond.java:83`)                                                                  | `tallBackgroundIsReduced`, limit not run      | Reduce by the height too                    |
| AND-31 | A screenshot used in a password field stays in the history (`Clips.java:266`)                                                                               | `screenshotInAPasswordFieldIsNotKept`         | The check of the texts                      |
| AND-32 | Words learned with a physical keyboard alone are never saved, since only `onFinishInputView` saves them (`Clavier.java:219`)                                | Trace                                         | Save in `onFinishInput` too                 |
| AND-33 | With 3,000 learned words, one refresh of the bar takes about 14 ms on a desktop computer: every word is folded again at each letter (`Learned.java:221`)    | Measured once, accented words, the worst case | Keep the folded form                        |

## Second look: number pad, GIF search, full bar

At commit `80fe7b48900d6a385d34a8148669637c277448fb`. The class `SecondLookTest` of `evidence.md` holds 8 tests, run in the same way, and all
fail there. No site was asked anything: the tests answer in their place.

### AND-34 Opening the GIFs sends the last words typed, even in a private window (High)

- **Where:** `Clavier.gifs` with `Web.asked`, then the constructor of `Gifs`, which calls `ask()`.
- **Scenario:** write in a private window, then touch the GIF button to look. Up to four words leave at once for the
  chosen site, before any search. Only passwords are left out.
- **Contradiction:** the privacy page says that nothing typed leaves the device, apart from the words searched. The page
  of GIFs does say that the last words are sent.
- **Evidence:** test `privateWordsAreNotSentWhenThePageOpens`.
- **Fix:** open on the trends, or on the words shown in the field with nothing sent before a touch. Never fill them in
  where `learns` is false, nor in a field for an address or without suggestions. Make both pages say the same.

### Medium

**AND-35 A picture may arrive in another application.** `Gifs.take` waits for the network, then gives the picture to the
field in use at that moment. Leave for another conversation meanwhile, and it goes there. Test
`pictureTakenGoesToTheFieldThatAskedForIt`. Fix: drop the answer once the page is closed.

**AND-36 A touch on a GIF may do nothing and say nothing (G2).** `Gifs.load` only logs a failure. Test
`pictureThatDoesNotComeSaysSo`. Fix: show in `state` the message that a failed search shows.

**AND-37 The rules of the sites and stores are not all followed.**

- [GIPHY](https://developers.giphy.com/docs/api/) asks for a visible « Powered By GIPHY » mark where its search is used;
  there is none. It forbids keeping copies of its pictures; `Web.picture` keeps 24 MB of them.
- [Klipy](https://klipy.com/support/api-terms) asks for a visible credit, and allows only the previews to be kept.
- [Imgflip](https://imgflip.com/terms) asks for a link to its site beside pictures loaded from it.
- The Data safety form of Play has to name the words sent, and F-Droid may add the label NonFreeNet.
- `README.md` of the application still says that it has no network permission.

Fix: a credit and a link for the source in use, and no copy on the disk beyond the page. The full conditions of GIPHY
refused to open here: read them before publication.

### Low

- **AND-38** A picture cut short stays in the cache and is never asked again: `Web.picture` trusts any file that exists.
  Test `pictureCutShortIsAskedAgain`. Fix: write beside, then rename.
- **AND-39** Enter in the search asks the site twice, which uses up its limit: `entered()` calls `write(false)`, which
  asks, then `ask()`. Test `enterAsksOnce`. Fix: remove the second call.
- **AND-40** An answer nested very deeply stops the application, and a picture of huge dimensions probably would, since
  `ImageDecoder` gets no target size. Test `deepAnswerIsRefused`; the picture is a hypothesis. Fix: bound the depth, and
  set the size of a cell.
- **AND-41** Enter still writes a hotstring in a field of digits, where the code says there is none. Test
  `hotstringInAFieldOfDigits`. Fix: the test of `numbers` in `enter()` too.

### Changes to the first findings

- **AND-20** is worse: 21 blocking questions for one letter instead of 13, because `touched()` and the star key ask too.
- **AND-03** also reaches the GIFs: after a rotation during their search, a key would ask a pool that is shut down.
  Trace; closing the page as proposed settles it.
- **AND-06** costs twice as much, since the bar now measures its suggestions in two passes.

### Found sound

- The GIFs are off at first, and nothing asks the network before their page opens. Only `https` is accepted, answers
  have a limit of size, and an older answer never replaces a newer one.
- The keys of the sites stay out of the exported settings and of the log.
- Digits: no learning, correction or undo in secret codes, a random order from `SecureRandom`, and no enlarged digit
  above the finger. The pattern of the codes copied has bounds, so a long text cannot block it.
- The emojis offered are read on a thread of their own. They add about one millisecond to each letter on a desktop
  computer.

## What API 36 changes for us

From the pages of [Android 15](https://developer.android.com/about/versions/15/behavior-changes-15) and
[Android 16](https://developer.android.com/about/versions/16/behavior-changes-16) for the applications that target
them. Neither page speaks of keyboards, so what concerns the keyboard's own window has to be seen on a phone.

To do before the target changes:

1. **Build platform.** `aapt` with `android-23/android.jar` refuses `dataExtractionRules` and
   `enableOnBackInvokedCallback`. The build needs the resources of a newer platform; this also opens AND-12.
2. **Back in the settings.** `onBackPressed` is no longer called (`Reglages.java:248`), so Back would leave the
   settings from any page instead of returning to the menu. Register an `OnBackInvokedCallback` from Android 13, and
   keep `onBackPressed` for older versions.
3. **Edge to edge.** It cannot be refused any more. The settings already keep clear of the bars with
   `setFitsSystemWindows(true)` (`Reglages.java:190`): check that a dialog and the last line stay in sight.
   `Clavier` and `KeyboardView` read no inset: check the last row above the navigation bar, with gestures and with three
   buttons, upright and on its side. If the bar covers it, add the bottom inset to `below` (`KeyboardView.java:511`).

To check, and probably nothing to do:

- `navigationBarColor` of `res/values/styles.xml` no longer acts with gesture navigation; the page color shows instead.
- The size in `Configuration` now includes the system bars. The code reads `DisplayMetrics`, which the page does not
  mention: check that the wide layout still starts at the same width (`Reglages.java:139`), and that the keyboard keeps
  its height (`KeyboardView.java:522`).
- Texts take more room in some scripts, such as Arabic and Thai, and `TextView` may be wider: look at the list of
  layouts and at the cards of copied texts.
- In the photo picker, the user sees the application's own pictures already chosen. This matters only if AND-21 is
  solved with the picker.

Without effect here: no screen fixes its orientation, and the code uses no foreground service, `PendingIntent`, audio
focus request, alarm, Bluetooth or health data.

## Stores

- **Google Play:** AND-04, AND-05 and AND-21 stand in the way. AND-11 and AND-12 change what the Data safety form must
  say.
- **F-Droid:** no rule was found broken. There is no tracker and no proprietary library, and
  prebuilt files come from Maven, which the
  [inclusion policy](https://f-droid.org/docs/Inclusion_Policy/) accepts. To check with F-Droid: its tools may not read
  the version, since the manifest is a template and there is no Gradle file.
- **APK on GitHub:** since 30 September 2026, in four countries, a certified phone installs only applications of
  verified developers, and everywhere in 2027
  ([verification](https://developer.android.com/developer-verification/guides)). The developer and the application's
  identifier have to be registered.

## Checked and found sound

- Password fields, text, web, visible and numeric: no hotstring, correction, suggestion, undo or learning.
- Texts marked as sensitive never enter the history. Neither do texts copied while a password field is in use.
- The manifest asked for no Internet permission, which came with the GIFs. The service requires `BIND_INPUT_METHOD`, `Micro` and the provider are
  not exported, and the provider accepts no path outside its two folders.
- There is no `PendingIntent`, broadcast receiver or WebView, and no log of typed text apart from AND-14.
- The exported settings leave out copied texts, addresses, emoji counts and the background. They hold the user's own
  hotstrings in clear, as the page says.
- `History` cuts no surrogate pair, keeps 200 steps in memory only, and forgets them after a sent message.
- Listeners are removed in `onDestroy`, and the views hold no static reference. The background video stops with its view.
- Direct boot: the service does not ask to run before the first unlock, so its private files stay closed until then.
- Emoji uses and learned words respect private fields.
- `Keylayout` follows at most eight references, so a file that points to itself ends.
- The word engine is guarded for the thread that loads it, and refuses data of another format.

## Not covered

- No phone: the makers' variants, real time per letter, several displays, folding, TalkBack in passwords, and the
  behavior of Android 8 to 13 and 15 were not run. The tests use Android 14.
- Work profile: only read. The copied texts of both profiles meet in one history if Android lets the clipboard cross.
- Right-to-left text was read in the code and not tested.
- Two hypotheses without proof: the export may leave the end of a longer file it replaces on some Android versions
  (`Reglages.java:1917`), and two quick changes of language may load their dictionaries in the wrong order
  (`Predictor.java:68`).
