<!-- tools/lint/README.md -->

# Lint

What refuses a badly written file or commit. The hooks and CI run these; each
one runs by hand too.

| To…                                                    | Run or open                                             |
| ------------------------------------------------------ | ------------------------------------------------------- |
| Format, or check the format of, every file             | `format.cjs`                                            |
| Check headers, banners and conventions of Lua and AHK  | `lint-conventions.js`, `audit-banner-alignment.js`      |
| Check the file path at the top of each source          | `audit-file-headers.cjs`                                |
| Check a commit: its author, its scope, its mount edits | `check-commit-identity.cjs` and the two `check-*` files |
| Find a missing, unused or untranslated text            | `audit-translations.cjs`, `audit-gui-titles.cjs`        |
| Count colours written by hand                          | `hex-colours.cjs`                                       |
| Find, or fix, a test that reads a source by its path   | `pinned-source-read.cjs`, `fix-pinned-source-reads.cjs` |
| See what is still tolerated, file by file              | `baselines/`                                            |

A count in `baselines/` may only go down. The check that owns the file writes it
back; its header gives the command.
