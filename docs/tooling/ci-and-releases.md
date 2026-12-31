<!-- docs/tooling/ci-and-releases.md -->

# CI, releases and site deployment

Moved from the root README (2026-12-20).

## Pipeline

[`ci.yml`](../../.github/workflows/ci.yml) runs on every push to `main` or `dev`, on
every pull request into them, and on manual dispatch:

1. **Validate and plan** is the single root of the run graph. It reads the git
   tags and commit subjects and decides whether the run publishes, and with
   which tag, version and update channel. The repository-wide gates (hotstring
   TOML formatting, the property tests, the mutation tests and
   `npm run test:js`, one runner per feature lot) run in the
   `Common / Unit tests` stage; the lots that run real
   generators, packaging or boot code run next, in its `Integration tests`
   stage.
2. Once it passes, four lanes run in parallel, one reusable workflow each:
   **macOS** ([`ci-macos.yml`](../../.github/workflows/ci-macos.yml)), **Windows**
   ([`ci-windows.yml`](../../.github/workflows/ci-windows.yml)), **Linux**
   ([`ci-linux.yml`](../../.github/workflows/ci-linux.yml)) and the shared code and
   web site ([`ci-common.yml`](../../.github/workflows/ci-common.yml)). Each lane
   file holds its stages as jobs, in the same order on every lane:
   `Unit tests`, `Integration tests`, `E2E tests`, `Build`,
   `Install and launch`, `Verdict`. A unit test checks one module with its
   neighbors replaced; an integration test runs several real modules, files,
   processes or the whole driver's startup together; an E2E test drives the
   driver the way a user does. A
   check therefore reads in two levels, `<lane> / <stage> (<what it tests>)`,
   for example `macOS / E2E tests (Managed Ollama (macOS 15, Intel))` or
   `Windows / Unit tests (core)`. The macOS lane launches the package over
   realistic user states; the Linux lane installs and runs the `.deb`, the
   `.rpm`, the AppImage and the Flatpak and installs the driver on several
   distributions; each `Verdict` then checks every result of its lane. On a
   release run, each lane builds the files that will be published, checks
   those exact files, and uploads them.
3. **Release** ([`ci-release.yml`](../../.github/workflows/ci-release.yml)), which
   `ci.yml` calls once every lane has finished, first checks every lane result
   against the plan. It publishes only when the plan says the run publishes and
   every lane succeeded: it creates the tag and the GitHub release with every
   platform's files and an auto-generated changelog, then publishes the macOS
   Sparkle update feed.

   Publish also waits for the macOS update proof
   ([`macos-update-proof.yml`](../../.github/workflows/macos-update-proof.yml)):
   on a Mac, v1.1.5, the last stable release and the last prerelease each update
   to this source with their own launcher and Sparkle, and one intact
   application must be left running. It also runs in every complete run, and on dev pushes
   that change the updater, the launcher or the bundle. The release build itself
   refuses an update key or a signing certificate other than the published ones
   (`tools/build/macos/release/macos-update-identity.json`).

```text
Validate and plan ─┬─ macOS ─────────────────────┬─ Release
                   ├─ Windows ───────────────────┤
                   ├─ Linux ─────────────────────┤
                   └─ Common ───┘
macOS: Unit ─ Integration ─ E2E ─ Build ─ Install and launch ─ Verdict
Windows, Linux and Common: Unit, Integration, E2E and Build ─ Install and launch ─ Verdict
```

On Windows, Linux and Common every stage starts at once; only Install and launch waits,
for the package or the built site. A dev push tests Linux on Ubuntu, with the .deb, the AppImage and the
archive; the other distributions and formats run in a complete run.

Each lane has one entry stage and one exit stage, so the run graph draws one
line per lane; Release also reads the plan from the root.

**Channels:** a push to `main` publishes a stable release (`vX.Y.Z`); a push to
`dev` publishes a pre-release, `vX.Y.Z-dev.N`: `X.Y.Z` is the patch after the
last stable tag (`v1.0.10-dev.170` after `v1.0.9`), and `N` counts the
pre-releases of that version. A commit line `Dev-Prerelease: yes` requests one;
`Dev-Prerelease: 2.0.0` requests `v2.0.0-dev.1` and every later one follows it
(`v2.0.0-dev.2`), until a stable release reaches that version. The pre-releases
before 8 November 2026 are named `v0.0.0-dev.N`; `v0.0.0-dev.169`, the last of
them, is the bridge that teaches installed builds the new names, so it is never
deleted. If the tag already exists, or a tag of its branch already contains the commit (an older
commit, a re-run of one that was published, or one a force push left behind),
the run is a plain CI run and publishes nothing. When Release fails part-way,
_Re-run failed jobs_ on that run resumes it: it reuses a tag or a published
release that an earlier attempt created and finishes the update feed and the
release notes. If a newer release of the channel was published in the
meantime, nothing more is published, except the notes of a release that already
exists; the newer update feed stays.

**Version bump** on `main` (from conventional commit subjects since the last
stable tag):

| Condition                                       | Bump  |
| ----------------------------------------------- | ----- |
| Subject contains `BREAKING:` or `!:` (`feat!:`) | Major |
| At least one `feat:` commit                     | Minor |
| Only `fix:`, `perf:`, `refactor:`, …            | Patch |

---

## Two levels: a fast run and a complete one

| Run                                                                | Level    | What it runs                                                   |
| ------------------------------------------------------------------ | -------- | -------------------------------------------------------------- |
| push to `dev`, pull request                                        | fast     | the parts its changed files reach, on machines served at once  |
| manual run of `CI` on a branch, scope `changed`                    | fast     | the parts reached by its files since it left its base          |
| push to `main`, requested prerelease, any other manual run of `CI` | complete | everything, and `ci-complete.yml`: Publish waits for all of it |

A fast run names in its summary what it leaves to the complete one
(`tools/ci/scope/complete-only.cjs`). No timer starts a complete run: it runs when its
answer is needed, before anything is published. To ask for one, start `CI` by
hand on `dev`. GitHub may have no Mac for one of its jobs; the run then starts
`rerun-unstarted.yml`, which asks for that job again three times at most.
The live checks of the real Windows driver (`windows-live-checks.cjs`) hold a
release: they are the only ones that click its menus. The unstable tests run
beside a release and do not hold it: their red names a test to repair, not a
fault of the commit.

### Prove a branch

```bash
gh workflow run ci.yml --ref <branch>                     # only what its changes reach
gh workflow run ci.yml --ref <branch> -f scope=complete   # everything
```

Each manual run has its own place in the queue, so several branches are proven
at once. `os_lanes` can only leave more systems out. The summary says what was
left out and why, and names the jobs that are red on `dev` too: they stay red.
A branch that starts from another branch (an integration batch) is compared
with it by `-f base=<that branch>`; what the base itself changes beside `dev`
is then proven by the run of the base, not by this one. Such a run never counts
as a proof for `dev`, which reads the runs of `dev` alone.

### Run the jobs before the push

```bash
npm run ci:local                                 # the jobs what HEAD adds to origin/dev starts
npm run ci:local -- --range=<commit>..<commit>
npm run ci:local -- --complete                   # every job, as a complete run
npm run ci:local -- --only='^linux/install'      # these jobs, and what they need
npm run ci:local -- --only='^linux/install' --row=Flatpak   # one row of them
```

On a Linux host with Docker, this runs the CI's own jobs from its own workflow
files, several at a time, each in a container on a clean copy of the commit: the
installers, the packages of each distribution, the oldest Python, the site and its
browsers. There is no second list: a job added to a workflow is run here too.
A step that this host cannot run, and every job of Windows or macOS, is printed
with its reason; the command then ends with `NOT GREEN` and exit code 2. A job
green on a commit is not run again on it (`--again` forgets that).
A red check does not stop the checks after it in the same job, as GitHub does: one
run shows them all. When the Windows unit rows are among the jobs, their whole suite
also runs under Wine (`--only='^windows/wine-suite'` runs it alone).
The code is in `tools/ci/local/`.

One timer is left, `dependency-advisories.yml` on Mondays: a flaw of a pinned
dependency is published while nothing changes here.

## A red test never hides whether the application starts

In a run that publishes nothing, Build and Install and launch run even when an
earlier stage failed, and say so in a warning. The lane's verdict stays red: it
still requires every stage. A macOS release keeps the strict chain, where a build
needs every test before it; on Windows and Linux nothing is published before the
verdict of every stage.

On macOS, Build carries the managed Ollama archives, so it still needs the jobs
that compile them. An archive whose qualifying cell failed, or found no Mac, is
packaged unqualified in such a run, with a warning.

## Website deployment

[`deploy-site.yml`](../../.github/workflows/deploy-site.yml) publishes the site to
GitHub Pages (branch mode, `gh-pages`) whenever site-relevant paths change:

| Branch | URL                                        |
| ------ | ------------------------------------------ |
| `main` | [ergopti.fr](https://ergopti.fr)           |
| `dev`  | [ergopti.fr/dev/](https://ergopti.fr/dev/) |

Each push rebuilds only the pushed branch's subdirectory, so the two stay
independent. A run of `main` starts the workflow by itself when it ends. GitHub
reads that trigger from `main` alone, so a run of `dev` dispatches the workflow
of `dev` itself, as soon as its Common lane is green: a red or a slow job in
another lane holds no page back.

## Package publication

[`publish-packages.yml`](../../.github/workflows/publish-packages.yml) runs on
every push to `main` and on manual dispatch. The package publication plan
(`npm run ci:package-publication-plan`) reads the module registry and lists
every package that is public (no `"private": true` in its `package.json`, or a
`pyproject.toml` without the `Private :: Do Not Upload` classifier) and whose
version npm or PyPI does not hold yet; the workflow publishes exactly that
list, with npm provenance. A package npm does not know at all is left out with a
notice: its first version is published by hand. A module root holds no `LICENSE` of its own, so the
workflow copies the repository's into each package before it packs it. Bumping a package's version on `main` is the release
request. The version and the changelog come from changesets
([Publish a package](../howto/publish-a-package.md#tell-users-what-changed)).

Trusted publishing (OIDC) authenticates every upload, so no token is stored.
npm links a package only once it exists, so the maintainer publishes each first
version, then links it with `npm trust` on the day of the second; PyPI accepts a
pending publisher (project, repository, workflow file and the `pypi`
environment) before the first. The steps are in
[Publish a package](../howto/publish-a-package.md#npm-the-first-version-of-a-package). Every package stays private until then.
