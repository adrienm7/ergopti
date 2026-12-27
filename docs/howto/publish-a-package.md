<!-- docs/howto/publish-a-package.md -->

# Publish a package

Packages are released from CI by trusted publishing, with provenance and the
repository license inside; no token is stored. The details live in
[CI and releases](../tooling/ci-and-releases.md#package-publication).

1. Create the module with `npm run new:module -- <group>/<name> "<description>"`.
   It starts `private`, so nothing is published by accident.
2. To make it public, remove `"private": true` from its `package.json` (the
   last commit, just before [its first version](#npm-the-first-version-of-a-package)) and
   give it a SemVer `version`, a `license`, `"README.md"` in `files` and
   `publishConfig` with `access: "public"` and `provenance: true`. A PyPI
   package needs a `pyproject.toml` with its name, its SemVer version and its files
   (`[tool.ergopti.files]`, see `tools/ci/publishing/pack-python.cjs`), without
   the `Private :: Do Not Upload` classifier.
3. The maintainer does once what only an account can do: [npm](#npm-the-first-version-of-a-package) or
   [PyPI](#pypi-the-first-version).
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

## npm: the first version of a package

npm links a package to this repository only once the package exists, so the maintainer publishes each first version
from their own account. After that, a push to `main` is enough. The commit that removes `"private": true` must be
on `dev`. Should it reach `main` first, nothing breaks: the workflow leaves out a package npm does not know, with
a notice.

What the maintainer does, for all the packages together:

1. Once: the account has two-factor authentication and an address that may be public, since npm shows the address of
   whoever publishes.
2. Paste this in a new folder, in a Bash terminal (Git Bash on Windows), with the commit to publish:

   ```sh
   git clone https://github.com/adrienm7/ergopti ergopti-npm && cd ergopti-npm
   git checkout <commit>
   npm ci --ignore-scripts
   npm login
   npm org ls ergopti
   npm run ci:package-publication-plan
   ```

   `npm login` opens the browser: one click. The last command lists the packages about to be published; stop if one is
   missing or unexpected.

3. Build them and rehearse. Nothing is sent, and each line must start with `+`:

   ```sh
   for dir in layout/keyviz features/tap-hold features/hotstrings/web layout/layouts analysis/analyzer; do
     node tools/ci/publishing/pack-package.cjs "packages/$dir" ../npm
   done
   PACKAGES="keyviz tap-hold hotstrings-web layouts analyzer"
   for name in $PACKAGES; do
     npm publish "../npm/ergopti-$name-0.1.0.tgz" --access public --provenance=false --dry-run 2>/dev/null
   done
   ```

4. Publish, in the same terminal: the same loop without `--dry-run`. npm asks for the second factor in the browser.
   keyviz comes first because layouts needs it. Provenance is off for this version alone: only CI can sign it.

   ```sh
   for name in $PACKAGES; do
     npm publish "../npm/ergopti-$name-0.1.0.tgz" --access public --provenance=false || break
   done
   ```

   After an error, take the names already published out of `PACKAGES` and run the loop again: npm refuses a version
   it has.

5. Check: `npm view @ergopti/keyviz version` prints `0.1.0`, and the same for the others.

A later wave follows the same steps with its own folders and names. A package comes after those it depends on:
`hotstrings-web` before `hotstrings`, then `keyviz`, `layouts`, `keyboard-web` and `emulator` in that order.

### Before the second version

The link lets CI publish without a password. npm drops one that has not published within two days, so make it on the
day of the next version, not before. In a terminal signed in to npm:

```sh
for name in keyviz tap-hold hotstrings-web layouts analyzer; do
  npx npm@^11.15.0 trust github "@ergopti/$name" --repo adrienm7/ergopti --file publish-packages.yml --allow-publish --yes
  sleep 2
done
```

The browser opens for the first one: tick « skip two-factor authentication for the next 5 minutes », and the others
follow alone. `--allow-publish` matters: without it npm lets the workflow prepare a version, not publish it.

The same by hand, for one package: npmjs.com, package settings, « Trusted publisher », GitHub Actions, user
`adrienm7`, repository `ergopti`, workflow `publish-packages.yml`, no environment, and `npm publish` ticked among the
allowed actions.

Once the workflow has published that version, choose « Require two-factor authentication and disallow tokens » in the
package settings, « Publishing access ».

## PyPI: the first version

PyPI accepts the link before the project exists, so CI publishes the first version too. For the project `ergopti`:

1. Sign in to pypi.org, open « Publishing » in the sidebar of the account, not of a project, and add a pending
   publisher for GitHub: project `ergopti`, owner `adrienm7`, repository `ergopti`, workflow `publish-packages.yml`,
   environment `pypi`. Click « Add ».
2. Remove the line `"Private :: Do Not Upload"` from `packages/layout/generator/pyproject.toml`, on `dev`.
3. Once it reaches `main`, the workflow publishes it. Check with `pip install "ergopti[xkb]"`.

A pending publisher does not reserve the name: until the first version is out, anyone may take it. Do the three steps
close together.

To rehearse without sending anything:

```sh
node tools/ci/publishing/pack-python.cjs packages/layout/generator ../py/src
python3 -m venv ../py/env
../py/env/bin/pip install build twine
../py/env/bin/python -m build ../py/src --outdir ../py/dist
../py/env/bin/twine check --strict ../py/dist/*
```
