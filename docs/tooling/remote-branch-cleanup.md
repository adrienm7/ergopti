# Remote branch cleanup

The workflow `finished-branches.yml` keeps the list of branches short. It runs
after each push to `dev`, by hand, and every night once a release has brought it to
`main` (GitHub starts a schedule only from the default branch).

A branch is removed when both are true:

- `dev` holds its work: its commits are on `dev`, or each of its patches is, or each
  file it changed ended in a version `dev` has held since they parted (a squashed
  branch). Generated files do not count.
- nobody pushed to it for 24 hours, by the date GitHub recorded.

`main`, `dev`, `gh-pages`, `sparkle-appcasts`, `coordination` and the branches of an
open pull request always stay. A branch that holds anything else is never removed,
whatever its age: the run's log lists it with the files `dev` lacks, and the
maintainer decides. A push that arrives during the run wins.

To see the verdicts without removing anything, from a complete checkout:

```sh
git fetch origin --prune
GITHUB_REPOSITORY=<owner>/<repository> node tools/ci/runner/finished-branches.cjs list
```

The archives of the earlier cleanup of 2026-10-31 (262 branches) are the tags
`archive/2026-10-31/`.
