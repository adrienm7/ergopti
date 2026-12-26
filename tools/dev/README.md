<!-- tools/dev/README.md -->

# Developer tools

What a developer or the maintainer runs by hand on a machine: nothing here ships.

| To…                                                         | Open or run                                           |
| ----------------------------------------------------------- | ----------------------------------------------------- |
| Check that this machine can build and test the repository   | `npm run doctor`                                      |
| Prepare an Ubuntu cloud container for the local gates       | `install-cloud-host.sh`, `cloud-host-pins.json`       |
| Run the app from this clone, or install a dev prerelease    | `run-app/`                                            |
| Gather a field report on a real PC, Mac or Linux desktop    | `field-report/` (its machine facts are in `machine/`) |
| Time the Windows app, or follow the private AutoHotkey file | `ahk/`                                                |
| Compare our scores and costs with other tools               | `measure/`                                            |
| Prepare the site: context, demo data, `px` to `rem`         | `site/`                                               |
| Bring several branches together                             | `coordinator/`                                        |
| Regenerate what a commit stages                             | `regen-staged.cjs` (the pre-commit hook)              |
| Warn about a deprecated npm script                          | `deprecated-script.cjs`                               |
| Clean the notes of old releases                             | `scrub-release-notes.py`                              |

`lib/` holds what several of these share. The Python tests are in `tests/`, next
to `script_loading_mutation_test.py`, which loads each script for them.
