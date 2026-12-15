# Fast prerelease (untested dev build)

`.github/workflows/prerelease-fast.yml` publishes a dev prerelease without the
unit, integration, end-to-end and installation suites, so testers get a fix in
minutes while `ci.yml` is red for an unrelated reason. It is dispatched by hand
only; `ci.yml` stays the one path to a tested release.

## Running it

```bash
gh workflow run prerelease-fast.yml --ref dev \
    -f ref=dev -f os=windows -f notes="Pré-version de test Windows"
gh run watch "$(gh run list --workflow prerelease-fast.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
```

GitHub dispatches only a workflow its default branch (`main`) holds. Until
`prerelease-fast.yml` reaches `main` with a release, dispatch it by its
workflow id: `gh workflow list --all` shows it once it has run. It was
registered on 2026-12-15 by a throwaway `push` trigger on a deleted
`tmp/ci-validate-*` ref (id 454467955):

```bash
gh workflow run 454467955 --ref dev -f ref=dev -f os=windows -f notes="…"
```

| Input                  | Default   | Meaning                                                                                                     |
| ---------------------- | --------- | ----------------------------------------------------------------------------------------------------------- |
| `ref`                  | `dev`     | Branch, tag or full SHA to build. Resolved once to one commit, which must be on `origin/dev`.               |
| `os`                   | `windows` | `windows`, `linux` or `windows+linux`.                                                                      |
| `notes`                | empty     | One line (at most 500 characters) written under the notice at the top of the release notes.                 |
| `offer_to_dev_updater` | `false`   | `true` numbers the build as the next dev prerelease, which the dev-channel updaters offer. Needs both OSes. |

The plan refuses `main` (as `ref` or as the dispatch branch), a commit outside
`origin/dev`, a commit older than the shared actions, a taken tag, macOS, and
any malformed input, before a runner builds anything.

## What it publishes

- A GitHub prerelease, never the latest release, whose notes open with
  « Pré-version rapide, non testée par la CI complète », the commit and the
  `notes` line, then the usual downloads of the selected OSes only.
- Tag `vX.Y.Z-dev.N.fast.M` by default: `vX.Y.Z-dev.N` is the newest dev
  prerelease of the current core (`N` is `0` before the first one) and `M` the
  next free number after it. No update channel owns that form
  (`_shared/updater/data/channels.json`: a dev tag is `dev.N` and nothing
  more), so no updater offers it; ci.yml's counter, its "already published"
  guard and the changelog's previous tag all ignore it; and semver orders it
  between `dev.N` and the next full-CI `dev.N+1`, which it therefore never
  collides with. An installed fast build follows the dev channel and is
  offered that next dev prerelease.
- With `offer_to_dev_updater=true`, the next dev tag itself (`vX.Y.Z-dev.N+1`),
  numbered by the same `tools/ci/dev-release-series.sh` ci.yml sources. Both
  Windows and Linux are required so neither updater meets a dev release without
  its asset; macOS dev users keep their Sparkle feed, which only a release with
  macOS assets moves.
- The Windows exe is stamped with the tag's version. A Linux package admits
  only a version an update channel owns, so an unoffered fast build keeps the
  source version there, as every unpublished CI package does.

## Why macOS has no fast path

The macOS package consumes the source-qualified managed Ollama builds and the
native qualification receipts that the macOS E2E stage produces
(`ci-macos.yml`, `e2e-ollama-build`), and the release preflight verifies them.
An untested macOS package cannot be built without that stage, so macOS
prereleases come from `ci.yml` only.

## One build, one publication

The fast workflow holds no build or publication step of its own. It runs the
composite actions the full CI runs:

| Action                            | Full CI caller                     | Fast caller   |
| --------------------------------- | ---------------------------------- | ------------- |
| `.github/actions/build-windows`   | `ci-windows.yml` `package-windows` | `windows` job |
| `.github/actions/build-linux`     | `ci-linux.yml` `package-linux`     | `linux` job   |
| `.github/actions/publish-release` | `ci-release.yml` `release`         | `publish` job |

The full CI's package jobs still admit their three test stages before calling
the build action, and its release still passes the three OSes and no fast
notice. `tools/test/test-prerelease-fast-workflow.cjs` pins all of this, runs
the plan against temporary repositories, and fails if either caller copies a
shared step. `tools/test/ci-pipeline.cjs` inlines each action's steps in the
job that runs it, so the existing workflow contract tests keep reading every
build and publication step where it runs.

The workflow has its own concurrency group (`prerelease-fast`): it never
cancels or waits for `ci.yml`, and two fast runs never plan the same tag.
