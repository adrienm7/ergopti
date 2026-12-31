# What do the long gates run?

## The Windows driver, under Wine

- `ahk-parse` loads `Ergoptia.ahk`, `tests/run_all.ahk` and
  `tests/e2e/run_e2e.ahk`, then starts the real driver in three states (20 s);
- `ahk-suite` loads the same three, then runs the change's test files and every meta
  test, over one disposable Wine desktop per CPU. A time budget cuts from the end: the
  tests that name nothing of the change come last, and the next run on the commit starts
  with the files the budget left out;
- `ahk-e2e` runs the end-to-end corpus.

`tools/test/ahk-wine-ledger.json` lists the tests Wine cannot pass, each with
its cause. It only shrinks: a red outside it blocks unless the same test is also
red on the base, and a listed test that passes must be removed from it. Never
weaken a test to please Wine, and never list a new red: fix it. The Windows CI
stays the authority, a green under Wine is not a green on Windows. Replay some
files, or the whole suite, with:

```bash
node tools/test/run-ahk-wine-suite.cjs --files=<list> --report=<json>
node tools/test/run-ahk-wine-suite.cjs --all --budget=3600
```

## The site and the rename drill

Two gates run what only a dev push used to run, when the change reaches it:

- `site` (`npm run test:site`): a change of what a page shows, or of what the site
  reads, builds the production site, checks its search engine rules, walks the smoke
  routes and measures the visual geometry in the three listed languages. It needs a
  Chromium (`CHROMIUM_EXECUTABLE` names one); WebKit runs in CI only;
- `rename-drill` (`npm run test:rename-drill:linux`): a change of the manifests, of the
  maintainer movers or of the drill moves every movable root and renames the application
  in two scratch copies of the last commit.
