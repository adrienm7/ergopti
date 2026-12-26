<!-- docs/howto/publish-a-package.md -->

# Publish a package

Packages are released from CI by trusted publishing, with provenance and the
repository license inside; no token is stored. The details live in
[CI and releases](../tooling/ci-and-releases.md#package-publication).

1. Create the module with `npm run new:module -- <group>/<name> "<description>"`.
   It starts `private`, so nothing is published by accident.
2. To make it public, remove `"private": true` from its `package.json` (the
   last commit, just before [its first version](#the-first-version-of-a-package)) and
   give it a SemVer `version`, a `license`, `"README.md"` in `files` and
   `publishConfig` with `access: "public"` and `provenance: true`. A PyPI
   package needs a `pyproject.toml` with its name, its SemVer version and its files
   (`[tool.ergopti.files]`, see `tools/ci/publishing/pack-python.cjs`), without
   the `Private :: Do Not Upload` classifier.
3. Once per package, the maintainer links the trusted publisher: the
   `@ergopti` npm organization with this repository and
   `.github/workflows/publish-packages.yml`, or a PyPI pending publisher with
   the `pypi` environment.
4. Preview what would be released with `npm run ci:package-publication-plan`
   and run `npm run test:package-publication`.
5. Release it: once a new version reaches `main`, `publish-packages.yml`
   publishes every package whose version npm or PyPI does not have yet.

## Tell users what changed

A change to a file a published package ships comes with a changeset, in the same
commit. `npm run test:package-changesets`, part of every push, refuses one without.

1. `npm run changeset`: pick the package, say whether the change is a patch, a minor
   or a major one, and describe it in one or two sentences for its users.
2. Commit the `.changeset/*.md` file it wrote with the change.
3. When it is time to release, `npm run version:packages` turns every waiting
   changeset into a new version and a `CHANGELOG.md` entry, and moves the packages
   that depend on it. Review and commit the result; it is published from `main`.

A change that breaks a program written against the released version needs a major
changeset. `npm run test:package-api`, part of every push, packs the released version
again from Git, compares the types of both and names what is gone or no longer fits;
the workflow asks again before it publishes. The same check refuses `any` in the public
API of a prepared package: it hides such changes, so give the name a type in its JSDoc.

A private package needs none: its first publication sets its version. Until
`packages/features/hotstrings/web` is a workspace of the root `package.json`, the tool
does not see it: bump its version and write its `CHANGELOG.md` entry by hand.

## The first version of a package

npm accepts a trusted publisher only on a package that exists, so the maintainer
publishes each first version from their own account, with two-factor
authentication and no token. The commit that removes `"private": true` must be on
`dev`. Should it reach `main` first, nothing breaks: the workflow leaves out a package
npm does not know, with a notice, and exits without an error.

1. In a new folder, take that exact commit and the pinned tools:

   ```sh
   git clone https://github.com/adrienm7/ergopti ergopti-npm
   cd ergopti-npm
   git checkout <commit>
   npm ci --ignore-scripts
   ```

2. npm shows the address of the account that publishes to everyone: give the
   account one that may be public. Sign in, then check the account and the list.
   The last command names the packages about to be published, and nothing else:

   ```sh
   npm login
   npm org ls ergopti
   npm run ci:package-publication-plan
   ```

3. Build the packages. Each command prints the file it wrote:

   ```sh
   node tools/ci/publishing/pack-package.cjs packages/layout/keyviz ../npm
   node tools/ci/publishing/pack-package.cjs packages/features/tap-hold ../npm
   node tools/ci/publishing/pack-package.cjs packages/features/hotstrings/web ../npm
   node tools/ci/publishing/pack-package.cjs packages/layout/layouts ../npm
   node tools/ci/publishing/pack-package.cjs packages/analysis/analyzer ../npm
   ```

4. Rehearse: the same commands with `--dry-run` send nothing. Then publish, one at a
   time, keyviz first because layouts needs it. npm asks for the second factor in
   the browser. Provenance is off for this version alone: only CI can sign it.

   ```sh
   npm publish ../npm/ergopti-keyviz-0.1.0.tgz --access public --provenance=false
   npm publish ../npm/ergopti-tap-hold-0.1.0.tgz --access public --provenance=false
   npm publish ../npm/ergopti-hotstrings-web-0.1.0.tgz --access public --provenance=false
   npm publish ../npm/ergopti-layouts-0.1.0.tgz --access public --provenance=false
   npm publish ../npm/ergopti-analyzer-0.1.0.tgz --access public --provenance=false
   ```

5. Check: `npm view @ergopti/keyviz` shows version 0.1.0 and its README, and the same
   for the other four.
6. Just before the next version of a package, and not earlier because npm drops an
   unused link after two days: on npmjs.com, package settings, « Trusted publisher »,
   GitHub Actions, owner `adrienm7`, repository `ergopti`, workflow
   `publish-packages.yml`. Then choose « Require two-factor authentication and
   disallow tokens » under « Publishing access ».
