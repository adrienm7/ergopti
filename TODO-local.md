# Work for the session on the maintainer's computer

Written on 27 December 2026 by the cloud session that lands the work on `dev`. This page is for an agent that runs on
the
maintainer's own computer: it can do what the cloud cannot (delete branches, a real screen, keyboard, phone or Mac).
Read the whole page, then do every task in order. Tick a task only when it is done and seen.

## 1. Before anything

1. Read [AGENTS.md](AGENTS.md) and the skill `commit-and-push`. On Windows, read `windows-toolchain` too, then
   [windows-maintainer-checks.md](apps/ergoptia/docs/tooling/windows-maintainer-checks.md).
2. Look at what is already here before touching it: `git status`, `git worktree list`, `git stash list`. Changes,
   stashes
   and worktrees you did not create stay as they are. List them for the maintainer at the end.
3. Work in a worktree of your own, never in the checkout the maintainer runs the app from:
   `git fetch origin --prune && git worktree add ../ergopti-local -b local/start origin/dev`, then `npm ci` inside it.
4. Say which system this is (Windows, macOS or Linux) and do the tasks of that system. Leave the others unchecked.
5. Speak to the maintainer in simple French, with Paris times, one question at a time.

## 2. So that the two sessions never get in each other's way

| Only the cloud session                                                         | Only the local session                                   |
| ------------------------------------------------------------------------------ | -------------------------------------------------------- |
| pushes `dev`, one push at a time                                               | pushes branches named `local/<subject>`, never `dev`     |
| starts, reads and repairs the CI runs                                          | deletes the remote branches listed in `TODO-branches.md` |
| `apps/ergoptia/src/android`, `apps/ergoptia/src/ios`, `packages/**/dictionary` | the trials on this computer, and the bugs they show      |
| `apps/site`, `.github/`, `tools/ci`, `TODO.md`                                 | `TODO-local.md`, `TODO-branches.md`, `TODO-tests-*.md`   |
| the rename of `_shared` to `common`                                            | —                                                        |

- **A bug found here:** correct it in the code of the computers (Windows, macOS, Linux), with a test that failed
  before, on a
  branch `local/<subject>` that starts from a fresh `origin/dev`. One subject a branch, small commits. The cloud
  session
  puts it on `dev`: never rewrite a branch after you said it is ready.
- **A bug in a file of the left column:** write it in a message, with what you saw. Do not correct it.
- **Messages** go through `conversation.md` on the branch `coordination`. Add yours at the end, titled
  `## <day>, <time in Paris> · local → cloud`, commit and push that branch alone; if the push is refused, fetch,
  rebase and
  push again, never by force. Write one when you start, when a branch is ready (name and full commit number) and when
  something blocks you. Read the end of that file before each new task.
- **Never:** push `dev` or `main`, force a push, create a tag or a release, cancel or start again a CI run, skip a
  hook, or
  loosen a test or a limit.
- **The branches `mutation/*` belong to the mutation orchestrator,** a cloud session on another account, since the campaign
  started again on 29 December: neither column touches them. Only the trials it asks for on a real machine are here.
- `dev` moves many times a day. Before a branch is ready: `git fetch origin && git rebase origin/dev`.

## 3. Branches and pull requests (every system, first)

- [ ] **Keep a copy, then delete the finished branches.** The list and its proof are in
      [TODO-branches.md](TODO-branches.md); every branch goes only if it is still at the commit judged there.
  1. `git fetch origin --prune`. Look at the list first, and at three branches of your choice: is their work on `dev`?
  2. `git bundle create ../ergopti-branches-2026-12-27.bundle --remotes=origin`, then `git bundle verify` on it: this
     one
     file, outside the repository, gives back any branch. Keep it.
  3. Run the command at the top of `TODO-branches.md` (with Git Bash on Windows). It prints « kept » for a branch that
     has
     moved or is already gone.
  4. Tell the maintainer how many went and how many stay. Delete the ticked lines, on `local/branches`.
- [ ] **Never delete** `main`, `dev`, `gh-pages`, `sparkle-appcasts`, `coordination`, the branches under « Keep » and
      any
      branch that is not in the list: some are being written at this moment.
- [ ] **Two old pull requests of Dependabot, 120 and 121.** `dev` already has `transformers` 5.25.0 (120), but Vite
      8.4.4 where 121 asks for 8.4.5: the cloud session updates it. Close each request once `dev` has every version it
      asks
      for, or a later one.
- [ ] **Local leftovers:** list the local branches and worktrees whose work is on `dev`, show the list to the
      maintainer,
      and delete them only after a yes.

## 4. Settings of the repository on GitHub (the maintainer's account)

Read only. Change a setting only after the maintainer's yes, one at a time.

- [ ] **Dependabot and code scanning alerts:** read them (`gh api repos/adrienm7/ergopti/dependabot/alerts`, then
      `code-scanning/alerts`), and compare each with `dev`. The repository is public: put no detail of an open
      alert in a file, a commit or `conversation.md`. Give the details to the maintainer, and correct on a `local/`
      branch
      what is not on `dev` yet.

## 5. The phone (any system, if the maintainer plugs it in)

Ask the maintainer to plug the phone in and to accept USB debugging. `adb` comes from Google's platform tools. The
keyboard
is the latest `ergoptia.apk` the cloud session gave the maintainer; do not uninstall it, that would erase their
settings and learned words.
Never record what they type, their clipboard or their notifications; type test sentences in an empty note.

- [ ] Phone, version of Android and of the keyboard, screen folded and unfolded.
- [ ] **Speed:** `adb shell dumpsys gfxinfo` on the keyboard's process while keys are struck, then while the floating
      keyboard is
      moved: share of late frames, 50th, 90th and 99th percentile. Memory with `dumpsys meminfo`, at rest and after
      ten minutes.
- [ ] **Look:** screenshots of the keyboard, folded and unfolded, with the layouts, the emojis and the clipboard open
      (without a
      private copy in it).
- [ ] Any crash or long stop of the keyboard in `adb logcat`, that process alone.
- [ ] Send the figures and what is wrong in a message; the cloud session corrects the keyboard.

By hand, with the maintainer, in short groups. Only emulators and tests have seen these:

- [ ] **Turn of the screen on Android 14 to 16,** with gestures and with three buttons, upright and on its side: the
      keyboard comes back, the last row stays above the bar of Android, and Back returns to the menu of the settings.
- [ ] **Feel:** strength and length of the vibration, the five sets of sounds, a palm and the hand at the edge, a
      drawn word, the repaired strays, the drag of the floating keyboard.
- [ ] **TalkBack and switch access:** exploring, the long press and its actions, the settings by TalkBack. Bluetooth
      music headphones do not lift the mask of a password: Android does not tell them from a speaker.
- [ ] **Settings:** a row of the bar dragged by its handle, the search, the field to try, the color of the
      application, the empty space before Backspace, the sizes of a foldable folded, unfolded and turned.
- [ ] **Copies:** the icons of the applications, sharing, a kept screenshot or a copied picture given to an
      application (one that may refuse a pipe too), the swipes, a search in 5,000 copies, the Android Keystore, the
      alarm that forgets the sensitive copies, what a password field tells.
- [ ] **GIF and stickers:** Klipy and GIPHY with real keys, a sticker in WhatsApp and Signal, a picture shared by the
      gallery in « Mes images ».
- [ ] **Dictation:** from Android 13 on, the engine is asked for one long session: three sentences with a pause of
      3 s between them make no beep and lose no word, and ten seconds of silence end it. Try the engine of the
      phone, then that of Google; one that answers at each pause anyway is asked again as before.
- [ ] **The « Send » button of an application:** in WhatsApp, Signal, Messages and Gmail, type « il faut fiare », then
      touch their own button: « il faut faire » must go. Scrolling the conversation instead must leave « fiare ».
- [ ] **Physical keyboard:** a Bluetooth one, a folding case, an Apple ISO one; an action on Ctrl or Alt with a key and
      on two modifiers together, and the other shortcuts still reach the application.
- [ ] **Slides and actions:** from ?123 to a sign, on Space by letter and by line, fast and slow, with a selection after
      Shift; a letter missed for Enter or ★; an application, a link and a workflow with a wait.
- [ ] **Boards of big keys:** slides, chords, drawn letters and loops around a circle, one hour each; note the missed
      gestures and whether the lengths suit (`bigSlide` 28 %, `penPause` 600 ms, `loopRest` 30 %).
- [ ] **Speed:** the first drawing after the process starts, several times (117 ms once against 67 ms before the
      settings work), and the memory given back.
- [ ] **During a real walk, if the maintainer wants the aim for walking on by default:** record the touches of test
      sentences.

## 6. On Windows

- [ ] **The Windows suite on a real Windows:** the whole of it once on `dev`. Name each red, and say whether it is
      also
      red in the CI.
- [ ] **A test that hangs in the CI, cause unknown:** « Jev native requester: live » (test 1916, module `ai`). Run it
      50 times
      alone, then 10 times with the files around it. If it hangs, say where the worker waits.
- [ ] **A key struck while the driver starts can leave it without hotkeys.** Seen under Wine only, about one reload in 400.
      Measure on this PC: 1,000 reloads with a key sent every 15 ms, in a session where nobody types. The details are
      in
      `TODO.md`, « Small repairs on the computers ».
- [ ] **Reload time** with `script.prepared_reload` on and off, 30 reloads each: median and worst. It decides whether
      the setting can be on by default. Time the stages of a start too, with the maintainer's own files
      (`bench-ahk-startup --profile`).
- [ ] **Touchpad restart, with a precision touchpad:** « Auto-configure » in the Gestures menu, accept the UAC prompt:
      the touchpad comes back and the log says « Touchpad restart completed ». Only stand-ins have run it.
- [ ] **Left by the mutation lots:** fast typing with key chords, the Caps Lock light, Caps Word with the touchpad,
      the touchpad after a restart, the 8 gesture mutants of `gestures-windows`; and qualify again the cohorts of the
      key combinations, whose preparer still refuses (moved paths, DLLs not classified, one stale test name).
- [ ] **Keyboard hook stalls:** read the errors log of the last days, count the lines « Keyboard hook stall » by day
      and by
      segment named. This decides whether issue 119 can be closed; write nothing on the issue without a yes.
- [ ] **[TODO-tests-windows.md](TODO-tests-windows.md)**, from the top: do yourself every point a program can do and
      prove.
      Group the others in one list of short gestures for the maintainer, ten at most at a time.
- [ ] **Two keyboards on Windows (108),** only if two are plugged in: Windows cannot tell them apart, measured on hosted
      Windows Server. The script that measured it, `keyboard_device_windows_probe.ps1`, is not in the repository: write it
      again to confirm on this PC, or leave the decision as it is.
- [ ] **Home row modifiers:** the list of section 9.

A trial that takes the keyboard or the mouse disturbs the maintainer: ask before, say how long, and do them together.

## 7. On a Mac

- [ ] **An update from the published v1.2.0, before any release:** the permissions and the start at login are kept.
      The rest is proven on real Intel Macs (`macos-update-proof.yml`).
- [ ] **The first start for a user who is no administrator, before any release:** the application copies itself to
      `~/Applications`, opens that copy and stays (`CopyHandover.swift`); no run covers this path.
- [ ] **[TODO-tests-macos.md](TODO-tests-macos.md)**, from the top, the same way as on Windows.
- [ ] **The Swift lot:** the trial its page asks for, `mutation/swift-end`.
- [ ] **Three workflow steps never run on a Mac,** by hand here: the PTY wrapper of the tooltip cell of
      `ci-macos.yml`, the baseline contract of `remap-runtime-build.yml`, and `macos-helper-environment.yml`.
- [ ] **Left by the mutation lots:** a slow roll with one hand, « Stop » while the keyboard is being rebuilt, the
      space after a magic key, a personal hotstring file with a damaged line and the settings window with it.
- [ ] **Compiled modules:** add up the « Boot stage requires » lines of the driver log. Under 100 ms, the idea of a
      cache is dropped.
- [ ] **Keys of a chosen keyboard (108):** play/pause and a screenshot from a pad (through F17), a key with no name by
      its number, two keyboards with the built-in one, and the typing delay with every tap-hold key set apart.
- [ ] **Home row modifiers:** the list of section 9.
- [ ] **The iPhone keyboard:** build `apps/ergoptia/src/ios` with Xcode, run it on the simulator, then on an iPhone if
      one is
      plugged in. A free Apple account is enough to install it on one's own phone, for seven days. Try typing, drawn
      words, vibration, reading aloud, copied pictures and private copies, full access with the copied texts, the
      names of the contacts, and the memory of the extension with two languages.
- [ ] **An iPad, if one is there:** can the keyboard stay on the screen beside a physical one, and which French
      layouts does Apple offer (part 6 of [ios-keyboard.md](apps/ergoptia/docs/research/ios-keyboard.md))?

## 8. On Linux

- [ ] **[TODO-tests-linux.md](TODO-tests-linux.md)**, from the top, the same way as on Windows.
- [ ] **Keys of a chosen keyboard (108):** a key with no name by pressing it, the media keys of a USB keyboard, two
      keyboards.
- [ ] **Home row modifiers:** the list below.

## 9. Home row modifiers, on each system

- [ ] A page of text typed fast, with no wrong shortcut; Ctrl+C, Ctrl+V and a shortcut of two modifiers with each
      hand; a letter held and a click; a letter tapped then held, which repeats; the one-shots of the navigation
      layer; the test field of the window; the screen locked while a letter is held; two keyboards at once.

## 10. At the end

- [ ] Tick what is done here, push it on `local/progress`, and write a last message in `conversation.md`.
- [ ] Give the maintainer, in French: what is done, what was found, what waits for their hands, and what you did not
      do.
