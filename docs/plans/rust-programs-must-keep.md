<!-- docs/plans/rust-programs-must-keep.md -->

# What the Rust programs must keep

Faults of today's programs that a rewrite could bring back, each with its cause and
the test the new program must pass. The shared case files hold what the engines
answer; this list holds what a program does around them: how it starts, takes the
keyboard and ends. Add an entry when a fault comes from the shape of a program, not
from a rule of an engine.

## A key struck while the program starts

**Fault.** The Windows driver sometimes ended while it started, without a word, or
stayed with no hotkey (seen in reload tests and, probably, in two unexplained ends of
December 2026).

**Cause.** AutoHotkey takes the keyboard for the hotkeys written with `::`, on a
thread of its own, before its main thread can judge their `#HotIf`. A key press that
arrives in between is asked about at once, and the main thread reads a null address.
Windows ends such a program.

**Rule for the Rust programs.** Take the keyboard last: once every table is built and
the thread that answers is ready. Until then the keys pass untouched. A press seen
before the program took the keyboard is not the program's, and neither is its release.

**Test.** `npm run test:start-under-keys`. It knows the program as a command line only
and strikes a key every millisecond during the whole start, while it slows the first
thread each time the program makes another one. After each start it asks from outside
for a hotkey, a tap-hold, an answer of the program's own clock, and that no key stays
down. To try another program on Windows, or under Wine with `--wine`:

```bash
node tools/diagnostics/windows/start-under-keys.cjs --probes=tools/diagnostics/windows/start-under-keys-ergopti.json --starts=20 -- <command line>
```

Of the driver before its cure, 18 starts of 24 and 9 of 16 went wrong under Wine. A
fault that hits half of the starts is missed by the test's 16 starts with odds of
1 in 65,000; one that hits a start in ten, with odds of 1 in 5: raise `--starts` when
the program is new.

**Linux.** No start dies there, but the daemon has the second half of the rule wrong:
it takes a keyboard (`EVIOCGRAB`) without looking at the keys already held. The
release of a key held at that moment never reaches the desktop, which may repeat it
until the key is struck again. Shown in the daemon's own test bench, not tried on a
real desktop. The pointer already waits for its buttons to be up.

**macOS.** Not testable here: Karabiner takes the keyboard, and Hammerspoon only
listens. To check on a real Mac: hold a key while the driver starts, release it, and
see that nothing repeats.
