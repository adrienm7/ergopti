# Work for the session on the maintainer's computer

Written on 27 December 2026 by the cloud session that lands the work on `dev`. This page is for an agent that runs on the
maintainer's own computer: it can do what the cloud cannot (delete branches, a real screen, keyboard, phone or Mac).
Read the whole page, then do every task in order. Tick a task only when it is done and seen.

## 1. Before anything

1. Read [AGENTS.md](AGENTS.md) and the skill `commit-and-push`. On Windows, read `windows-toolchain` too, then
   [windows-maintainer-checks.md](apps/ergoptia/docs/tooling/windows-maintainer-checks.md).
2. Look at what is already here before touching it: `git status`, `git worktree list`, `git stash list`. Changes, stashes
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
| the rename of `_shared` to `common`                                            | the branches `mutation/*`                                |

- **A bug found here:** correct it in the code of the computers (Windows, macOS, Linux), with a test that failed before, on a
  branch `local/<subject>` that starts from a fresh `origin/dev`. One subject a branch, small commits. The cloud session
  puts it on `dev`: never rewrite a branch after you said it is ready.
- **A bug in a file of the left column:** write it in a message, with what you saw. Do not correct it.
- **Messages** go through `conversation.md` on the branch `coordination`. Add yours at the end, titled
  `## <day>, <time in Paris> · local → cloud`, commit and push that branch alone; if the push is refused, fetch, rebase and
  push again, never by force. Write one when you start, when a branch is ready (name and full commit number) and when
  something blocks you. Read the end of that file before each new task.
- **Never:** push `dev` or `main`, force a push, create a tag or a release, cancel or start again a CI run, skip a hook, or
  loosen a test or a limit.
- `dev` moves many times a day. Before a branch is ready: `git fetch origin && git rebase origin/dev`.

## 3. Branches and pull requests (every system, first)

- [ ] **Keep a copy, then delete the finished branches.** The list and its proof are in
      [TODO-branches.md](TODO-branches.md); every branch goes only if it is still at the commit judged there.
  1. `git fetch origin --prune`. Look at the list first, and at three branches of your choice: is their work on `dev`?
  2. `git bundle create ../ergopti-branches-2026-12-27.bundle --remotes=origin`, then `git bundle verify` on it: this one
     file, outside the repository, gives back any branch. Keep it.
  3. Run the command at the top of `TODO-branches.md` (with Git Bash on Windows). It prints « kept » for a branch that has
     moved or is already gone.
  4. Tell the maintainer how many went and how many stay. Delete the ticked lines, on `local/branches`.
- [ ] **Never delete** `main`, `dev`, `gh-pages`, `sparkle-appcasts`, `coordination`, the branches under « Keep » and any
      branch that is not in the list: some are being written at this moment.
- [ ] **Two old pull requests of Dependabot, 120 and 121.** `dev` already has `transformers` 5.25.0 (120), but Vite
      8.4.4 where 121 asks for 8.4.5: the cloud session updates it. Close each request once `dev` has every version it asks
      for, or a later one.
- [ ] **Local leftovers:** list the local branches and worktrees whose work is on `dev`, show the list to the maintainer,
      and delete them only after a yes.

## 4. Settings of the repository on GitHub (the maintainer's account)

Read only. Change a setting only after the maintainer's yes, one at a time.

- [ ] **Dependabot and code scanning alerts:** read them (`gh api repos/adrienm7/ergopti/dependabot/alerts`, then
      `code-scanning/alerts`), and compare each with `dev`. The repository is public: put no detail of an open
      alert in a file, a commit or `conversation.md`. Give the details to the maintainer, and correct on a `local/` branch
      what is not on `dev` yet.
- [ ] **Say whether GitHub deletes a branch once its pull request is merged** (`delete_branch_on_merge`), and recommend it.

## 5. The phone (any system, if the maintainer plugs it in)

Ask the maintainer to plug the phone in and to accept USB debugging. `adb` comes from Google's platform tools. The keyboard
is the latest `ergoptia.apk` the cloud session gave the maintainer; do not uninstall it, that would erase their settings and learned words.
Never record what they type, their clipboard or their notifications; type test sentences in an empty note.

- [ ] Phone, version of Android and of the keyboard, screen folded and unfolded.
- [ ] **Speed:** `adb shell dumpsys gfxinfo` on the keyboard's process while keys are struck, then while the floating keyboard is
      moved: share of late frames, 50th, 90th and 99th percentile. Memory with `dumpsys meminfo`, at rest and after ten minutes.
- [ ] **Look:** screenshots of the keyboard, folded and unfolded, with the layouts, the emojis and the clipboard open (without a
      private copy in it).
- [ ] Any crash or long stop of the keyboard in `adb logcat`, that process alone.
- [ ] Send the figures and what is wrong in a message; the cloud session corrects the keyboard.

## 6. On Windows

- [ ] **The Windows suite on a real Windows:** the whole of it once on `dev`. Name each red, and say whether it is also
      red in the CI.
- [ ] **A test that hangs in the CI, cause unknown:** « Jev native requester: live » (test 1916, module `ai`). Run it 50 times
      alone, then 10 times with the files around it. If it hangs, say where the worker waits.
- [ ] **A key struck while the driver starts can leave it without hotkeys.** Seen under Wine only, about one reload in 400.
      Measure on this PC: 1,000 reloads with a key sent every 15 ms, in a session where nobody types. The details are in
      `TODO.md`, under the same title.
- [ ] **Reload time** with `script.prepared_reload` on and off, 30 reloads each: median and worst.
- [ ] **Keyboard hook stalls:** read the errors log of the last days, count the lines « Keyboard hook stall » by day and by
      segment named. This decides whether issue 119 can be closed; write nothing on the issue without a yes.
- [ ] **[TODO-tests-windows.md](TODO-tests-windows.md)**, from the top: do yourself every point a program can do and prove.
      Group the others in one list of short gestures for the maintainer, ten at most at a time.
- [ ] **Probe with two keyboards**, only if two are plugged in: `keyboard_device_windows_probe.ps1 -Physical`.

A trial that takes the keyboard or the mouse disturbs the maintainer: ask before, say how long, and do them together.

## 7. On a Mac

- [ ] **The first two points of `TODO.md` marked [macOS]** under « Blocks every release »: what an update from v1.2.0 keeps
      (permissions, start at login), and the first start for a user who is no administrator.
- [ ] **[TODO-tests-macos.md](TODO-tests-macos.md)**, from the top, the same way as on Windows.
- [ ] **The Swift lot:** the trial its page asks for, `mutation/swift-end`.
- [ ] **The three workflows never run on a Mac**, named in `TODO.md`: run their steps by hand here.
- [ ] **The iPhone keyboard:** build `apps/ergoptia/src/ios` with Xcode, run it on the simulator, then on an iPhone if one is
      plugged in. A free Apple account is enough to install it on one's own phone, for seven days.

## 8. On Linux

- [ ] **[TODO-tests-linux.md](TODO-tests-linux.md)**, from the top, the same way as on Windows.

## 9. Last: the mutation branches

That fleet has stopped, and its unfinished work is only on the branches `mutation/*`. This is long; begin it when everything
above is done, and tell the maintainer how much of their quota it takes before going past the first lot.

- [ ] Read `RESUME-MUTATION.md` on `coordination`, then « Finish the mutation campaign » in `TODO.md`: it gives the order.
- [ ] Bring back one finished lot at a time, on `local/mutation-<lot>` from a fresh `dev`, with the whole suite of its
      system green. Begin with the Windows lots on Windows: the suite runs there without Wine.
- [ ] Say when a lot is ready and wait until it is on `dev` before the next one of the same module.

## 10. At the end

- [ ] Tick what is done here, push it on `local/progress`, and write a last message in `conversation.md`.
- [ ] Give the maintainer, in French: what is done, what was found, what waits for their hands, and what you did not do.
