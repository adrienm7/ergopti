<!-- tools/test/README.md -->

# Checks

The checks of the repository. `verify-change.cjs` picks the ones a change needs,
`run-js-suite.cjs` runs those of `features/`. A new check goes into the folder of
its subject.

- `actions/`: gestures, shortcuts and desktop actions.
- `ai/`: models, prompts and the local servers.
- `analyzer-comparer/`: the layout comparison of the analyzer.
- `analyzer-formats/`: the layout formats the analyzer reads.
- `app-windows-semantic-markup/`: the HTML of the application's windows.
- `browser/`: checks that open a real browser.
- `ci/`: what CI runs, when, and how it reports.
- `ci_readers/`: the readers of the workflows, of the test lists and of their reports.
- `contracts/`: modules, settings and platforms that must agree.
- `coverage/`: how much of the code the checks run, measured and held to a floor.
- `editor-package/`: the layout editor package.
- `features/`: the list of every JavaScript check, by feature.
- `fixtures/`: files the checks read.
- `hotstrings/`: the catalogue, the engine and the editor of hotstrings.
- `i18n/`: translations.
- `infrastructure/`: the runners and the generators themselves.
- `layouts/`: keyboard layouts, their files and their layers.
- `ledgers/`: counts and exceptions that may only shrink.
- `lib/`: code the checks share.
- `libraries/`: the shared code of the tools.
- `lint/`: format, wording and forbidden literals.
- `linux/`: the Linux packages and driver.
- `macos/`: the macOS packages and driver.
- `menus/`: menu rows and their declarations.
- `metrics/`: typing statistics.
- `mutation/`: tests that kill the changes a mutation run plants.
- `network/`: downloads, proxies and certificates.
- `page-mutation/`: the same for the code of the windows.
- `pages/`: the windows of the application.
- `push_gates/`: which checks a push runs, and which results it may reuse.
- `python-network/`: the Python network adapters.
- `release/`: packages, updates and field runs.
- `screen-reader/`: what a screen reader says.
- `site/`: the site's pages and content.
- `structure/`: where files may live.
- `support/`: page and system stand-ins the checks load.
- `svelte-site/`: the site's components.
- `tools-codegen/`: the generators, function by function.
- `ui-pages/`: the pages of the windows, function by function.
- `web-layout-editor-mutation/`: mutation tests of the layout editor and its windows.
- `windows/`: the Windows driver and its AutoHotkey suites.
