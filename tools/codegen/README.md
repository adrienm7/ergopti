<!-- tools/codegen/README.md -->

# Code generators

Each script here turns one source of truth into the files the apps, the site and
the packages read. `npm run gen` runs them all; the pre-commit hook runs those a
commit concerns. Never edit what they write: change the source, or the script.

| To change the generated…                                            | Open          |
| ------------------------------------------------------------------- | ------------- |
| Action catalogue, gestures, key sequences, tap dances               | `actions/`    |
| AI profiles and prompts                                             | `ai/`         |
| App folders, identifiers, icons, theme, locales of the native code  | `app/`        |
| Hotstring catalogue, families, terminators, word and personal lists | `hotstrings/` |
| Keyboard layouts, their editor, analysis and key names              | `layouts/`    |
| Tray menu rows, icons and window titles                             | `menu/`       |
| Statistics queries, tokens and policies                             | `metrics/`    |
| Downloads, proxy, managed runtimes and update schedule              | `network/`    |
| Repository docs and lists: paths, scopes, glossary, diagrams        | `repository/` |
| Settings schema, keys, migrations, features and their parity        | `settings/`   |
| Site content, history, tokens and captions                          | `site/`       |

`unicode/` holds the Unicode tables two of them read. A generator is registered in
`tools/build/generators/generators.cjs`. `new-driver.js` starts the files of a new platform.
