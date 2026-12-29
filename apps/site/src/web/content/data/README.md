<!-- apps/site/src/web/content/data/README.md -->

# Site content

The data the website renders, in plain JSON that any framework reads. Nothing
here is typed twice: the generated files are projections of the repository,
and the hand-edited catalogue holds only facts the repository cannot know
(other products and layouts), each with its source.

## Generated (`_generated/`, tracked, drift-gated)

Never edit these files: run `npm run gen` (or the generator named below).
The no-drift gate regenerates them and fails on any difference.

- `site_content.json`, from `tools/codegen/site/codegen-site-content.cjs`
  (schema 1):
  - `products`: the current names of `manifest/products.json`.
  - `packages`, `apps`: every module of the module registry, with `name`,
    `package_name`, `version`, `description`, `published` and `install`
    (`npm` is null with a `reason` while the package is private),
    `platforms` (`{available, reason}` per OS and the web), `entry`, `test`,
    `readme` (`title`, `summary`, `sections`, `examples`), `changelog`
    (`version`, `date`, `entries`) and `api` (`style`, `items`: `name`,
    `kind`, `signature`, `description`, `params`, `returns`, `throws`,
    `source`, read from the entry's exports and their JSDoc or LuaDoc). A
    package also has `translations`: by language, the `description` and the
    `sections` of its `README.<language>.md`, and the competitors section in
    that language.
  - `modules`: every section of the feature manifest with its `platforms`
    and `settings` (`path`, `family`, `type`, `default`, `recommended`,
    `enum_values`, English `label`, `platforms`, `requires`).
  - `actions`: every bindable action with its `kind` (single, axis, layer
    rows), English `label` and per-OS `{available, reason, equivalents}`.
  - `hotstrings`: `total`, `marker`, `terminators` and the `families`, each
    with its sections, counts, languages and the first entries as
    `examples` (`trigger`, `output`) in the section's language.
  - `layouts`: the layout registry with `variants`, `layers`, `dead_keys`,
    `licence`, `author` and `platforms`.
  - `platforms`: per OS, the release `status` (the stage declared in
    `manifest/platforms.json`, null when stable: no badge) and
    the real parity `gaps` the badge links to (`kind`, `path`, `label`,
    `status`, `reason`, `finding`).
  - `comparisons`: every product of the modules' `competitors.json`, with what
    each module says of it.
  - `comparison_ours`: our own side of each module that compares, computed from
    what each product does on each published system.
  - `comparison_translations`: by language, the sentences of `comparisons` a
    page shows and their translation, from the `competitors.<language>.json`
    beside each `competitors.json`. The English sentence is the key: a changed
    sentence without its new translation stops the generator.
  - `counts`: hotstrings, actions and settings (also per OS), layouts, UI and
    hotstring languages, and the test files of each suite.
  - `gaps`: the label keys without English text and the rows restricted
    without a reason, listed rather than filled in.
- `layout_metrics.json`, from `tools/codegen/site/codegen-site-layout-metrics.cjs`
  (schema 1): each layout of `catalog/layout_metrics_selection.json` measured
  on each of its English and French corpora by the analyzer the Comparer runs,
  with the Comparer's defaults: `metrics` (`id`, `name`, `info`, `unit`,
  `better`, `digits`), `layouts` (credits and license) and `corpora`, each
  with its license and `results` (`layout`, `mark` where QWERTY reads 100,
  `incomplete`, `finger_shares`, `metrics`).

- `data_keys.json`, from `tools/codegen/site/codegen-site-data-keys.cjs`: the flat
  table behind the `{{data:<key>}}` placeholders of the written content,
  `keys` (`{value, unit}`) and the file each key family is read from
  (`sources`): `analysis.<layout>.<metric>.<corpus>` (also `.mark.` and
  `.finger_load_<finger>.`), `corpus.<corpus>.char_share.<char>`,
  `corpus.<corpus>.bigram_share_with.<letter>` (% of bigram occurrences),
  `examples.top_letters.<corpus>`, `analysis.weights.<metric>`,
  `analysis.grades.<metric>.<grade>`, `analysis.model.<parameter>`,
  `layout.<id>.version`, `tap_hold.<app slug>.default_activation_ms`,
  `platforms.<app slug>.<os>.badge` (empty when stable) and `.gaps.count`,
  `hotstrings.<app slug>.count` and
  `counts.<path>`.

## Built at site build (`_history/`, ignored)

`site_history.json`, from `tools/codegen/site/codegen-site-history.cjs`: the
stable releases from the Git tags and the last-updated date of each module
and catalogue, in Paris time. It needs the full history and the tags; in a
shallow clone the generator stops, and `--allow-incomplete` writes the file
with `complete: false` and the reasons, for a page that then hides the dates.

## Comparisons

The products the site compares are not listed here: each module keeps them in
its own `competitors.json` (schema `manifest/competitors.schema.json`), and
`site_content.json` carries them under `comparisons`, one row per product with
its `category`, sourced features and descriptive facts, and per module what the
product does better and how the project differs. An absent value is unknown,
never a no. `tools/test/test-competitors.cjs` is the gate.

Our own answers are never written: the `ergopti` list of a `competitors.json`
only ties each compared feature to the features that answer for it
(`user_features`), to a fact of the project (`project`, or `ruled_out_by` for a
no), or says that nothing answers for it (`absent`).
`tools/lib/site/competitors/own-side.cjs` then reads the published systems that
have it: all of them is a yes, some is a « partly » that names them, none is a
no. `limit` says what a feature leaves out and turns a yes into a partly. A
column tied to nothing, or to a feature that is gone, stops the generator.

`catalog/layout_metrics_selection.json` (hand-edited, with its schema in
`catalog/schema/`) names the layouts and corpora the metrics cover.

English only for now: French will come through the `i18n` skill.
