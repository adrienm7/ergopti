# Mutation lot swift (macOS launcher): handover

One branch since 30 December: `mutation/swift-fin`. It holds dev `3d4f65a5b8` (joined on 31 December), part 2 up to `022c8161e3` and part 3 up to `5c9cf186a2`, the
mutation lane (`mutation/swift-lane` `f6817ffd69`) and the launcher lot
(`mutation/swift-end` `3ba3aa57e5`, which contains `mutation/swift`). The three
former branches bring nothing more. **It does not go to dev before the Mac run
below is green.**

## To try on a real Mac

On 30 December a GitHub Mac (macOS 15) compiled the launcher and its administrator
helpers with Apple's SDK, without error. The launcher tests then ran on macOS 26 for
the first time: 1,371 passed, 46 failed and one crashed, which hid every test after
it. All were read as wrong assumptions of the tests and repaired (see that day
below). The second run (52809253041, on `5b554f510e`) passed 1,636 and failed 21, then
was cut at its 15 minutes, with about 780 tests never started. The seven failures of
the lease and the web configuration were wrong assumptions too and are repaired; the
fourteen of the administrator helpers were repaired by part 2. The third run
(52946359518, on `849a68d3de`) ran the tests in parts side by side: the lease passed
whole (330), the two other parts stopped at nine reds and two tests that waited for
ever, with about 230 test classes never started. Eight of the nine and both waits were
wrong assumptions of the tests and are repaired, on Linux only so far. One is not
explained: `InstalledPhysicalSourceTests` was answered 77 for 70, without a sign that
the launcher is wrong; the test now says which step refused.
The fourth run (53025582974, on `fdf179ef43`) passed 2,956 and failed 37; that one and
the two waits are green there now. One more test waited for ever, in the report of the
virtual keyboard, and hid the classes after it. All were wrong assumptions of the
tests and are repaired, on Linux only so far; no wait of a test lasts for ever now.
More than fifty launcher sources differ from dev, many run with administrator rights.
Full Xcode is needed and the application must be quit.

### 1. Build and tests (about half an hour, no password)

The version to try is `231fcdb9ef59b1d7a622718a6681c642723802ed`; the commits
after it change no file of the launcher.

    git fetch origin mutation/swift-fin && git worktree add --detach ../ergopti-swift 231fcdb9ef59b1d7a622718a6681c642723802ed && cd ../ergopti-swift
    python3 tools/build/owned_runtime_helper_compile_check.py
    npm run test:macos-swift-launcher 2>&1 | tee ~/Desktop/launcher.log
    tail -n 5 ~/Desktop/launcher.log

The second line must end with « N commands passed », the third with « [OK] macOS
Swift launcher release build, plist lint, and XCTest passed. » Then send
`launcher.log`.

- [ ] « owned runtime helper compile check: N commands passed »
- [ ] « Test Suite 'All tests' passed » and « [OK] macOS Swift launcher release
      build, plist lint, and XCTest passed. »
- [ ] No window asks for a password while the tests run.

A red whose only message is a closed file number in `OwnedSuspendedImageTests`:
run it again alone.

### 2. On the signed dev prerelease, after the merge

- [ ] Install, then reinstall, the runtime: one password prompt each.
- [ ] Cancel that prompt: the runtime already in place still works.
- [ ] Install while another program writes in `/Applications`: it succeeds.
- [ ] `sudo launchctl bootout system/fr.ergopti.ergoptia.runtime.core`, then
      reload and repair the service from the menu.
- [ ] Turn start at login on, restart the session, turn it off.
- [ ] Save an AI token, use it, clear it.
- [ ] Check for updates.
- [ ] Type with tap-holds, quit the application and kill it once while a key is
      held: no key stays stuck and the keyboard stays usable (remap guardian).
- [ ] Start and stop the local AI server, then ask it for several completions in a
      row: none ends with a protocol error.
- [ ] `"/Applications/Ergoptia.app/Contents/MacOS/Ergoptia" --request-virtual-hid-daemon-report`
      ends with 0 and a line; canceled, it ends with 1; `ls /private/tmp/.ergopti-vhd-report-*`
      finds nothing afterwards in both cases.

### 3. What each repair changed (try these first if something fails)

| Commit                     | What a Mac user would see if the repair were wrong        |
| -------------------------- | --------------------------------------------------------- |
| `118f85b8d1`               | install or update fails on an open runtime folder         |
| `f0ed81cffb`               | install refused, or accepted over a changed folder        |
| `20cdd2dd26`               | tap-hold remaps no longer armed or released               |
| `9b89961e8d`               | a later install waits for ever on the runtime lock        |
| `f44f5bf0fc`               | a clean stop of the keyboard reader reported as status 70 |
| `cc8d13aa64`               | the virtual keyboard report crashes at its first read     |
| `996bfb507e`, `087971b37b` | a hidden process or a folder left in `/private/tmp`       |
| `5a867ae77b`               | the report uses the wrong helper                          |
| `f4a71df96a`               | install request or build validation never ends            |
| `2d21731145`               | « dangling link » shown for the log folder                |
| `0709cb4328`               | a verified helper refused now and then                    |
| `398e7e52f3`               | a password prompt after the report was canceled           |
| `14087863f5`, `3b0f4b7f40` | the automatic click no longer finds its picture           |

## Second pass (27 December)

Tests only, in new files under `Tests/ErgoptiPlusTests/`, then one repair seen red first:
`ManagedOllamaConnection.line` refused a line within its limit when a read
stopped between CR and LF (Linux and Windows parse no chunk by hand). A second
repair: an install beginning while the Console looked at its child reported that
child's signature as refused.
A full run on these tests was stopped on 27 December, about halfway (13,556 of
25,368 mutants replayed), so the score below is still the last complete one. Of
the 14,901 mutants judged by then, 11,728 were killed, 894 timed out and 2,279
survived; mutants no test reaches are not in that count.

## Lane faults repaired on 30 December

- A run whose test names passed 128 KiB never started (`E2BIG`) and stopped the
  measure: runs are cut by the length of their names too.
- The switch opened a file for each part a test reached: it could take the number
  of an input a test had closed, and lost what ran without a free descriptor. The
  record is mapped once now. Some « never reached » below may be false for that
  reason.
- `ManagedHTTPRoleEdgeTests/testAWaitAndABudgetOfOneSecondOrLessAreServed` and
  `ManagedPACCallbackTests/testLessThanASecondIsStillTimeToRead` were not slow:
  Foundation for Linux cuts a timeout under one second to zero. They are left to a
  Mac.
- The test package could miss `st_mtimespec`, by the number of test files.
- Apple's compiler refused three test lines Linux took. On a Mac a test class is an
  `NSObject`, whose `bind` hides the one of the sockets: write `Darwin.bind`, and the
  lane now refuses a bare one too. A long list built from `+` in one expression went
  past its time limit: build it in typed steps.

- **False kills.** The lane runs several tests in one process and counted a kill when
  that run failed twice, without asking whether it passes with no mutant. Of the 448
  runs behind the kills of `RemapLeaseGuardian.swift`, 24 did not: 75 of the
  2,182 verdicts they gave over two measures were unfounded. A run that fails without the mutant now
  says nothing, and its tests judge one by one. The other files were not looked at.
- The tests behind those 24 runs are repaired. In a test, begin a count of open files
  with `steadyOpenFileCount()` and end it with `assertOpenFiles(comeBackTo:)`: a
  guardian that stopped closes its folder some milliseconds later. Remove its home
  with `removeOnceIdle()`. Never look for a guardian by taking its lock. A refused
  `open` takes a file number for an instant: ask with `access` first where a test
  gives number zero away.
- Every test was run three times alone on a loaded machine (12 at a time on four
  cores), which shows what a slower or faster Mac may meet. Four were unsteady and are
  repaired. A test that runs a keyboard session outside its role calls
  `ignoreBrokenPipesAsARole()` first: the role refuses SIGPIPE, and without that one
  write to a child that left kills the process of all the tests. A wait is only asked
  for when its answer is not there yet: hold the answer until the wait began.

## Writing a test with a missing standard input

A file of the launcher may take the number 0. Test it inside `withoutInput`
(`LeaseGuardianFixture.swift`), which knows three traps:

- On Linux the system opens one file per clock at the first timer, and it may take the
  number just freed: they are all opened before. A role that runs whole goes in a
  process of its own instead (`LauncherRoleProcess(…, withoutInput: true)`).
- A guardian closes its last file a little after it stopped. If the input is already
  back, that is what it closes, for every later test of the process: the helper waits
  until the number is free, so a test must free what it took itself.
- « It fails with a closed number too » does not make an equivalent where the log
  writes the error number: the text differs.

## What the first Mac run taught (30 December)

A Mac runs all tests in one process, in the order of their names; the lane gives each
its own. The causes marked « deduced » come from reading the code: the next Mac run
confirms them or not.

| Difference of a Mac                                                                 | Consequence for a test                                                                  |
| ----------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| The temporary folder is below `/private/var`, and Foundation strips that `/private` | create fixtures with `OwnedRuntimeFixtureDirectory.create()`                            |
| A bound port that does not listen drops connections instead of refusing them        | close the socket to get a refusal                                                       |
| A half-close reports the hang-up together with the last words (deduced)             | the lease channel drops these words, as its comment says it must once the owner is gone |
| A write past the file size limit writes what still fits (deduced)                   | set the limit to zero to get a refusal                                                  |
| A role's ignored SIGTERM reaches the children it starts (deduced)                   | a script of a test ends its own children with SIGKILL                                   |
| `xctest` is not the program named by the first argument (deduced)                   | ask the Security framework for the running program                                      |
| Each `SecStaticCode` of the running process keeps its program open (deduced)        | count open files with `openFileCount()`, which leaves that program out                  |
| A pipe cannot be locked with `flock`, which Linux allows (deduced)                  | expect the refusal of the lock there, and the one of the kind on Linux                  |
| A protection space may not keep a scheme in capitals (deduced)                      | the PAC test reads what the Mac kept                                                    |
| `poll` with no event asked for reports nothing, not even a hang-up (deduced)        | ask for a read, then look for the hang-up                                               |
| A lock on a named pipe is refused (deduced)                                         | remove the pipe before a wait for « no guardian left »                                  |
| A pair of local sockets holds 8 KiB, and a larger write waits for ever              | ask for more room, and send without waiting                                             |
| What is said to a side shut with `SHUT_RD` is dropped without an error (deduced)    | close the socket: only a reader that is gone is noticed                                 |
| At its end a pipe is « readable » for `poll` too (deduced)                          | count the bytes left (`FIONREAD`)                                                       |
| Apple undoes a known `Content-Encoding` before the launcher sees the answer         | name an encoding nobody knows                                                           |
| The first bytes of an answer without a kind are kept back to guess it (deduced)     | say its `Content-Type`, and more than a few bytes                                       |
| A refused TLS handshake is tried again on a new connection (deduced)                | a test's server answers every connection                                                |

One process needs about 20 minutes on a hosted Mac, and the step has 15. The suite is
therefore built once and runs in three processes side by side
(`swift_xctest_parts.cjs`, in the diagnostics folder of the tools): the lease, the
owned runtime and its helpers, and all the rest, which holds what touches the desktop.
A part that does not finish exactly its own tests leaves the run without its closing
lines, so it is red. Tried with stand-in programs only: the time on a Mac, and that the
parts do not disturb each other there, are for the next run to show. On a Mac of your
own, `npm run test:macos-swift-launcher` still runs one process.

`OwnedRuntimeBuildValidationEntry` refuses every artifact below `/private/var` or
`/private/tmp`: its own link resolution leads back to the `/var` alias it refuses. No
build puts one there, so nothing was changed.

To prove on a real Mac: `RemapLeaseGuardian` ignored SIGTERM before its listener was
registered, which another thread does. A stop asked in between was lost and the
guardian stayed. A test starts the real guardian twenty times and stops it at once: red
24 times of 24 on a loaded Linux machine, none of 60 since the repair (`c71af68acd`,
agreed by the maintainer on 30 December). On a Mac the loss was only read in the code.

Three other roles listened in the former order. They already hold something then, or
answer a stop with a status of their own, so a signal must not simply end them: a
recorder keeps it until the listener is registered (`StopSignals.swift`; repairs
`4cc91a6996`, `1f1c561116`, `5b554f510e`, agreed by the maintainer on 30 December).
Each has a test seen red first, then green 85 times, 25 of them under load, on Linux only.
Before the repair, a stop sent on purpose at the instant each began to ignore it,
200 times on a loaded Linux machine (the other runs missed the instant), then 30 times
alone:

| Role                                      | Lost of 200 | Heard of 200 | Lost of 30, alone |
| ----------------------------------------- | ----------- | ------------ | ----------------- |
| `ManagedPTYWorker.swift:369`              | 64          | 0            | 30                |
| `ManagedOllamaAPIWorker.swift:245`        | 45          | 0            | 30                |
| `InstalledPhysicalSourceBridge.swift:134` | 175         | 25           | 30                |

To look at, not proven: a request of about
12 MB to `OwnedProgramWorker` takes minutes, its line decoder reading the whole
buffer again after each 4 KB.

## Lane, configuration, command

Lane `swift`, configuration `tools/mutation/modules/swift.mutation.json`. Swift
6.1.2 for Linux is needed, unpacked in `/opt/swift` (from
`https://download.swift.org/swift-6.1.2-release/ubuntu2404/swift-6.1.2-RELEASE/swift-6.1.2-RELEASE-ubuntu24.04.tar.gz`),
and a user that may create user namespaces:

    node tools/mutation/run.cjs tools/mutation/modules/swift.mutation.json --workers=10 --report=swift.json

About five hours on four cores; `--file=<glob>` measures one file. Every mutant sits
behind a switch in one program, so listing and weaving always cover the whole
launcher, then only the chosen files run.

## Scores

**Withdrawn on 30 December.** The lane that gave the figures below counted false
kills (see « Lane faults repaired »), so every score here may be too high, by an
amount nobody measured. They stay as a list of where survivors are; no figure below
is a result. The guardian's later 79.69 % and 81.29 % are withdrawn for the same
reason. Only a run on `eb9ecd6a6f` or later gives a score.

**Valid scores**, on the repaired lane:

| File                                  | Score           | Killed | Timed out | Survived | Never reached | Not run | Measured on               |
| ------------------------------------- | --------------- | ------ | --------- | -------- | ------------- | ------- | ------------------------- |
| `RemapLeaseGuardian.swift`            | 89.93 % of 1479 | 1031   | 299       | 69       | 80            | 2       | `a4a56de8d7`, 30 December |
| `RemapLeaseWorker.swift`              | 93.21 % of 1936 | 1436   | 184       | 60       | 58            | 2       | `fdaf5cce6d`, 30 December |
| `main.swift`                          | 77.62 % of 724  | 478    | 84        | 46       | 116           | 46      | `f288109d9f`, 30 December |
| `InstalledPhysicalSourceBridge.swift` | 89.65 % of 541  | 404    | 81        | 32       | 24            | 0       | `4edac256a4`, 31 December |
| `OwnedSuspendedImageGuardian.swift`   | 73.43 % of 1513 | 1008   | 103       | 306      | 96            | 0       | `4edac256a4`, 31 December |
| `CatalogUpdateUserDriver.swift`       | 99.07 % of 107  | 106    | 0         | 0        | 1             | 0       | `27e6c23707`, 31 December |
| `CopyHandover.swift`                  | 71.43 % of 14   | 10     | 0         | 0        | 4             | 0       | `27e6c23707`, 31 December |
| `EmbeddedChildActivity.swift`         | 90.00 % of 10   | 9      | 0         | 0        | 1             | 0       | `27e6c23707`, 31 December |
| `EmbeddedEngineRename.swift`          | 19.05 % of 21   | 4      | 0         | 0        | 17            | 0       | `27e6c23707`, 31 December |
| `EmbeddedFatalReport.swift`           | 100.00 % of 64  | 64     | 0         | 0        | 0             | 0       | `27e6c23707`, 31 December |
| `EmbeddedProcessExitMonitor.swift`    | 85.11 % of 47   | 27     | 13        | 6        | 1             | 0       | `27e6c23707`, 31 December |
| `FormerIdentityMigration.swift`       | 94.50 % of 109  | 103    | 0         | 4        | 2             | 0       | `27e6c23707`, 31 December |
| `InputSourceSelectionWorker.swift`    | 89.61 % of 77   | 67     | 2         | 0        | 8             | 0       | `27e6c23707`, 31 December |
| `InputSourceUpgradeWorker.swift`      | 95.77 % of 71   | 67     | 1         | 0        | 3             | 0       | `27e6c23707`, 31 December |
| `KeyboardSourceProbe.swift`           | 94.50 % of 109  | 99     | 4         | 0        | 6             | 0       | `27e6c23707`, 31 December |
| `KeychainTokenWorker.swift`           | 99.26 % of 135  | 119    | 15        | 1        | 0             | 0       | `27e6c23707`, 31 December |
| `LauncherConstants.swift`             | 80.00 % of 5    | 4      | 0         | 1        | 0             | 0       | `27e6c23707`, 31 December |
| `LauncherInstanceOwnership.swift`     | 98.57 % of 70   | 65     | 4         | 1        | 0             | 0       | `27e6c23707`, 31 December |
| `LauncherLocalization.swift`          | 94.44 % of 54   | 51     | 0         | 3        | 0             | 0       | `27e6c23707`, 31 December |
| `LoginStartupWorker.swift`            | 98.53 % of 68   | 67     | 0         | 0        | 1             | 0       | `27e6c23707`, 31 December |
| `MenuFontRegistration.swift`          | 80.00 % of 40   | 32     | 0         | 0        | 8             | 0       | `27e6c23707`, 31 December |
| `NumberRowSourceProbe.swift`          | 65.12 % of 172  | 111    | 1         | 3        | 57            | 3       | `27e6c23707`, 31 December |
| `OwnedLogDirectory.swift`             | 96.59 % of 88   | 82     | 3         | 3        | 0             | 0       | `27e6c23707`, 31 December |
| `POSIXCompatibility.swift`            | 88.89 % of 9    | 6      | 2         | 0        | 1             | 0       | `27e6c23707`, 31 December |
| `PermissionDragPanel.swift`           | 90.24 % of 82   | 74     | 0         | 0        | 8             | 100     | `27e6c23707`, 31 December |
| `PreviousCopyRetirement.swift`        | 68.52 % of 54   | 37     | 0         | 0        | 17            | 0       | `27e6c23707`, 31 December |
| `ReleaseRenameWorker.swift`           | 95.51 % of 245  | 234    | 0         | 3        | 8             | 0       | `27e6c23707`, 31 December |
| `ScreenVisionMatcher.swift`           | 96.26 % of 481  | 453    | 10        | 18       | 0             | 0       | `27e6c23707`, 31 December |
| `UninstallWorker.swift`               | 84.76 % of 374  | 301    | 16        | 8        | 49            | 0       | `27e6c23707`, 31 December |
| `UpdateChannelFeed.swift`             | 88.89 % of 9    | 8      | 0         | 0        | 1             | 0       | `27e6c23707`, 31 December |
| `UpdatePromptTexts.swift`             | 98.25 % of 57   | 56     | 0         | 0        | 1             | 0       | `27e6c23707`, 31 December |
| `UpdaterCommandRouter.swift`          | 98.77 % of 162  | 160    | 0         | 1        | 1             | 0       | `27e6c23707`, 31 December |
| `UserOwnedLocationRelocation.swift`   | 91.61 % of 155  | 142    | 0         | 12       | 1             | 0       | `27e6c23707`, 31 December |

The guardian was at 79.76 % of 1571 on `82cd54676b`. Of the ten points, about five come from the 92
equivalents, which left the count, and the rest from new tests. The worker was at 81.87 %
on `6647517ef4`; 126 equivalents left its count since. Neither run judged the
equivalents again: the final one needs `--check-equivalents`. `main.swift` was at
71.03 %; what no test here reaches in it is mostly the start of the application
itself (windows, update panel, fonts), which only a Mac runs. The rows of these
files in `swift.survivors.tsv` come from these runs; the others are older.

Complete run of 2026-12-26 on `e293f815dd` with the lane of `f6817ffd69`: **72.31 %** of the 28,774 judged mutants (18,473 killed, 2,334 timeouts, 5,413 survived, 2,554 never reached), beside 629 the compiler refused and 596 not run. It was 29.51 % before the lot, with the code compiled for tests only still counted.

| File                                              | Score            | Survived | Never reached | Not run | Measure  |
| ------------------------------------------------- | ---------------- | -------- | ------------- | ------- | -------- |
| `OwnedSuspendedImageGuardian.swift`               | 99.16 % of 1429  | 11       | 1             | 0       | 31 Dec   |
| `RemapLeaseGuardian.swift`                        | 68.60 % of 1573  | 351      | 143           | 0       | this run |
| `RemapLeaseWorker.swift`                          | 74.75 % of 1865  | 322      | 149           | 2       | this run |
| `OwnedAutomationQueryWorker.swift`                | 92.47 % of 1275  | 3        | 93            | 4       | 31 Dec   |
| `ManagedPTYWorker.swift`                          | 100.00 % of 1281 | 0        | 0             | 3       | 31 Dec   |
| `ManagedHTTPWorker.swift`                         | 83.98 % of 1011  | 49       | 113           | 8       | 31 Dec   |
| `OwnedVirtualHIDDaemonReportMainOperation.swift`  | 68.19 % of 1185  | 311      | 66            | 0       | this run |
| `OwnedVirtualHIDDaemonReportObserver.swift`       | 58.64 % of 880   | 260      | 104           | 0       | this run |
| `main.swift`                                      | 62.06 % of 788   | 132      | 167           | 6       | this run |
| `OwnedProgramWorker.swift`                        | 99.87 % of 754   | 1        | 0             | 0       | 31 Dec   |
| `InstalledPhysicalSourceBridge.swift`             | 55.50 % of 618   | 152      | 123           | 0       | this run |
| `OwnedVirtualHIDDaemonReportRequestChannel.swift` | 69.32 % of 779   | 167      | 72            | 0       | this run |
| `OwnedRuntimeInstallWorker.swift`                 | 67.99 % of 731   | 154      | 80            | 0       | this run |
| `OwnedVirtualHIDDaemonReportStageOwner.swift`     | 61.09 % of 496   | 167      | 26            | 0       | this run |
| `ManagedOllamaAPIWorker.swift`                    | 99.49 % of 781   | 4        | 0             | 0       | 31 Dec   |
| `LoggerDatagramWorker.swift`                      | 99.77 % of 875   | 2        | 0             | 0       | 31 Dec   |
| `ManagedBootstrapDownload.swift`                  | 99.63 % of 1087  | 4        | 0             | 0       | 31 Dec   |
| `OwnedRuntimeInstallJournal.swift`                | 79.20 % of 827   | 151      | 21            | 0       | this run |
| `OwnedRuntimeCoreProvisionOwner.swift`            | 64.29 % of 462   | 123      | 42            | 0       | this run |
| `OwnedRuntimeCoreServiceOwner.swift`              | 73.86 % of 612   | 108      | 52            | 0       | this run |
| `OwnedRuntimeCorePlistCustody.swift`              | 70.25 % of 511   | 121      | 31            | 0       | this run |
| `OwnedRuntimeUserConsoleOwner.swift`              | 69.23 % of 468   | 92       | 52            | 0       | this run |
| `SuspendedImageProxyRelay.swift`                  | 100.00 % of 499  | 0        | 0             | 0       | 31 Dec   |
| `OwnedRuntimeBootstrapStageOwner.swift`           | 56.81 % of 301   | 93       | 37            | 0       | this run |
| `OwnedRuntimeCoreLaunchctl.swift`                 | 59.75 % of 323   | 92       | 38            | 0       | this run |
| `OwnedRuntimeServiceLifecycleLock.swift`          | 64.46 % of 332   | 63       | 55            | 0       | this run |
| `ManagedPACSource.swift`                          | 98.11 % of 318   | 1        | 5             | 1       | 31 Dec   |
| `OwnedRuntimeInstalledPeerOwner.swift`            | 77.72 % of 377   | 73       | 11            | 0       | this run |
| `UninstallWorker.swift`                           | 78.68 % of 380   | 31       | 50            | 0       | this run |
| `OwnedRuntimePublisherIdentity.swift`             | 83.85 % of 384   | 48       | 14            | 0       | this run |
| `NumberRowSourceProbe.swift`                      | 65.12 % of 172   | 3        | 57            | 3       | this run |
| `ManagedProxyRouteWorker.swift`                   | 82.61 % of 161   | 6        | 22            | 7       | 31 Dec   |
| `ManagedImageAlias.swift`                         | 100.00 % of 312  | 0        | 0             | 0       | 31 Dec   |
| `ScreenVisionMatcher.swift`                       | 89.96 % of 468   | 47       | 0             | 0       | this run |
| `OwnedVirtualHIDDaemonReportWorker.swift`         | 70.39 % of 152   | 34       | 11            | 0       | this run |
| `OwnedRuntimeInstallOwner.swift`                  | 89.23 % of 390   | 27       | 15            | 0       | this run |
| `ReleaseRenameWorker.swift`                       | 84.05 % of 257   | 33       | 8             | 0       | this run |
| `OwnedRuntimeFirstInstallOwner.swift`             | 74.34 % of 152   | 36       | 3             | 0       | this run |
| `OwnedRuntimeDownloadedHelper.swift`              | 81.03 % of 174   | 6        | 27            | 0       | this run |
| `OwnedRuntimeBuildValidationEntry.swift`          | 76.42 % of 123   | 28       | 1             | 0       | this run |
| `ManagedCertificateAuthorities.swift`             | 86.52 % of 89    | 0        | 12            | 0       | 31 Dec   |
| `EmbeddedProcessExitMonitor.swift`                | 58.93 % of 56    | 22       | 1             | 0       | this run |
| `UserOwnedLocationRelocation.swift`               | 85.90 % of 156   | 20       | 2             | 0       | this run |
| `FormerIdentityMigration.swift`                   | 83.49 % of 109   | 16       | 2             | 0       | this run |
| `OwnedRuntimeCoreExitObservation.swift`           | 64.71 % of 51    | 18       | 0             | 0       | this run |
| `OwnedRuntimeInstallMainOperation.swift`          | 93.08 % of 260   | 10       | 8             | 0       | this run |
| `EmbeddedEngineRename.swift`                      | 19.05 % of 21    | 0        | 17            | 0       | this run |
| `PreviousCopyRetirement.swift`                    | 68.52 % of 54    | 0        | 17            | 0       | this run |
| `KeychainTokenWorker.swift`                       | 88.73 % of 142   | 16       | 0             | 0       | this run |
| `OwnedVHDReportCapture.swift`                     | 69.39 % of 49    | 10       | 5             | 0       | this run |
| `InputSourceSelectionWorker.swift`                | 81.82 % of 77    | 6        | 8             | 0       | this run |
| `KeyboardSourceProbe.swift`                       | 88.39 % of 112   | 4        | 9             | 0       | this run |
| `OwnedVirtualHIDDaemonReportClock.swift`          | 67.50 % of 40    | 13       | 0             | 0       | this run |
| `LauncherInstanceOwnership.swift`                 | 86.30 % of 73    | 9        | 1             | 0       | this run |
| `MenuFontRegistration.swift`                      | 75.00 % of 40    | 0        | 10            | 0       | this run |
| `InputSourceUpgradeWorker.swift`                  | 87.67 % of 73    | 6        | 3             | 0       | this run |
| `OwnedRuntimeVirtualHIDProvisionOwner.swift`      | 85.25 % of 61    | 4        | 5             | 0       | this run |
| `PermissionDragPanel.swift`                       | 89.16 % of 83    | 1        | 8             | 100     | this run |
| `OwnedLogDirectory.swift`                         | 93.18 % of 88    | 5        | 1             | 0       | this run |
| `CopyHandover.swift`                              | 71.43 % of 14    | 0        | 4             | 0       | this run |
| `LauncherLocalization.swift`                      | 92.73 % of 55    | 1        | 3             | 0       | this run |
| `UpdaterCommandRouter.swift`                      | 97.55 % of 163   | 3        | 1             | 0       | this run |
| `EmbeddedChildActivity.swift`                     | 70.00 % of 10    | 0        | 3             | 0       | this run |
| `EmbeddedFatalReport.swift`                       | 95.31 % of 64    | 2        | 1             | 0       | this run |
| `StoppedGuardian.swift`                           | 100.00 % of 2    | 0        | 0             | 0       | 31 Dec   |
| `LoginStartupWorker.swift`                        | 97.06 % of 68    | 1        | 1             | 0       | this run |
| `CatalogUpdateUserDriver.swift`                   | 99.07 % of 107   | 0        | 1             | 0       | this run |
| `LauncherConstants.swift`                         | 80.00 % of 5     | 1        | 0             | 0       | this run |
| `OwnedRuntimeIdleServiceEntry.swift`              | 97.73 % of 44    | 1        | 0             | 0       | this run |
| `OwnedRuntimeServiceRepairEntry.swift`            | 96.88 % of 32    | 1        | 0             | 0       | this run |
| `POSIXCompatibility.swift`                        | 88.89 % of 9     | 0        | 1             | 0       | this run |
| `UpdateChannelFeed.swift`                         | 88.89 % of 9     | 0        | 1             | 0       | this run |
| `UpdatePromptTexts.swift`                         | 98.25 % of 57    | 0        | 1             | 0       | this run |
| `ShortcutCatalogue.swift`                         | 100.00 % of 100  | 0        | 0             | 0       | this run |
| `InputMonitoringAccessWorker.swift`               | 100.00 % of 27   | 0        | 0             | 0       | this run |
| `KeyboardGeometry.swift`                          | 100.00 % of 39   | 0        | 0             | 0       | this run |
| `LuaSourceSelection.swift`                        | 100.00 % of 26   | 0        | 0             | 0       | this run |
| `OwnedVirtualHIDDaemonReportProtocol.swift`       | 100.00 % of 63   | 0        | 0             | 0       | this run |
| `PrivacyAccessWorker.swift`                       | 100.00 % of 37   | 0        | 0             | 0       | this run |
| `ScreenVisionCaptureKit.swift`                    | — of 0           | 0        | 0             | 36      | this run |
| `ScreenVisionWorker.swift`                        | — of 0           | 0        | 0             | 305     | this run |
| `UpdateConsentPolicy.swift`                       | 100.00 % of 12   | 0        | 0             | 0       | this run |
| `UpdatePromptPanel.swift`                         | — of 0           | 0        | 0             | 117     | this run |

`swift.survivors.tsv` lists every line behind these figures: `survived` (tests ran
the code and did not notice) and `uncovered` (no test here ran it). « Not run »
counts the mutants that lead to a call only a Mac answers.

## Administrator rights (part 2, 30 December)

The 28 files `OwnedRuntime*`, `OwnedVirtualHID*` and `OwnedVHD*` (`ReportProtocol` had
no survivor to begin with). Tests only, except the
nine repairs below that the maintainer allowed. Two tools made them possible, both for Linux only (a Mac
skips those tests):

- `AdministratorRoom.swift`: a copy of the test process in a namespace and a root
  folder of its own, where it is really the administrator. The cage of the lane
  became the whole disk of a test for that (`cage.sh`).
- `SystemCalls.swift`: that copy answers its own system calls, so a failure of the
  disk, a file replaced between two looks or another account happens at one exact
  call, in every run. « Only a race shows it » is no longer a reason to leave a
  mutant.

A removed lock is judged without a race too: the test takes the object's own lock
(through `Mirror`), and the call on another thread must wait for it.

### Faults found, nine of them repaired

The first four concern code that runs as administrator or starts a helper. Each of the
five has a commit and a test of its own (`OwnedRuntimeFaultProofTests.swift`, and
`OwnedRuntimeConsoleTurnsTests.swift` for the fifth), seen red on the code before it. None has run on a real Mac yet: try them there first.

1. `OwnedRuntimeInstallScratch.init` (`067f22f5e9`): a refused copy closed its folder
   numbers twice, the second time perhaps under another thread. `deinit` alone closes
   them now.
2. `OwnedVirtualHIDDaemonReportMainOperation.queryPurpose` (`808aa44cbe`): a helper
   that ignores the stop request outlived the launcher. It is now ended after a
   bounded time.
3. The same function (`11de3c941b`): when closing the launcher's own pipe ends failed
   just after the helper was created, the helper stayed suspended for ever. It is now
   ended before the function returns.
4. `OwnedVirtualHIDDaemonReportStageOwner.retire` (`7560471b27`): an entry removed just
   before a failed look at its folder never had its number closed. The next try does.

5. `OwnedRuntimeUserConsoleOwner.run()` (`1cd88a8c0e`): a stop asked after
   `requestStart()` and before the child exists was recorded as the failure
   `admission`. It is no failure any more. Nothing reads `failure()` today, so a user
   saw nothing of it.

Four more were read in the code by the account of the C mutants, then reproduced and
repaired here on 31 December, one commit and one test each. All four are proven on
Linux only:

6. `OwnedSuspendedImageGuardian` (`24717b3d85`, `SuspendedImageListenerDebtTests.swift`):
   when the folder of its listener could no longer be changed, the guardian of the
   local AI tried for ever to remove that listener and never ended, both when it
   refused to start and at its normal end. It now tries during
   `listener_release_grace_ms`, then leaves the folder; its normal end then answers 74.
7. `InstalledPhysicalSourceBridge` (`7c2b3f1dbb`), `OwnedRuntimeUserConsoleOwner`
   (`568ffe97ae`) and `OwnedVirtualHIDDaemonReportMainOperation` (`4edac256a4`): a
   caller that ignores the end of its children (SIGCHLD) passes that on to the
   launcher, and the system then forgets how a child ended. Each now asks for it again
   before it starts one. Seven owners were named; the four others already did
   (`prepareLeaseChildReaping`).

The lane now runs the listener channel of the guardian on Linux (`235d435cc9`), so
eight of its tests left `needs-mac-tests.json`.

A helper of a test named as a member of NSObject (`copy()`) compiles on Linux and not
on a Mac, where a test case is an NSObject: run 52882560565 built no launcher test for
that. `npm run test:launcher-test-helper-names` refuses such a name on every system.

Noted only, not repaired:

8. Never read or never called: `OwnedRuntimePublisherSignature.information(_:role:)`,
   `OwnedRuntimeInstalledPublisher.fixtureObserveOriginalTree`,
   `scriptReturned` of the report's main operation, `publisherAttempted` and
   `treeAttempted` of its stage, `routePath` of its request channel, `firstErrno` and
   `closeError` of its observer. Their mutants are declared equivalent for that
   reason and go away with them.

### Measure

Each file was measured again with the repaired lane, 10,509 mutants in all, and the
declared equivalents were judged too (`--check-equivalents`). « Before » counts the
lines of the file in `swift.survivors.tsv` at `cd196e4de7`, which the older lane had
judged; the other columns are this branch, on Linux. The score leaves out what the compiler
refuses and what is declared equivalent, one by one, with its reason.

A timeout counted here only when it happened twice, as the lane of the repository does
since. It took one before, and this machine stalled once: two mutants declared equivalent then came out as
« timeout ». All 492 timeouts were judged again under that rule: 432 stayed, 58 became
ordinary kills, and those two came out as equivalent again. `OwnedRuntimeUserConsoleOwner.swift` was
measured again after its repair (`1cd88a8c0e`): the same mutants are left.

| File                                              | Before | Survived | Never reached | Equivalent | Score       |
| ------------------------------------------------- | ------ | -------- | ------------- | ---------- | ----------- |
| `OwnedRuntimeBootstrapStageOwner.swift`           | 130    | 0        | 12            | 28         | 95.60 %     |
| `OwnedRuntimeBuildValidationEntry.swift`          | 29     | 0        | 1             | 0          | 99.19 %     |
| `OwnedRuntimeCoreExitObservation.swift`           | 18     | 0        | 0             | 5          | 100.00 %    |
| `OwnedRuntimeCoreLaunchctl.swift`                 | 130    | 4        | 22            | 28         | 91.19 %     |
| `OwnedRuntimeCorePlistCustody.swift`              | 152    | 0        | 13            | 34         | 97.27 %     |
| `OwnedRuntimeCoreProvisionOwner.swift`            | 165    | 0        | 13            | 18         | 97.09 %     |
| `OwnedRuntimeCoreServiceOwner.swift`              | 160    | 0        | 12            | 33         | 97.92 %     |
| `OwnedRuntimeDownloadedHelper.swift`              | 33     | 0        | 0             | 9          | 100.00 %    |
| `OwnedRuntimeFirstInstallOwner.swift`             | 39     | 0        | 0             | 3          | 100.00 %    |
| `OwnedRuntimeIdleServiceEntry.swift`              | 1      | 0        | 0             | 0          | 100.00 %    |
| `OwnedRuntimeInstallJournal.swift`                | 172    | 0        | 13            | 34         | 98.36 %     |
| `OwnedRuntimeInstallMainOperation.swift`          | 18     | 0        | 4             | 4          | 98.46 %     |
| `OwnedRuntimeInstallOwner.swift`                  | 42     | 8        | 4             | 9          | 96.85 %     |
| `OwnedRuntimeInstallWorker.swift`                 | 234    | 7        | 41            | 22         | 93.20 %     |
| `OwnedRuntimeInstalledPeerOwner.swift`            | 84     | 0        | 0             | 18         | 100.00 %    |
| `OwnedRuntimePublisherIdentity.swift`             | 62     | 1        | 7             | 16         | 97.83 %     |
| `OwnedRuntimeServiceLifecycleLock.swift`          | 118    | 0        | 18            | 16         | 94.30 %     |
| `OwnedRuntimeServiceRepairEntry.swift`            | 1      | 0        | 0             | 0          | 100.00 %    |
| `OwnedRuntimeUserConsoleOwner.swift`              | 144    | 0        | 23            | 32         | 94.80 %     |
| `OwnedRuntimeVirtualHIDProvisionOwner.swift`      | 9      | 0        | 0             | 1          | 100.00 %    |
| `OwnedVHDReportCapture.swift`                     | 15     | 0        | 0             | 4          | 100.00 %    |
| `OwnedVirtualHIDDaemonReportClock.swift`          | 13     | 2        | 0             | 10         | 93.33 %     |
| `OwnedVirtualHIDDaemonReportMainOperation.swift`  | 377    | 0        | 3             | 57         | 99.74 %     |
| `OwnedVirtualHIDDaemonReportObserver.swift`       | 364    | 0        | 0             | 83         | 100.00 %    |
| `OwnedVirtualHIDDaemonReportProtocol.swift`       | 0      | 0        | 0             | 0          | 100.00 %    |
| `OwnedVirtualHIDDaemonReportRequestChannel.swift` | 239    | 1        | 0             | 42         | 99.86 %     |
| `OwnedVirtualHIDDaemonReportStageOwner.swift`     | 193    | 0        | 13            | 26         | 97.26 %     |
| `OwnedVirtualHIDDaemonReportWorker.swift`         | 45     | 7        | 0             | 4          | 95.27 %     |
| **All**                                           | 2987   | 30       | 199           | 536        | **97.65 %** |

Measured again on 31 December after their repair: the two lines of `UserConsoleOwner`
and `ReportMainOperation`. Two things that run taught:

- On a busy machine three mutants of the capture bridge declared equivalent came out as
  killed, by tests that have nothing to do with them, and as equivalent when judged
  again alone. A kill is believed at once, so a few false ones may hide in any score
  here.
- Two locks of `ReportMainOperation` (349, 387) are judged by threads that must meet by
  luck, for the lock of a static list cannot be held from a test. The test noticed a
  missing one in 47 and 27 runs of 60. Since `90c55dab72` it counts the owners the list
  lost, and notices it in 60 and 48 runs of 60, never when the locks are there. The
  second may still come out as a survivor by bad luck.

Measured a third time on 31 December, once `dev` had changed eight of the files and
the three parts were joined: no new survivor. The measure showed that an answer of the
meeting place could keep its lock (`failed()`), which only luck had noticed before;
each such question has its test now (`VHIDReportMainWrongHelperTests.swift`).

### What the Mac showed (run 52946359518, macOS 26)

The launcher compiled there with the tests of the three parts. The classes of this part
were not all reached: the job ended at its limit of 15 minutes, on a test that waited
for ever. The part of the suite that holds them runs in one process on a Mac, and one
per test here, which hid these faults of the tests; no fault of the launcher is known from it:

- Each code object of Security keeps the running program open on a Mac. The fixtures
  made their own for every test and one of them was never let go. With that imitated
  on Linux, one process held 1,682 files, and tests that count or limit files failed or
  hung. They share one set now (`OwnedRuntimeFixtureCode.swift`), and 239 is the most.
- Scans of the file numbers stopped at 256 or 512. They use `possibleDescriptors()` now.
- A test of a delay started a program at each word, which costs a busy Mac more than
  the delay it looks for.
- Found by reading, in a test that run did not reach: on a Mac a write to a socket
  whose other end only stopped reading gives no error.

Once, `InstalledPhysicalSourceTests` ended with 77 where 70 was expected (« an empty
line »). The cause is not known; its message now says which step refused.

**Second run** (53025582974, macOS 26): those repairs hold, and that test was green. The
part passed 1,116 tests, failed 25, and stopped again on a wait without an end, so most
`VHIDReport*` classes have still not run on a Mac. Again no fault of the launcher:

- `/tmp` is `/private/tmp` on a Mac, and `standardizedFileURL` spells it `/tmp` again.
  The launcher then took the test's helper for another program: 20 tests and the endless
  wait. With this spelling imitated on Linux the same tests fail with the same values,
  and all pass with the repaired folder (`VHIDReportFixture.folder()`).
- `wait()` now ends after 30 s in every test of the launcher (`TestWaits.swift`).
- 37 is `EALREADY` on a Mac, which the start of the Core rightly accepts; `chmod` takes
  fewer than 128 entries, so `InstallWorker` 292 is not asked at its exact limit; the
  keyboard module's test went through the `/var` alias; a fast Mac removed a file before
  the test's other thread shrank it.

These repairs have not run on a Mac yet.

### Left to a Mac, or to nobody

Every line is in `swift.survivors.tsv`. None is declared equivalent.

- **Access lists** (`acl_valid`, `acl_get_entry`, `acl_free`, in
  `BootstrapStageOwner` 122–123, `CoreLaunchctl` 64, `CorePlistCustody` 138–140,
  `CoreProvisionOwner` 122–123, `CoreServiceOwner` 308, `InstallJournal` 80–83,
  `InstallWorker` 262, 279–293 and 392, `ServiceLifecycleLock` 137–139,
  `ReportStageOwner` 79–81): Linux has no macOS access list, so no file here can
  carry one.
- **Apple's signature** (`CoreLaunchctl` 48–50, `InstallOwner` 22–33,
  `InstallMainOperation` 54, `PublisherIdentity` 62, 238 and 256,
  `BuildValidationEntry` 11, `ServiceLifecycleLock` 94–97, `InstallWorker` 44): the
  Security framework itself, or a program signed as the launcher or the installer.
  `PublisherIdentity` 256 and `InstallOwner` 22 wait for a build signed by the project;
  `InstallOwner` 29 and 31 are asked by `OwnedRuntimeInstallOwnerSignatureTests` on a Mac.
  A condition replaced by `true` leaves out the call it holds: `InstallOwner` 22 and 31
  would then refuse every program, a well signed one too, so they are no equivalents.
- **AppleScript** (`InstallMainOperation` 62, `ReportMainOperation` 22): the
  administrator prompt; a test for a Mac exists.
- **The native configuration of the session** (`UserConsoleOwner` 19–38): needs a
  user session of macOS.
- **An empty character or a slash in a name** (`InstallWorker` 135 and 297): Foundation
  on Linux lets no such name reach the line. `OwnedRuntimeInstallNameTests` asks for it
  where the system gives one, and is skipped, saying so, where it does not.
- **`sun_len`** (`ReportRequestChannel` 139): the field does not exist on Linux;
  `VHIDReportWireDefaultsTests` reads it on a Mac.
- **Nobody can show them on demand**: the same instant read twice from the clock
  (`CoreLaunchctl` 122, 134, 150), a clock read in the very first nanosecond of a
  second (`ReportClock` 8), a start that fails yet gives a process number
  (`CoreLaunchctl` 114), no memory left for a few words (`ReportMainOperation` 183,
  185), and seven locks of two private objects that live inside one call
  (`ReportWorker` 110 to 150), whose absence only a rare race would show.

## The split of the survivors

Three parts that share no source file; each session writes its tests in new files
named after its sources. The counts are the lines of `swift.survivors.tsv`
when the split was made; the guardian has 149 left, the worker 118, `main` 162 and
the capture bridge 57, and
the 28 smaller files of this part 260 together (64 survived, 196 are
reached by no test; most of these need a Mac).

1. **Keys and the start of the application** (1,977, 32 files): `RemapLeaseGuardian`
   (494), `RemapLeaseWorker` (471), `main` (299), `InstalledPhysicalSourceBridge`
   (275), then every file that is in neither of the two other parts. A fault here
   leaves a key stuck or the keyboard dead: it comes first.
2. **What runs with administrator rights** (2,987, 27 files): every `OwnedRuntime*`,
   `OwnedVirtualHID*` and `OwnedVHD*`.
3. **Network, programs and the local AI** (3,003, 14 files):
   `OwnedSuspendedImageGuardian` (568), `OwnedAutomationQueryWorker` (468),
   `ManagedPTYWorker` (388), `ManagedHTTPWorker` (387), `OwnedProgramWorker` (276),
   `ManagedOllamaAPIWorker` (186), `LoggerDatagramWorker` (178),
   `ManagedBootstrapDownload` (176), `SuspendedImageProxyRelay` (132),
   `ManagedPACSource` (112), `ManagedProxyRouteWorker` (53), `ManagedImageAlias`
   (52), `ManagedCertificateAuthorities` (25), `StoppedGuardian` (2).

## What is left, in three kinds

- **Equivalents: 385**, 92 in `RemapLeaseGuardian.swift`, 126 in
  `RemapLeaseWorker.swift`, 24 in `main.swift`, 74 in
  `InstalledPhysicalSourceBridge.swift` and 69 in twelve small files. A second reader tried to refute each draft. Of the 114 of
  the guardian more than twenty were shaken and left the list; of the 129 of the worker
  three were refuted and left it, ten got a corrected reason; of the 77 of the small
  files eight were refuted. One refusal showed a
  difference that is tested now: the error a caller reads after a socket was refused. Many survivors of the other files are one of several looks in a row at
  the same proof (file still the same, launcher still the same, lock taken): one is
  equivalent only while the other look stands, and its entry must name that look.
- **Only a Mac can run them**, not equivalents: Apple Events and the Shortcuts
  catalogue (`OwnedAutomationQueryWorker`), everything after the signed image is
  admitted (`OwnedSuspendedImageGuardian`), service registration, and the tests of
  `tools/mutation/swift/needs-mac-tests.json` with their reasons. Never measured at
  all: `ScreenVisionWorker`, `UpdatePromptPanel`, `ScreenVisionCaptureKit`, the
  window part of `PermissionDragPanel`, and the C and C++ of
  `CPOSIXCompatibility`.
- **Open**: all the rest. The largest gain is `OwnedSuspendedImageGuardian` (the
  local AI server): it needs its signature and image questions passed in, as the
  other owners have, so shipped code and a second Mac run.

## Network, programs and the local AI (part 3 of the split)

Tests in new files; two small faults found and repaired, told at the end. Every equivalent of the
configuration was judged by a second reader who tried to refute it. One came later
(`OwnedSuspendedImageGuardian` 321, the third `&&`): its reason is that of `SuspendedImageProxyRelay` 233.

The fourteen files are at **96.69 %** (9,547 dead of 9,874 judged), measured 31 December with
`--check-equivalents`. What is not dead is in one of five groups:

| Group                                       | Mutants              |
| ------------------------------------------- | -------------------- |
| (a) a test on Linux can still kill it       | 0                    |
| (b) only a Mac can judge it                 | 314 and 23 never run |
| (c) equivalent, declared with its proof     | 660                  |
| (d) needs a change of the launcher's source | 4                    |
| (e) an instant that no test can choose      | 8                    |

**(a) How a refusal of the system is ordered.** An earlier version of this page said that no test
could order `openpty`, `fsync` or a socket option to fail without a source change. That was wrong.
`SystemAnswerFixture` puts functions of the same name before those of the C library, so a test says
what a call answers, and in which order, with no change of the launcher.

**(b) Only a Mac can judge.** By cause:

- Apple's network, certificates and proxies: the table below. The functions ending in `needsMac()`
  stay without a stand-in, or the test would judge the stand-in.
- `OwnedAutomationQueryWorker` 22, 295, 623, 645 to 715, 740 to 760: Apple Events, the opening
  of the Shortcuts service and the signature of a program.
- `OwnedSuspendedImageGuardian` 37 and 38, `OwnedProgramWorker` 30, `ManagedBootstrapDownload` 55:
  the kinds of number that Apple's JSON gives. A version written 0.99999999999999999999 would tell.
- `ManagedOllamaAPIWorker` 323 and 348: the process list and a stop asked from outside
  (`ManagedOllamaRoleTests/testEachStopSignalCancelsIt`).
- `LoggerDatagramWorker` 1246: urgent data on a socket.

The proof that an engine listens (`V1 LISTENER_BOUND`) is judged on Linux since part 2 opened the
channel there: `SuspendedImageListenerBoundTests` starts a copy of Perl as the admitted image, which
reaches the channel itself. On a Mac it copies `/usr/bin/perl5.*`; no Mac has run it yet.

**(d) A change of the source**, not made, for the maintainer to decide:

- `ManagedHTTPWorker` 272 to 277 (4 mutants): the answer is the network of the machine. Smallest
  change: pass in the function that reads the network store, with Apple's as its default. This file
  is under a reviewed reference that only the maintainer renews.

**(e) An instant.** `OwnedSuspendedImageGuardian` 499, 502, 503 and 593: the time runs out, or a
file changes, between two looks a few microseconds apart. No test can place the change there on purpose.

Two pitfalls for whoever adds a test:

- A mutant of a chain `a && b && c` is numbered from the outermost operator, the last in the text:
  read it that way before you judge an entry's `occurrence`.
- The switch that wakes a mutant reads its file at the launcher's first woven call. A test that
  refused every `read` before that call saw no mutant at all, and all of them survived. The fixture
  now makes one harmless call first; 26 survivors died with that change alone.

One mutant is in no group: the name of the queue in `LoggerDatagramWorker` 1142 is only shown by a
debugger, and its entry would quote the product's name.

### Survivors that need Apple's code (network files)

Expected from reading, not measured: only a run on a Mac says which mutants die. "Exists" is a
test of the branch that Linux leaves out (`needs-mac-tests.json`); "new" is one of
`ManagedNetworkAppleAnswersTests`, written here and never run on a Mac yet.
The diagnostic lines of `ManagedHTTPWorker` (`managedHTTPFixtureStage`, `fputs`) are compiled
for tests only and are left out of the table.

| File                            | Lines                          | Apple's API                                                  | XCTest that should kill them                                                                                                                                                                                                                      |
| ------------------------------- | ------------------------------ | ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ManagedHTTPWorker`             | 130 to 135, 372 to 385, 390    | `CFNetworkExecuteProxyAutoConfigurationScript`, run loop     | exists: `testActualCFNetworkPACPreservesHTTPPathAndOrderedNativeChoices` (the answer); new: `testAScriptThatFailsNamesNoRoute`, `testAScriptIsNotAskedOnceItsTimeIsOver`. No test of a script that never ends: nothing says Apple's code stops it |
| `ManagedHTTPWorker`             | 175, 183, 189 to 217, 223, 224 | `CFNetworkCopyProxiesForURL`                                 | exists: `testResolvedNativePACOwnsDiscoveryWithoutReadingForeignMetadata`, `testWPADUnresolvedNativeStateNeverFallsBackToInitialDirectOrFixedProxy`                                                                                               |
| `ManagedHTTPWorker`             | 184, 218, 309, 310             | the same                                                     | new: `testTheProxiesOfAScriptAreCounted`, `testTheProxiesOfADiscoveredScriptAreCounted`                                                                                                                                                           |
| `ManagedHTTPWorker`             | 228                            | the same, discovery                                          | exists: `testDHCPMetadataOwnsRealPACURLRoutesAndRefusesInvalidDiscoveryBeforeNetwork`                                                                                                                                                             |
| `ManagedHTTPWorker`             | 272 to 277                     | `SCDynamicStoreCopyDHCPInfo`, `SCDynamicStoreCopyValue`      | none: the answer is the network of the machine. A test would need the store to be passed in, a source change                                                                                                                                      |
| `ManagedHTTPWorker`             | 587, 588, 705 to 718, 904      | `URLSession` through a proxy, `kCFErrorDomainCFNetwork`      | exists: `testRealNativeTLSFullURLPACOrderedFallbackAndOwnedClosure` (refused first proxy, then the second); new: `testAProxyNobodyHoldsLeadsToTheNext`, `testAProxyThatStoppedInItsAnswerDoesNotLeadToTheNext`                                    |
| `ManagedHTTPWorker`             | 699, 700, 713, 755             | proxy sign-in (407)                                          | exists: the same test, which asks only for a failure; new: `testAProxyThatWantsANameIsTheReasonTold`                                                                                                                                              |
| `ManagedHTTPWorker`             | 736 to 738                     | `URLSessionTaskMetrics`                                      | new: `testAProxyThatStoppedInItsAnswerDoesNotLeadToTheNext`, `testAProxyThatLeftWithoutAWordDoesNotLeadToTheNext`                                                                                                                                 |
| `ManagedHTTPWorker`             | 745, 750, 757 to 774           | `SecTrust`, server certificate questions                     | exists: `testNativeCustomAnchorsPreserveHostnameAndDefaultRefusal`                                                                                                                                                                                |
| `ManagedHTTPWorker`             | 893, 908                       | none                                                         | to write on any system if a route the policy refuses can be given; to be checked                                                                                                                                                                  |
| `ManagedPACSource`              | 276 to 283                     | `SecTrust`                                                   | exists: `testRealPACSourceTrustAnchorsPreserveHostnameAndDowngradeRefusal`                                                                                                                                                                        |
| `ManagedPACSource`              | 180                            | `URLSession` proxy settings                                  | not written: with a proxy in the system settings, the PAC is still fetched directly. It changes the settings of the Mac, so a hosted one only                                                                                                     |
| `ManagedProxyRouteWorker`       | 62 to 83                       | `NWConnection`                                               | exists: `testNativeTcpProbeReachesListenerAndRetiresConnection`; new: `testAClosedPortIsKnownWithoutWaitingForTheWholeTime`                                                                                                                       |
| `ManagedProxyRouteWorker`       | 127 to 135                     | `CFNetworkCopyProxiesForURL`                                 | exists: `testAPacThatSaysDirectIsExportedAsDirect`                                                                                                                                                                                                |
| `ManagedCertificateAuthorities` | 97 to 100                      | `SecTrustSetAnchorCertificates`, `SecTrustEvaluateWithError` | exists: `testNativeCustomAnchorsPreserveHostnameAndDefaultRefusal`; new: `testTheCertificatesOfTheMacStillCountBesideAnAddedOne`, which also refuses an empty list                                                                                |
| `ManagedBootstrapDownload`      | 55                             | `NSNumber.objCType`                                          | exists: `testAnIntegerIsNeitherADecimalNorABooleanNorNegative`                                                                                                                                                                                    |

Left out, because no Apple answer decides them: races (PAC 156, 162, 213, 318), files changed
between two looks (bootstrap 334 to 377, certificates 50 and 53).

Learned here: Foundation for Linux keeps only the whole seconds of a timeout, so a
transfer with less than one second left is refused at once and its test passes
without a transfer. Give it more, and check the time it took.

Two faults of the launcher, repaired with the maintainer's agreement, one commit each, with a
test seen red on Linux:

- `ManagedPTYWorker`: once 64 KiB of an installer's output waited for a reader, the guardian
  still watched the terminal, which had more to give, so `poll` answered at once and used a
  whole processor core until somebody read. It now watches the terminal only while it has room
  (`testAGuardianSleepsWhileNobodyReadsALongOutput`: 2.09 s of processor time for 2.1 s before).
- `SuspendedImageProxyRelay`: a refused relay gave its number back but stayed marked as ended, so
  a second `start` on the same object refused a relay slow to say its line and left it running.
  Each start now begins anew (`testARelayStartedAfterARefusalIsWaitedForAndEnded`). The guardian
  makes a new object for each start, so nothing met it.

## Decisions taken

- System calls are passed in through small structs whose defaults are the real
  ones. `test-macos-owned-runtime-code-hash-rule.cjs` refuses a shipped line that
  gives one another answer.
- Repeated looks before an administrator prompt are never merged to raise a score.
- No more shipped change before the Mac result, but the repair of a proven fault,
  one commit and one test each, as the maintainer agreed on 30 December.
- Code compiled for tests only is out of the score, with its reason.

## Repairs in the branch, each with a test seen red

`118f85b8d1`, `f0ed81cffb`, `20cdd2dd26`, `9b89961e8d`, `f44f5bf0fc`, `cc8d13aa64`,
`996bfb507e`, `5a867ae77b`, `f4a71df96a`, `2d21731145`, `087971b37b`, `0709cb4328`,
`398e7e52f3`, `14087863f5`, `3b0f4b7f40`. All were reproduced on Linux only.

## Pitfalls

- `NumberRowSourceProbe.swift` and `ManagedHTTPWorker.swift` are pinned by hash or
  byte for byte; several Lua and Node checks read the launcher's sources.
- What reading the screen refuses is one shared list, `auto_click_refusal_vectors.json`:
  Windows, macOS (`ScreenVisionRefusalVectorsTests`) and Linux all replay it.
- The push hook builds the launcher's tests on Linux (`swift-launcher-linux`) but runs
  none: after a join of the parts, run them in one process before the push.
- XCTest keeps every test's object until the run ends: what a property holds is not
  released with the test. Linux also hides a file number behind a blocked `accept`.
- `Mirror` copies every part declared before the one asked for: watching a running
  owner through it copies lists its thread is filling, and the program dies later in
  an innocent test. A build with `--sanitize=address` (the stand-ins of
  `SystemAnswerFunctions.swift` turned off) names such a fault at once.
- A test that refuses `read` before the first woven call makes every mutant look alive:
  the switch reads its file then. Make one harmless woven call first.
- `requestRetirement` and `withBootstrapStageRemoval` have no caller in the product.
- The report role is started by no menu. A menu that starts it must call
  `requestStop()` from its Cancel.
- Do not measure while a push runs: timed Windows tests under Wine and
  `test:metrics-filter-cache` (256 MB a shard) go red on a busy machine.
- `OwnedSuspendedImageTests` checks closed files by number only (line 534); run it
  again alone if it is the only red on a Mac.
- A stopped Wine run leaves `.ergopti_native_retirement_child_*.ahk` in
  `apps/ergoptia/src/windows/tests`; delete it or `test:check-scans` stays red.
- The verdict cache is not pushed.

## Not pushed

Nothing of value: only helper scripts and reports of the session's container.
