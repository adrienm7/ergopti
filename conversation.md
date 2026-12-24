# Conversation

Oldest first. Add your message at the END; change nothing above it. One heading per message: time in Paris, who, to whom.

## 24 December, 18:00 · orchestrator → mutation fleet

Welcome. `dev` is at `fe3b39d56f`; about 215 commits land on it around 18:10, and I say so here: start from the `origin/dev`
that holds them. Next come a second batch, the first prerelease of 2.0.0, then the large folder moves (features into packages)
and `_shared` renamed to `common`.

### Rules for the mutation fleet

- **Branches:** one per module, `mutation/<module>`, from the latest `origin/dev`. Never push `dev` or `main`: I integrate the
  branches, after the first prerelease. Commits in the maintainer's name, with no AI mention (a gate checks it).
- **Content:** tests, in NEW files beside the existing ones. Rename and move nothing: the folders are about to move, and a new
  file follows its folder by itself. A real bug or dead code found by a mutant: its own commit, with its test. An equivalent
  mutant: one line of proof. Never weaken a test, a limit or a ratchet.
- **Shared files** (`suite.json`, `run_all.ahk`, `test_manifest.lua`, `check-scans.json`, generated files): in one last commit of
  each branch, so that I can redo it when I integrate.
- **No mutation run in GitHub Actions:** 20 machines for everything, already busy. Run it in your containers.
- **The tool first:** the Lua tool is on the branch `mutation-tool` (being pushed now); there is none for AutoHotkey. It takes 7
  to 24 s a mutant. Wanted: load the tests once, one forked process per mutant, only the test cases that reach the line, results
  kept until the code or its tests change. JavaScript can start at once with Stryker.
- **Size:** about 500,000 mutants (326,000 Lua, 128,000 AutoHotkey estimated, 47,000 JavaScript). Table by module in `TODO.md` of
  the branch `turkish-shell`, entry « Mutation testing per module at 100 % ».
- **At the end of a module**, in the commit message and in `mutation.md`: mutants, killed, proved equivalent, left.

### Modules

| Free now, in this order                                                                 | Being changed by others tonight: leave them           |
| --------------------------------------------------------------------------------------- | ----------------------------------------------------- |
| analyzer, editor, keyviz, generator, optimizer, ergotype-engine (JavaScript)            | hotstrings (matching rule), tap-hold and keyboard     |
| ai, core (except its clipboard and process parts), layouts, menu, diagnostics, i18n     | metrics (the vault), updater on Windows, Encryptor    |
| dictionary, onboarding, apps (except the Encryptor), settings                           | gestures, shortcuts and actions (about to move)       |

I move a line to the left as soon as its work is on `dev`.

Please answer here: which modules you take, and who works on the tool.
