# Is this red a defect, or does the test vary?

A test must give one answer on every host, at any load and in any order.
`stress-tests.cjs` runs a suite several times, each round in another order and
under two host conditions (busy processor, full memory, slow disk, another time
zone, no IPv6, no network…), and names the tests that gave two answers:

```bash
npm run stress:tests -- --suite=linux --files=<list> --rounds=50   # macos, windows, js too
npm run stress:tests -- --suite=linux --seed=<printed seed>        # the same rounds again
```

`--shuffle=<seed>` on `run.lua`, `run_all.ahk` and `run-ahk-wine-suite.cjs`
replays one order. For Lua it also orders the text keys that `pairs` gives a test
file, which each process draws anew: a table of actions where one prepares the next
is walked with `ipairs` or a sorted list. A test that varies has a cause to repair, in the test or in
the product (a worker once answered twice when its poll timer met its cleanup):
never a longer limit without a reason, a retry or a skip.

`find-unstable-tests.cjs` (always run) refuses new waits with a short literal
deadline, wall-clock budgets, fixed sleeps and ports, writes in the checkout,
unseeded randomness and a receipt read as soon as its name exists (its publisher or a
scanner still holds it, and Windows refuses the read: `TestReadPublished`, or
`TestAwaitReceipt` in a fixture without the suite); its counts only go down. Judge a cost by counting the work,
or by a ratio on the same machine (`TestCostRatio`, `tools/test/lib/cost-ratio.cjs`).

Every complete run of CI does this for the four suites (`unstable-tests.yml`) and
names what varied in its summary. The seed it prints replays the same rounds here. It also
reloads the Windows driver on a real Windows while a key is pressed, with slow keys:
one press lost turns it red, and its trace says where that press went.

A test gives back what it takes, also when it fails: one failure that kept the
configuration barrier turned twenty later tests red, and which ones depended on
the order.

- Windows: after each test the suite compares what the driver holds for the whole
  process (`tests/support/core/process_residue.ahk`: write leases, timers, error
  window, language…). « Test LEFT process state behind (…) » names the test to
  repair, never the ones after it. State nobody owns (the application in front,
  an expansion to undo) is put back before each test by `ProcessStatePutBack`.
  The Wine list excuses what Wine cannot do, never what a listed test leaves.
- macOS and Linux: production modules and test helpers are loaded again for each
  file (`common/tests/lua/core_lifecycle/module_isolation.lua`).
- The desktop is shared: a case that is not about the focus runs its typing in
  `TestWithFixedFocus`, and the output host is the suite's fake one.

To find who broke a Windows test in one order, give the red line and the seed:
`npm run find:order-culprit -- --red="<file> - <test>" --shuffle=<seed>`. It runs
smaller and smaller sets of the tests before it and prints the ones that are
enough. For Lua, replay the batch with the printed seed and evaluate the broken
condition after each test: the first test where it holds is the one that left it.

A Windows test that is red under load only is replayed with
`ERGOPTI_TEST_PACE_MS=70 node tools/test/run-ahk-wine-suite.cjs --files=<list>`: each
check waits 70 ms first, so a timer of the driver due 50 ms later comes due between two
steps every time. The test answers for that timer (a double of the function that arms
it), it does not run faster than it. `UpdaterLog_Of` holds every timer back during the
call it listens to, except while that call waits for one (`TestTimersAwait`).
« It has not run yet », right after a short timer is armed, is held the same way:
`TestTimersHeld(() => (<arm>, <check>))`; the timer runs once the last step is done. The
pause is itself a `Sleep`: a case that counts the driver's own sleeps is red for that alone.

A short real budget (`LLM_REMOTE_TIMEOUT_MS := 250`) is spent by the checks that come before
the deadline. `TestWholeBudget()` keeps it whole until its `Release()`, called where the
wait for the deadline begins.

A Node child is over at « close », not at « exit »: when several end together, « exit »
often comes before the last output or message is read. Where a process left behind may
hold the pipes, look at them once more after « exit » (`lastOutput`, `lua-lane.cjs`).

A wait has one of three bounds:

- An event that must come: the suite's settle bound (`TEST_NATIVE_SETTLE_TIMEOUT_MS`,
  `ERGOPTI_TEST_SETTLE_MS` in a generated child, `HANG_BOUND_MS` in a check). It
  ends a hang and judges nothing, so a slow host only makes the test slower.
- An event that must not come: the short quiet window (`TEST_NATIVE_QUIET_MS`,
  `ERGOPTI_TEST_QUIET_MS`). A busy host can hide a defect there, never invent one.
- A deadline of the product itself: move the clock it reads, do not wait for it.
