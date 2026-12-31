<!-- docs/tooling/underscores.md -->

# Underscores in our names

The names this repository chooses have underscores and no hyphen: files,
folders, checks of the JS suite and npm scripts (maintainer decision,
30 December 2026). The tree was written with hyphens;
`tools/maintainer/underscores/underscore-names.cjs` replaces them, and
`npm run test:hyphens` refuses the next one. Nobody renames by hand.

## Commands

```sh
node tools/maintainer/underscores/underscore-names.cjs --step=paths --verbose  # dry run
bash tools/maintainer/underscores/underscores.sh                               # every step
bash tools/maintainer/underscores/underscores.sh checks                        # one of them
```

| Step      | What it renames                                                    |
| --------- | ------------------------------------------------------------------ |
| `folders` | the folders called `shared`, which are `common`                    |
| `paths`   | files and folders, and every text that names one                   |
| `checks`  | the ids of the JS suite, in their `suite.json` and what lists them |
| `scripts` | the npm scripts, in each `package.json` and what tells to run one  |

One step is one commit, and each runs alone, in any order. The script starts
from a clean checkout. It runs the generators and the formatters, then
`tools/audit/structure/repin.cjs`, which follows every digest pinned of a changed
file, and carries the record of what the checks read. It stops when a step finds
something the second time.

A checkout that takes the renamed tree needs `npm install`: the links of
`node_modules` lead to the former folders of our packages.

A branch that left before the renames joins the renamed dev with one command:

```sh
git fetch origin dev
bash <(git show origin/dev:tools/maintainer/renames/join_dev.sh)
```

It merges dev as it was before the renames, renames the branch with the same tools,
records the renames of dev as merged, then merges the rest. It stops at a true
conflict: resolve it, commit, and run it again.

The `folders` step has nothing to do with hyphens, and shares their tools: code
that several systems or programs use is in a folder called `common`, and the gate
refuses another `shared`. As the word is an everyday one, a path is only rewritten
when it resolves to a renamed folder. An installed package keeps its `_shared`.

## What keeps its hyphen

`tools/maintainer/underscores/hyphens.rules.json` lists every exception with its
reason: a name another tool imposes, an address of the site, a name installed or
saved on a user's machine, a file of another project, an archive. The renamer
and the gate read this one list, and an exception that no name uses any more is
refused.

A published file is found through the `public` map of `manifest/paths.json`. The
other files of the same name keep it as well, so a mirror and its source do not
differ.

npm package names keep their hyphens, and so does what is made from them: the
`name` of a module and its commit scope. `packages/features/tap_hold` holds the
module `tap-hold`, published as `@ergopti/tap-hold`.

## How a name is recognized

A file name with its extension is a name wherever it stands. A folder, or a
script without its extension, is often a word too, so it is only renamed where
its neighbor in the text is its neighbor in the tree: `tap-hold/index.js`,
`rel('packages', 'features/tap-hold')`. `--verbose` prints what nothing decides.

Three lists of the rules file help it:

- `namers`: files whose quoted names are always files or folders;
- `read_history`: a table among the archives that a program still reads;
- `prefixed`: files that choose tests by the start of their names;
- `ids_of`: folders whose children give their name to what they describe;
- `edits`: what code builds or compares, such as a regular expression over names.
  An edit whose text is found neither before nor after stops the run.

## Older trees

A change is still compared with a base from before the renaming.
`tools/lib/text/former-name.cjs` finds a check, a script or a file there under
its former name, so that an older red is not taken for a new one.
