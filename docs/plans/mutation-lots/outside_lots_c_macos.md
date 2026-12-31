# Mutation lot outside_lots_c_macos

The C of the macOS launcher: `{ergoptia.macos}/launcher/Sources/CPOSIXCompatibility/*.c`. It starts and stops the
programs the application owns, and says who speaks to it. Branch `mutation/outside_lots_c_macos`, lane `c`,
configuration `tools/mutation/modules/outside_lots_c_macos.mutation.json`, which no other lot shares. The lane
and the other C files belong to `outside_lots_c`.

## State on 31 December: closed

| File                                 | Mutants | Killed by a red test | Killed by a time limit | Equivalent | Do not compile |
| ------------------------------------ | ------: | -------------------: | ---------------------: | ---------: | -------------: |
| `OwnedProgramCompatibility.c`        |    1362 |                 1331 |                      0 |         31 |              0 |
| `LoopbackListenerCompatibility.c`    |     913 |                  871 |                      0 |         23 |             19 |
| `OwnedListenerEventCompatibility.c`  |     584 |                  547 |                      5 |         32 |              0 |
| `OwnedImageAliasCompatibility.c`     |     512 |                  505 |                      0 |          7 |              0 |
| `OwnedSuspendedImageCompatibility.c` |     357 |                  349 |                      0 |          8 |              0 |
| `OwnedVHDReportSocketIdentity.c`     |     301 |                  282 |                      0 |         19 |              0 |
| `CPOSIXCompatibility.c`              |      96 |                   96 |                      0 |          0 |              0 |
| `OwnedRuntimeLifecycleContract.c`    |       1 |                    1 |                      0 |          0 |              0 |
| **Total**                            |    4126 |                 3982 |                      5 |        120 |             19 |

What stands under `ERGOPTI_GUARDIAN_TEST_SUPPORT` is absent from the release, so it is not listed.

The closing run, about seven minutes on four cores; the last one started without any kept verdict:

    node tools/mutation/run.cjs tools/mutation/modules/outside_lots_c_macos.mutation.json \
      --check-equivalents --workers=4 --report=<outside the checkout>.json

## Faults repaired

Each has a test that was red before the repair.

- **A guardian that never ended.** When the private folder or the socket of the model server's channel could not be
  made (a full disk), the channel held them for possible all the same and refused its own end; the guardian then
  waited for it forever. A failed `mkdtemp` or `bind` now leaves no such debt. The same reservation in the archive
  owner of Linux is wanted: it writes in any folder the user chose, where a link can succeed and be reported as
  failed, and nothing waits for it without an end. Windows has no such owner.
- **A search that named a listener it refused.** With two processes sharing the connection, or when the time ran out
  after a first one, `ergopti_listener_discover` answered an error and left one of them in the identity. No caller
  read it. No other system has this search.

## Seen and not repaired

- When the new folder of the channel cannot be opened after it was made, or the new socket cannot be looked at, its
  name stays and the guardian waits forever: nothing proves the name is ours. A lack of descriptors, a disk error, or
  another program of the same user that takes away or replaces the name in between leads there, as does a socket name
  already taken when ours is bound. The way out is a bounded wait in `OwnedSuspendedImageGuardian.swift`
  (`refuseBeforeChild`).
- When the lease of an image alias is made and cannot be opened, its empty folder stays for the same reason.
- A worker started with `SIGCHLD` ignored would lose its child to the kernel: the poll then answers `ESRCH` without an
  end, and a cancellation could signal a group whose number was given again. `RemapLeaseWorker.swift` and
  `OwnedRuntimeCoreLaunchctl.swift` restore the signal first. Seven others do not: `OwnedProgramWorker`,
  `OwnedAutomationQueryWorker`, `ManagedPTYWorker`, `OwnedSuspendedImageGuardian`,
  `OwnedVirtualHIDDaemonReportMainOperation`, `InstalledPhysicalSourceBridge` and `OwnedRuntimeUserConsoleOwner`.
  Nothing seen starts them that way. The way out is `ergopti_owned_child_reaping_restore()` at their start, in Swift.

## The scripted kernel

- The constants and the types of `tools/test/support/darwin_portable/darwin.h` were compared one by one with
  Apple's published headers: they agree.
- One answer macOS cannot give was removed: a device number above 32 bits (`dev_t` has 32 bits there). The two
  mutants it killed are equivalents.
- Some answers are failures no healthy kernel gives (a size one byte short, a process number of 0): they stand
  before a check the code makes on purpose, which nothing else can judge.
- The coverage library calls `fcntl` when a program ends, so a test standing before `fcntl` opens its doors there.

## To try on a real machine (macOS)

No source of the kernel could be read from the container, so these stay to confirm. The hosted Mac of the CI
runs most of them through `OwnedSuspendedImageTests`, `OwnedProgramWorkerTests` and `ManagedOllamaAPIWorkerTests`;
the point `launcher_owned_programs` of `TODO-tests-macos.md` covers the installed, signed application.

- `posix_spawn` suspended: the child is seen stopped (`SSTOP`), in its own group, and `SIGKILL` ends it as it is.
- `proc_pidinfo` with 1 as its argument shows a dead process that was not reaped.
- `killpg` on a group of dead processes only: refused with `EPERM` or `ESRCH`; both lead to the same end.
- `proc_listpids` on a group: every member once, and an empty group told from a failure by `errno`.
- `kqueue`: the exit of a child comes with its status.
- `fstat` on a pipe: whether both ends have one number. Two descriptors of one end are refused either way; the two
  ends are also told apart by their rights.
- `getpeereid` and `LOCAL_PEERPID` while the other end only stopped writing: they still name it.
- `csops` on the signed application: valid, and the same digest twice.
- `proc_pidpath` and `realpath` spell the same file alike under `/private/var`.
