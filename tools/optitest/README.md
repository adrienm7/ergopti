# optitest

Runs only the checks a change can break, and keeps what already passed.

It is being taken out of a larger repository, piece by piece. What is here works
and is tested.

## Use

Write `optitest.config.cjs` at the root of the repository:

```js
module.exports = {
	base: 'origin/main', // the branch a change will join
	record: 'checks/record.json', // written by the tool, committed with the code
	groups: { quick: { first: true } }, // runs first, and stops the run when red
	checks: [
		{ id: 'prices', run: ['node', 'checks/prices.cjs'] },
		{ id: 'style', run: ['node', 'checks/style.cjs'], group: 'quick' }
	],
	// What no record can give: these files run these checks or groups.
	rules: [{ files: /[.]css$/, run: ['quick'], why: 'the look changed' }]
};
```

The folder `example` holds a small repository ready to try.

A check may also say `name`, `seconds` (how long it takes, to start the longest first),
`always` (it runs for every change) and `alone` (it runs when no other does).
`everything` is an expression for the files every check depends on; the configuration
and the usual lists of packages are always among them.

- `optitest record` runs the checks whose record is missing or old, and writes what
  each one read. Commit the record.
- `optitest plan` says which checks the change needs, each with its reason.
- `optitest run` runs them, but for what already passed. `--all` takes every check,
  `--fresh` keeps nothing, `--base=<branch>` compares with another branch.

- `optitest lots --count=4` shares the checks of the change between machines, as JSON;
  `optitest run --lot=2/4` runs one share.
- `optitest durations <folder>` keeps in the file `durations` names how long each check
  took, from the journals `optitest run --journals=<folder>` left. Commit it: the lots
  are cut by it, and every machine must cut the same.

A command ends with 0 when nothing is wrong, with 1 when the change made a check red
(or, for `record`, when a check did not pass), and with 2 when it cannot answer: a wrong
configuration, or a check no valid record speaks for. It never leaves one out in silence.

## Parts

- `job_slots`: shares the host's cores between several runners, longest first.
- `config`, `session`, `cli`: the configuration, and the commands typed in a repository.
- `planner`, `sources`: the checks of a change, and the scripts each check runs.
- `change_run`: runs them, first groups first, and judges the red ones.
- `durations`: how long each check takes, and the lots cut by it.
- `recorder`, `observer`: runs a check to write what it read.
- `opened_files`, `kept_reads`: which files each part of a long run opened, and those of
  each result, for a later commit to ask. On Linux, with a C compiler; elsewhere they say
  nothing.
- `unseen`: the checks that read the history or a copy of the tree.
- `coverage`, `record_entries`: which files a check reads, said briefly.
- `strace_reads`: the files any program of a check read, on Linux.
- `watch`: the files the Node programs of a check read, on every system.
- `guard`: refuses a check that reads a file whose change would not run it.
- `selection`: the checks that read a changed file, from the record and their source.
- `evidence`: the results kept for a commit and for a base, on this host.
- `carrier`: what passed on an earlier commit and still holds.
- `tree_changes`: the changes no record of reads can speak for.
- `runner`, `command`: runs a list of checks, one or several at once, longest first.
- `journal`, `run_report`: what each check did, on the disk at once, and for a person.
- `verdict`, `base_checkout`: whether a red is the change's, the base's or the host's.

A result is kept by what it was made from: the commit and the host. A check that looks
at those alone never runs twice on one commit, whatever range or branch is asked for;
one that looks at the changed files or at the history runs again when they differ. The
host is its system, its user, its tools and the environment variables the checks name.

A result passes from one commit to the next only when nothing changed since reaches its
check: no file it read by any program, and no link. A file that came or went gives up
every result, for a check may have looked for it and found nothing.

It needs Node 22 or later and no dependency. Test it with `npm test`.

## Limits

Only Linux has `strace`, which sees every program. On Windows and macOS only the
reads of Node are seen.

A check that asks the network, the clock or a program outside `PATH` depends on what no
record sees: mark it `always`. A result is kept for a day at most.
