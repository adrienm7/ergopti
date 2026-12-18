<!-- docs/templates/module-readme.md -->

# {{package}}

{{description}}

## Purpose

What the module is for, who uses it, and what it leaves to other modules.

## Public API

The public entry is `{{entry}}`. Describe what it exports; nothing else of
the module may be imported from outside it.

## Data

Where the module's hand-edited data lives (`catalog/`, `schema/`,
`locales/`), its format and who reads it. Write « None. » when the module
holds no data.

## Tests

Run the module's tests from the repository root:

```sh
{{test}}
```

Say which folders of `tests/` hold what, and what the tests need on each
platform.

## How to add…

Short recipes for the common changes, each naming the exact folder or file:
« How to add a rule: … ».
