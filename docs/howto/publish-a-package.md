<!-- docs/howto/publish-a-package.md -->

# Publish a package

Packages are released from CI by trusted publishing, with provenance and the
repository licence inside; no token is stored. The details live in
[CI and releases](../tooling/ci-and-releases.md#package-publication).

1. Create the module with `npm run new:module -- <group>/<name> "<description>"`.
   It starts `private`, so nothing is published by accident.
2. To make it public, remove `"private": true` from its `package.json` and
   give it a SemVer `version`, a `license`, `"README.md"` in `files` and
   `publishConfig` with `access: "public"` and `provenance: true`. A PyPI
   package needs a `pyproject.toml` with its name and SemVer version, without
   the `Private :: Do Not Upload` classifier.
3. Once per package, the maintainer links the trusted publisher: the
   `@ergopti` npm organisation with this repository and
   `.github/workflows/publish-packages.yml`, or a PyPI pending publisher with
   the `pypi` environment.
4. Preview what would be released with `npm run ci:package-publication-plan`
   and run `npm run test:package-publication`.
5. Bump the version. Once the bump reaches `main`, `publish-packages.yml`
   publishes every package whose version npm or PyPI does not have yet.
