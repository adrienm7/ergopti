<!-- docs/design/windows-reload-handover.md -->

# A Windows reload that keeps serving the keys

Status: accepted by the maintainer on 2026-12-23, off by default until the
reports of a real PC are clean. Steps 0 to 2 are done, steps 3 and 4
are not built. Target: under 0.2 s without a served key.

## What a reload costs today

`tools/dev/bench-ahk-reload.cjs` lets a real driver reload while another process
presses one key. Six hosted Windows machines, 2026-12-23, 30 reloads, one press
every 120 ms:

| figure, per reload                      | median | lowest | highest |
| --------------------------------------- | ------ | ------ | ------- |
| longest time without a served key       | 1.16 s | 0.88 s | 3.13 s  |
| the previous driver's exit              | 0.5 s  | 0.28 s | 2.43 s  |
| the next driver's boot, to its hooks    | 0.69 s | 0.52 s | 0.78 s  |
| presses that never came out, even plain | 1      | 0      | 3       |

The script load is not in it: the previous driver serves the keys meanwhile.

### Two defects this measure found, both repaired

**A driver that crashed as it exited, and a successor that gave up.** The first
reload of a cold machine could leave no driver: five hosted machines out of six,
where `bootstrap.log` read « Another instance owns the single-owner mutex after
3000 ms; terminating without registering any hook ». This note first blamed the
typing speed. It was the order of the runs: the fast typing always came first. The
browser warm-up was still starting WebView2, its hidden window outlived the
script's objects, and WebView2's last call ran into freed memory. Windows held the
crashed process for its error report, 2 to 6 s, past the 3 s the successor waited.
A crash dump shows it; without the warm-up it never happens; with the exit
destroying that window itself, 6 machines out of 6 had no crash and the wait fell to
0.4 to 0.8 s. The successor also waits for the whole controlled exit now, then tells
the user and offers another try.

**Keys lost during the exit.** `Ergopti_OnShutdown` runs on the thread that answers
the `#HotIf` criteria. A key struck meanwhile waits for that answer inside
AutoHotkey's hook, up to a second for each question (`g_HotExprTimeout`), and
`LLM_NavEventOwner_Stop` waits for its own hook thread, which is behind that key. As
soon as the exit is accepted, the driver now suspends its hotkeys and answers the
question already asked (`ExitKeyRelease`): the key passes plain and holds nothing.
At a typing pace on hosted Windows, 2 presses lost in 20 reloads, 34 in 30 before.
The suspension is not a pause: what the exit still saves asks
`ExitKeyReleaseHoldsSuspend`.

## The change: a late switch, not a split boot

The first version of this note split 900 lines of the entry script into « read »
and « act ». Two measures make that unnecessary:

- On an ordinary reload the boot writes **nothing but its log** before the first
  served key (inotify on the application and configuration folders, under Wine).
  Everything else it writes comes with the metrics, which start after the keys.
- Of the user's files it reads only `config.toml`, `paths.toml`,
  `personal_hotstrings.toml`, `personal_info.toml`, `personal_shortcuts.ahk` and
  the optional files beside them (tap-holds, layouts, packs).

So the successor runs its ordinary boot, in its ordinary order, suspended and
beside the previous driver. It owns nothing until one call, `ReloadTakeOver`:

1. **Launch.** The previous driver settles its pending save first, then launches
   the successor with `/force`, so AutoHotkey neither closes it nor waits for it
   (its own path adds 100 ms, and the 2 s question).
2. **Prepare.** First statement: suspend, and answer the hook. Then the boot up to
   the registered hotstrings. Log lines stay in memory.
3. **Take over.** The successor posts the close message `/restart` would send, so
   the previous driver runs the same `OnExit` with the same gates, refusals and
   retries.
4. **Release.** Once accepted, the previous driver retires its keyboard owners
   first (hotkeys, input hooks, native hook), releases what it holds down, and
   signals an event. Only then does it save, close and end.
5. **Serve.** The successor proves its files, installs its hooks and lifts the
   suspension. Then it waits for the previous process to end, keys served, before
   it opens the metrics, the tray and everything that has one owner.

Under Wine, this prototype went from 1.0 to 3.6 s without a served key to 164 to
184 ms, in 7 reloads out of 8; the exit to served keys itself takes about 60 ms.
The eighth took 1.06 s: a key arrived before the release, in the exit's gates.
Step 4 must close that case. It was not tried on Windows.

### Today's path is the same call, made earlier

`ReloadTakeOver(reason)` can be called once, anywhere. Whatever needs ownership
calls it before acting: a migration that is due, a file to create, a personal
include to regenerate, an unreadable configuration, the first-run wizard. The
switch then happens there, and the rest of the boot runs exactly as it does today.
There is no second boot path to keep right. The log says which reason ended the
preparation; the user gets no notice.

One case cannot continue: a file changed after it was read. The successor then
launches a plain one and ends. That costs the user one ordinary reload more.

### What moves behind the call

| the boot does this before the first key          | with a previous driver alive                          |
| ------------------------------------------------ | ----------------------------------------------------- |
| waits for the single-owner mutex                 | waits for it in step 5                                |
| opens the log and purges old ones                | after the call; earlier lines are queued, as at start |
| migrates, creates missing files                  | the need itself is the call's reason                  |
| reveals the tray icon                            | after the call: never two icons                       |
| deletes stages of dead metrics workers           | after the call                                        |
| starts update checks, the window hook, raw input | after the call                                        |
| consumes the menu commands held for the reload   | after the call: the previous driver writes them late  |
| starts the shared keyboard hook                  | after the call                                        |
| registers hotkeys that work while suspended      | registered plain, made exempt by the call             |
| turns the session's screen reader flag on        | after the call: the previous driver puts it back      |
| queues the boot's full save                      | after the call                                        |

### The byte proof

At its first read the successor copies into memory every file of the
configuration folder, except metrics and logs, with `paths.toml` and the forwarding
include. At step 5, before any hook, it reads them again and compares the bytes
and the list of names. Copying first means a change at any later point is seen,
whichever module read the file. The previous driver writes no configuration once
it has launched the successor: its lifecycle bundle already refuses that, and its
pending save is settled before the launch.

## What can go wrong

| case                                          | answer                                                                                                                                       |
| --------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| Two hooks at once                             | AutoHotkey installs the hook of the static hotkeys before the first statement. The successor suspends there; what is left is measured below. |
| A file changes during the preparation         | the proof fails, one ordinary reload follows                                                                                                 |
| A migration is due                            | the call is made at the migration: today's path                                                                                              |
| The previous driver refuses to exit           | as today: it stops the successor by its handle and goes on. The successor has no hook yet                                                    |
| It accepts, then hangs before the release     | bounded wait, then today's wait for its end, then today's refusal, shown to the user instead of silent                                       |
| It hangs after the release                    | keys are served; the metrics and the tray wait, bounded, and the log says so                                                                 |
| It dies without signalling                    | the wait also watches the process handle: a dead process has released everything                                                             |
| The successor dies while preparing            | the previous driver still serves; its liveness probe refuses the reload, as today                                                            |
| The successor dies after the release          | same exposure as today's boot, shorter                                                                                                       |
| A key or a tap-hold is held during the switch | the previous driver releases what it sent before it signals; the successor clears phantom modifiers before it serves, as today               |
| A key is struck between release and serve     | it passes plain, as during any boot                                                                                                          |
| The driver is paused                          | the marker rules of today; the successor stays suspended after the call                                                                      |
| An expansion or a paste is in progress        | an existing exit gate; the release waits for it                                                                                              |
| Another copy is launched meanwhile            | it finds the owner through the session file, which stays the previous driver's until step 5                                                  |
| An update or a recovery                       | keeps today's path: code and data must change together                                                                                       |
| A saved `.ahk` during a developer reload      | the watcher of the previous driver asks again, as today                                                                                      |
| Memory                                        | about doubles (two times 200 MB) for the load and the preparation, one to two seconds                                                        |

The first row needs an honest limit. No AutoHotkey directive starts a script
suspended, so for the few milliseconds before the first statement two hooks exist.
Without an answer to the hook this cost a second and one key in 2 reloads of the
prototype out of 6; with it, none in the next runs. Step 4 reports the longest wait
at that moment, and the setting stays off if it is not negligible on a real PC.

## Steps

0. **Repair today's exit**: the two defects above. Done.
1. **Measure.** Done: the benchmark, its step in the hosted job, and the log line
   « Keys served again … », which `field-log-analyse.py` reports as
   `reload.keys_unserved` on a real PC.
2. **Move the owners behind `ReloadTakeOver`**, called at once at boot: no change of
   behaviour. Proof: a boot whose call is delayed runs up to the hotstrings with
   the configuration and application folders unchanged, and leaves no new file,
   registry value, hook, tray icon or process. Done:
   `test-ahk-reload-prepared-boot.cjs`. It found two rows of the table nobody
   had listed: hotkeys exempt from the suspension would have run twice, and
   the screen reader flag would have stayed on for good.
3. **The byte proof and every reason to switch early**, each with a test that
   changes a file or makes the need appear at that point.
4. **The launch**, behind one setting, off. On by default only after the
   maintainer's reports are clean: no lost save, no stuck key, no second hook.

## macOS and Linux

Both have the gap, neither is changed here. macOS restarts the Lua state in the
same process (`hs.reload()`), so its event tap is gone for the whole boot; Linux
restarts the daemon, so its keyboard grab is released for the whole boot. Nothing
is prepared beside the running driver on either, so their gap is the full reload
they already log (« Reload completed in … ms »), where Windows loses only the exit
and the boot. How long it lasts for the user was not measured here.
