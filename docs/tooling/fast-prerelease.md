# Fast prerelease (untested dev build)

`.github/workflows/prerelease-fast.yml` publishes a dev prerelease without the
unit, integration, end-to-end and installation suites, so testers get a fix in
minutes while `ci.yml` is red for an unrelated reason. It is dispatched by hand
only; `ci.yml` stays the one path to a tested release.

## Running it

```bash
gh workflow run prerelease-fast.yml --ref dev \
    -f ref=dev -f os=windows -f notes="Windows test prerelease"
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

The three OSes, offered to the dev-channel updaters (macOS included):

```bash
gh workflow run prerelease-fast.yml --ref dev \
    -f ref=dev -f os=all -f offer_to_dev_updater=true -f notes="…"
```

| Input                  | Default   | Meaning                                                                                                                                        |
| ---------------------- | --------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| `ref`                  | `dev`     | Branch, tag or full SHA to build. Resolved once to one commit, which must be on `origin/dev`.                                                  |
| `os`                   | `windows` | `windows`, `linux`, `windows+linux` or `all` (the three OSes; needs `offer_to_dev_updater=true`).                                              |
| `notes`                | empty     | One line (at most 500 characters) written under the notice at the top of the release notes.                                                    |
| `offer_to_dev_updater` | `false`   | `true` numbers the build as the next dev prerelease, which the dev-channel updaters offer. Needs Windows and Linux (`windows+linux` or `all`). |

The plan refuses `main` (as `ref` or as the dispatch branch), a commit outside
`origin/dev`, a commit older than the shared actions, a taken tag, macOS
without `offer_to_dev_updater=true` or on a commit other than the dispatched
one, and any malformed input, before a runner builds anything.

## What it publishes

- A GitHub prerelease, never the latest release, whose notes open with
  "Fast prerelease, not tested by the full CI", the commit and the
  `notes` line, then the usual downloads of the selected OSes only.
- Tag `vX.Y.Z-dev.N.fast.M` by default: `vX.Y.Z-dev.N` is the newest dev
  prerelease of the current core (`N` is `0` before the first one) and `M` the
  next free number after it. No update channel owns that form
  (`packages/services/updater/catalog/common/channels.json`: a dev tag is `dev.N` and nothing
  more), so no updater offers it; ci.yml's counter, its "already published"
  guard and the changelog's previous tag all ignore it; and semver orders it
  between `dev.N` and the next full-CI `dev.N+1`, which it therefore never
  collides with. An installed fast build follows the dev channel and is
  offered that next dev prerelease.
- With `offer_to_dev_updater=true`, the next dev tag itself (`vX.Y.Z-dev.N+1`),
  numbered by the same `tools/ci/release/dev-release-series.sh` ci.yml sources. Both
  Windows and Linux are required so neither updater meets a dev release without
  its asset (their feeds keep a channel's newest tag, whatever it holds). With
  `os=all` the publication also writes the dev Sparkle appcast on the
  `sparkle-appcasts` branch and the `ergoptiplus@dev` cask, so the macOS dev
  updater offers it; without macOS both stay untouched.
- The Windows exe is stamped with the tag's version. A Linux package admits
  only a version an update channel owns, so an unoffered fast build keeps the
  source version there, as every unpublished CI package does.

## macOS

`os=all` adds two jobs. `macos-ollama` runs the clean managed Ollama source
build of each architecture on the hosts `ci-macos.yml`'s `e2e-ollama-build`
cells use, and hands each asset and its provenance to `macos`, which builds,
signs (CI certificate), smoke-tests and packages `Ergoptia.app` and its
former-name alias archives, signs the release archives with the Sparkle key
and writes the dev appcast entry. The
package has the composition of a `ci.yml` build; what is skipped is the
E2E stage, which in `ci.yml` qualifies those managed Ollama assets before the
build receives them and writes the native qualification receipts. The fast
package therefore carries no `stable-macos-*.json` receipt, and the notes say
the macOS application and its runtime are built but not qualified. A dev
publication selects no qualification profile, so nothing requires a receipt.

Two macOS values come from the plan:

- The commit must be the dispatched one (`GITHUB_SHA`), because the appcast
  dates the publication from the run's commit: dispatch on the branch head
  you build (`--ref dev -f ref=dev`).
- `CFBundleVersion`, which Sparkle compares with the installed copy, is
  `B.R`: `B` the highest build of the published appcasts (`sparkle-appcasts`)
  and `R` the fast run number. `ci.yml` stamps its own run number, far above
  this workflow's, so a plain run number would never be offered; `B.R` orders
  after the installed build and before `ci.yml`'s next one.

macOS needs `offer_to_dev_updater=true`: the managed Ollama catalogue and the
appcast resolve the release through the channel that owns its tag
(`tools/build/release/release-channel.cjs`), and no channel owns a `.fast.M` tag. As
the offer needs Windows and Linux too, macOS is reached through `os=all` only.

## One build, one publication

The fast workflow holds no build or publication step of its own. It runs the
composite actions the full CI runs:

| Action                                 | Full CI caller                     | Fast caller        |
| -------------------------------------- | ---------------------------------- | ------------------ |
| `.github/actions/build-windows`        | `ci-windows.yml` `package-windows` | `windows` job      |
| `.github/actions/build-linux`          | `ci-linux.yml` `package-linux`     | `linux` job        |
| `.github/actions/build-managed-ollama` | `ci-macos.yml` `e2e-ollama-build`  | `macos-ollama` job |
| `.github/actions/build-macos`          | `ci-macos.yml` `package-macos`     | `macos` job        |
| `.github/actions/publish-release`      | `ci-release.yml` `release`         | `publish` job      |

The full CI's package jobs still admit their test stages before calling the
build action (`package-macos` its E2E stage, the native qualification receipts
and the qualified managed Ollama inputs), and its release still passes the
three OSes and no fast notice. `tools/test/test-prerelease-fast-workflow.cjs` pins all of this, runs
the plan against temporary repositories, and fails if either caller copies a
shared step. `tools/test/ci-pipeline.cjs` inlines each action's steps in the
job that runs it, so the existing workflow contract tests keep reading every
build and publication step where it runs.

The workflow has its own concurrency group (`prerelease-fast`): it never
cancels or waits for `ci.yml`, and two fast runs never plan the same tag.
