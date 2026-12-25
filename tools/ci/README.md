<!-- tools/ci/README.md -->

# CI tools

What the workflows of `.github/workflows/` run beside the test suites. A script
that a developer runs by hand is in `tools/dev/`.

| To…                                                             | Open          |
| --------------------------------------------------------------- | ------------- |
| Know or change what a push runs, and how the lanes are divided  | `scope/`      |
| Know why a run is green or red, or read its timings             | `verdicts/`   |
| Publish a prerelease, a stable release or the site              | `release/`    |
| Build, size and publish the packages (npm, PyPI)                | `publishing/` |
| Check advisories, downloads and what antivirus programs look at | `security/`   |
| Replay the Windows tests and read a driver crash                | `windows/`    |
| Prepare a hosted runner, or call the GitHub API                 | `runner/`     |
| Rehearse a rename or the mutation lots                          | `drills/`     |
