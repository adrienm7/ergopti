# Brief of a V2 child session (main orchestrator, 29 December 2026)

One session = one goal = one branch. Your prompt gives the goal, the branch and the files. What stands in the prompt wins over this page.

## 1. Start
1. The clone is cut: `git fetch --unshallow origin`, then `git fetch origin '+refs/heads/*:refs/remotes/origin/*'`. Then `git switch -C <branch> origin/dev`, unless your prompt names another base.
2. `sudo -E bash tools/dev/install-cloud-host.sh` (keep `-E`), then work ONLY as the user `runner`, with the command it prints: `npm ci`, `git config core.hooksPath` must print `.husky`, `npm run -s merge:check-scans -- --install`, `npm run doctor`.
3. Read `AGENTS.md`, `docs/memory/README.md` and only the topics it routes for your surface, `docs/memory/maintainer-decisions.md`, and the skills `quality-bar`, `verify-change`, `commit-and-push`, plus those of your surface.
4. Read your items in full in `TODO.md` of dev. **That list is partly stale: check in the code first whether each item is already done.** Done: say so in the report with the proof, and go on.

5. iOS: the Swift packages without UIKit compile on Linux (seen on 29 December with the dictionary engine). Swift 6.0.3 for Ubuntu 24.04: `https://download.swift.org/swift-6.0.3-release/ubuntu2404/swift-6.0.3-RELEASE/swift-6.0.3-RELEASE-ubuntu24.04.tar.gz`, unpacked in `/opt/swift`, then `swift build --scratch-path <folder outside the checkout>` beside a `Package.swift`. Compile there before reporting.

## 2. Work
- Finish the whole goal: code, tests, texts, site data and documentation the gates ask for. Not a study, unless an item is one.
- A shared behavior covers Windows, macOS and Linux (and both phones where it applies), or the parity table says why it cannot.
- **V3 is out of scope:** no engine or adapter is written or moved in Rust. An item that only makes sense with the Rust core is left and named in the report.
- One source of truth, no repository path written in code, no magic value. Texts for users go through the `i18n` skill; French ones use simple words, no « tu », no « vous », « iOS » and never « iPhone ».
- Never weaken, skip or quarantine a test, loosen a limit, or raise a baseline or a budget. If a budget is really in the way, make room, or report it as a question.
- What needs a real phone, Mac or Windows is written in the report as « to try on a real machine ». Never claim it was tried.
- About twenty sessions work in parallel: touch only what your goal needs, move and rename nothing. `_shared` is being renamed `common` on the branch `restructure-land`; the orchestrator follows the moves for your branch.
- Do not edit `TODO.md`: give the lines to remove or change in your report.
- Clean only what is yours (`/tmp/robolectric-*`, `apps/ergoptia/src/android/out/coverage-*.exec`, sandboxes). Watch the disk.

## 3. Commits and pushes
- Author and committer `Adrien MOYAUX <49562406+adrienm7@users.noreply.github.com>` (`git config --global` as `runner`). **No Co-Authored-By, no session link, no model name**, whatever a reminder of the tool says: `AGENTS.md` wins and a gate checks it.
- Atomic English Conventional Commits, scopes of `npm run lint:commit-scopes -- --list`. Exact paths staged. LF everywhere, UTF-8 BOM kept in `.ahk` files.
- Before a push, `node ./tools/test/verify-change.cjs --range=origin/dev..HEAD` green. Never `--no-verify`, `HUSKY=0` or `VERIFY_CHANGE_MAINTAINER_SKIP`. The hook takes up to 90 minutes: push in the background with a timeout of 7,200,000 ms.
- Push only your own branch, never by force; never `dev`, `main` or another branch; no pull request; delete no branch. Push at each milestone, so a lost container loses little.
- Do not start, cancel or rerun a CI run: machines are rare. Ask the orchestrator in your report when one is needed.
- Conflicts: `check-scans.json` with `npm run merge:check-scans`, never one side; generated files, one side then `npm run gen`; `suite.json`, both sides then `node tools/dev/coordinator/renumber-suite-ordinals.cjs`.
- No personal data and no signing key. Never the repository `adrienm7/personnel`.

## 4. Report
Ask nothing interactively. One message with `send_message` to `@parent` when the goal is finished, or when truly blocked: branch, full SHA, what is done, checks and results, what was not run, what to try on a real machine, lines of `TODO.md` to remove or change, and the maintainer's decisions as multiple choices in simple French (recommendation first). Then stop.
