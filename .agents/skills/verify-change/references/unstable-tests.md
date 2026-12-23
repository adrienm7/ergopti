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
replays one order. A test that varies has a cause to repair, in the test or in
the product (a worker once answered twice when its poll timer met its cleanup):
never a longer limit without a reason, a retry or a skip.

`find-unstable-tests.cjs` (always run) refuses new waits with a short literal
deadline, wall-clock budgets, fixed sleeps and ports, writes in the checkout and
unseeded randomness; its counts only go down. Judge a cost by counting the work,
or by a ratio on the same machine (`TestCostRatio`, `tools/test/lib/cost-ratio.cjs`).

Every night `unstable-tests.yml` does this for the four suites on `dev` and names
what varied in its summary. The seed it prints replays the same rounds here.

A wait has one of three bounds:

- An event that must come: the suite's settle bound (`TEST_NATIVE_SETTLE_TIMEOUT_MS`,
  `ERGOPTI_TEST_SETTLE_MS` in a generated child, `HANG_BOUND_MS` in a check). It
  ends a hang and judges nothing, so a slow host only makes the test slower.
- An event that must not come: the short quiet window (`TEST_NATIVE_QUIET_MS`,
  `ERGOPTI_TEST_QUIET_MS`). A busy host can hide a defect there, never invent one.
- A deadline of the product itself: move the clock it reads, do not wait for it.
