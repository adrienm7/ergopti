<!-- docs/design/windows-reload-handover.md -->

# A Windows reload whose switch is short

Status: proposal, for the maintainer to decide. Only the measure (step 1) is built.

## What a reload costs today

The running driver launches its successor (`LifecycleLaunchSuccessor`) and keeps
serving keys while AutoHotkey loads the script. At the end of that load,
`#SingleInstance Force` asks the old driver to close; the successor then waits
for the driver mutex as its first statement and boots. So:

| stretch                                    | keys served by | duration                 |
| ------------------------------------------ | -------------- | ------------------------ |
| the successor loads the script             | the old driver | 0.5 to 0.7 s             |
| the old driver's exit                      | nobody         | not measured on Windows  |
| the successor's boot, to its first key     | nobody         | about 0.5 to 0.7 s       |
| the rest of the boot (tray, metrics, menu) | the successor  | about 0.1 s, then slices |

The durations are those of a boot, on two hosted Windows machines with warm
caches (2026-12-22, `bench-ahk-compare.cjs`): a reload itself was not timed. The
gap to shorten is the two middle rows. Keys struck there still reach the
application, untransformed: no layout, no tap-hold, no hotstring.

## The proposal: prepare, then take over

1. The successor starts with `/force`, so AutoHotkey does not close the old
   driver, and with a named event for each direction (« prepared », « go »).
2. **Prepare**, beside the old driver: read the configuration, the catalogue, the
   layout and the locale into memory. No hook, no tray icon, no worker, no file
   written, no log file of the driver opened. Then signal « prepared ».
3. The old driver, which may still refuse, runs its exit gates and its last save,
   stops, and releases the mutex. Its exit is the « go ».
4. **Take over**: prove that every file read is still the one prepared (below),
   install the hooks, then start the tray, the metrics and the workers.

What nobody serves becomes the old driver's exit, the proof and the installation
of the hooks. The target is under 0.2 s; it is an estimate, not a measure.

## What can go wrong

| case                                          | why it matters                                                                         | answer                                                                                                                                          |
| --------------------------------------------- | -------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| The old driver's last save lands after step 2 | the successor would run on, then save back, settings older than the user's             | compare the exact bytes of every file read at step 4; a difference drops the preparation and boots as today                                     |
| A migration is due                            | the migration writes a backup and replaces the file, while the old driver may write it | prepare only when the file is current; anything else takes today's path, whole                                                                  |
| A configuration transaction is open           | two owners of one write-ahead journal                                                  | the reload already owns the lifecycle bundle before it launches; the successor takes no lease before step 4                                     |
| The old driver refuses to exit (a gate)       | two drivers, or none                                                                   | the successor holds no hook yet: it is stopped through its owned handle, as today, and the old driver goes on                                   |
| The successor dies or stalls while preparing  | the user waits for nothing                                                             | the old driver still serves; the existing liveness probe and stall report apply                                                                 |
| The old driver is hung                        | its hooks stay                                                                         | today's bounded mutex wait, then a refusal; never two hooks                                                                                     |
| Both processes alive                          | memory about doubles during the overlap; two windows carry the driver's title          | short; the successor takes its title at step 4, since `/restart` and the workers find the driver by it                                          |
| State kept in memory only                     | held keys, a pause, an unfinished expansion                                            | nothing new crosses: the pause marker and the ledger rules of today stay, and step 3 waits for no key held by a tap-hold as the exit does today |
| An update replaces the code between the two   | the successor could run old code on new data                                           | an update keeps today's path                                                                                                                    |

## Why it is a separate change

The boot mixes reading and acting: about 900 lines of the entry script read a
value, publish it, open a log, arm a timer. Step 2 needs them split into « read »
and « act », and a check that the first half writes nothing. That split is most of
the work and of the risk. It would also shorten a cold start by nothing.

## Order, if it is accepted

1. Time today's gap on a real PC, from the old driver's last served key to the
   successor's first. Stop here if it is already short enough. Built: each reload
   logs « Keys served again … », and `tools/dev/field-log-analyse.py` reports the
   gap from the previous driver's exit request as `reload.keys_unserved`.
2. Split the boot into read and act, with a test that runs the first half on a
   read-only folder and finds no new file, window, hook or process.
3. Add the byte proof of step 4, and prove with a file changed at each point that
   the driver falls back to today's boot.
4. Switch the launch, behind a setting that is off, then on once the field
   reports are clean.

## Questions for the maintainer

- Is a reload without layout for about half a second worth this risk, given how
  rarely one happens outside development?
- May a preparation be dropped silently for today's slower path, or should the
  log alone say it?
