<!-- docs/tooling/americanize.md -->

# Writing the whole tree in American English

One command respells the British forms of the repository: comments, documents,
sentences of the code, names and file names. It reads its words and its
exceptions in `tools/lint/american-english.toml` and decides everything from the
tracked tree, so it can be replayed on any later tree and does nothing the
second time.

## Command

```sh
node tools/maintainer/americanize.cjs                        # dry run: counts by class
node tools/maintainer/americanize.cjs --report=/tmp/r.json   # every name, kept or not, with its reason
node tools/maintainer/americanize.cjs --apply                # on a clean tree; commits nothing
node tools/maintainer/americanize.cjs --check                # fails while something is left
```

The whole replay, in this order:

1. `node tools/audit/structure/repin.cjs --derive-out /tmp/derived.json`: the pins
   taken from a part of a source, before the change.
2. `node tools/maintainer/americanize.cjs --apply`, then `git add` the change and
   note `git write-tree`: steps 3 to 5 edit files whose digest others pin.
3. `node tools/build/build-dictionaries.cjs`: the header of its neighbor table is
   a sentence of the builder.
4. `node tools/lint/lint-conventions.js --fix-banners`: a shorter title needs a
   shorter banner, and the generators copy the banners. Then `npm run gen`.
5. `git add` again, then `node tools/lint/format.cjs --staged`.
6. `node tools/audit/structure/repin.cjs --base <tree of step 2> --derived-before
/tmp/derived.json`, then `npm run gen` once more.
7. The pins no tool computes, whose tests fail until it is done:
   `test-lease-silence-xctest-evidence` and `test-remap-runtime-sdk-roster` (a
   digest of a part of a source), the journals of `mutation/tools/dev/analyzer-*`,
   and `test-social-preview`, which asks for `npm run render:social-preview`.
8. `npm run record:check-scans -- --moved-since=<commit before>`: `--apply` already
   rewrote the paths of the moved files in the record of what each check reads.

`--class=comments,documents` applies some classes only, and `--area=<path prefix>`
one part of the tree. Comments and documents can go area by area. The other
classes cross the areas (a test quotes a log, a name is read by three systems):
apply them to the whole tree at once.

## The classes

| Class       | What it rewrites                                                                       |
| ----------- | -------------------------------------------------------------------------------------- |
| `comments`  | the comments of the sources                                                            |
| `documents` | the Markdown files                                                                     |
| `sentences` | the logs, errors and test names in strings, with the tests that quote them             |
| `names`     | names of several words, and one-word names that no text and no data holds              |
| `variables` | one-word variables of Lua, AutoHotkey and JavaScript; the field of the same word stays |
| `files`     | files and folders, and every path that names them                                      |

## What stays

A name is respelled in every file or in none. It stays when:

- a data file of `[names.held_by]` holds it: a settings key, a stored value, a
  message field, a published table, the pinned source of the macOS remap runtime;
- `[names.kept]` lists it: `cancelled` is a value of GitHub, Apple, GLib and the
  app's own messages, compared as text;
- a constant is built from one of those (`FAILURE_AUTH_CANCELLED`);
- it names a file that stays (`[names.files_kept]`), such as an address of the
  site or a test vector;
- a planted file or a corpus that tests compare with the code holds it;
- its American form already names something else in the same file.

Changing one of those takes a migration that reads both spellings, with its test:
it is no work for this command. The report gives the reason of each.

A list of words is data: a file that holds one belongs in `[exceptions.files]`.
After a replay, read the changed lines of the data files that are no comment: no
test fails when a list of British spellings becomes American.

A string or a regular expression a test compares with the code follows the line it
quotes. A log and the test that quotes a part of it are read by the same rule, the
words beside the British one. « cancelled » needs a sentence around it: alone, it
is the stored value. The quotations no line explains are listed under `left` in the report: most are values that stay.

A test that names one word of a log, reads its level or tag before it, or fills in
its value quotes a line the command cannot find. After a replay, run every suite
whole, the AutoHotkey one with a budget that lets it finish: a list of the tests
that failed before hides the ones that fail since.
