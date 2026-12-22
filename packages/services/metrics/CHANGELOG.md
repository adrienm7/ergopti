<!-- packages/services/metrics/CHANGELOG.md -->

# @ergopti/metrics

## Unreleased

- Added the ledger row format 2 (`catalog/common/ledger_rows.json`,
  `src/common/journal/row_format.lua`): one rule cuts the typing ledger into
  rows on Windows, macOS and Linux, and each keystroke keeps only the metadata
  a reader uses. A row is dated by its first keystroke and never holds keys of
  two local days.
- Added the pure codec of the metrics vault (`src/common/privacy/vault_codec.lua`):
  the version 2 envelope that names its key and carries an HMAC, key ids, and
  the recovery code. No driver writes version 2 envelopes yet.
- Added the metrics vault keyring (`src/common/privacy/vault_keyring.lua`): a
  random folder key wrapped in `vault.key` by the recovery code and by each
  device's own key. Once a keyring is attached, the shared typed-text cipher
  seals version 2, refuses a value whose MAC fails, and refuses to store typed
  text while the vault is locked on the device.
- Added the vault pass of the typed-text migration: clear and version 1 values
  are sealed row by row, each new envelope is opened again before the old form
  is dropped, and a value of another machine is kept. `journal/ledger_rewrite.lua`
  seals a stored `data.sql` the same way, resumably, while rows are appended.
- Hardened the metrics vault before any driver creates one: values are sealed
  under random IVs, a write of `vault.key` counts only once it reads back, each
  device heals a lost file or line from its own copy, two vaults created before
  a sync keep both keys, a cut line refuses the file, and a file cannot ask for
  an unbounded derivation. `text_crypto.lua` no longer composes commands that
  carry a key.
- Created from the shared metrics engine, its data and its dashboard helpers,
  served to the app at their old paths by generated mounts.
- `src/web/metrics_hotstrings.js`: rank hotstrings and families by uses or time
  saved, and compare the habit of using them with the previous period.
