<!-- docs/tooling/deprecation-policy.md -->

# Deprecation policy

A public surface of a module (an export of the entry its `module.json` names,
or a root npm script) is never removed without warning: it is deprecated
first, keeps working and warns for at least one whole major version, and goes
only in a later major (maintainer decision, engineering platform item 11).

## Deprecating

1. Add an entry to `manifest/deprecations.json`: `id` (kebab-case), `module`
   (a module name, whose `package.json` version counts), `kind` (`export` or
   `npm-script`), `name`, `since` (the version that starts warning, not ahead
   of the module's), `removal` (a later major, `X.0.0`) and `replacement`.
2. Make the surface warn:
   - an export carries a JSDoc `@deprecated` block naming the entry id and
     its replacement;
   - a script starts with `node ./tools/dev/deprecated-script.cjs <id> && `,
     which prints the entry on stderr before the command runs.
3. The commit that deprecates is a `feat`; the removal, once the module
   reaches `removal`, is a breaking change (`feat!:`).

## The gate

`npm run test:deprecations` (`tools/test/test-deprecations.cjs`) refuses a
surface removed before its `removal`, one that stops warning, and one still
present once its module has reached `removal` (remove it, or move the
removal and say why in the commit).
