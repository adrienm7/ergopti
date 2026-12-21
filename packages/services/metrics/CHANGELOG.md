<!-- packages/services/metrics/CHANGELOG.md -->

# @ergopti/metrics

## Unreleased

- Added the ledger row format 2 (`catalog/common/ledger_rows.json`,
  `src/common/journal/row_format.lua`): one rule cuts the typing ledger into
  rows on Windows, macOS and Linux, and each keystroke keeps only the metadata
  a reader uses.
- Added the pure codec of the metrics vault (`src/common/privacy/vault_codec.lua`):
  the version 2 envelope that names its key and carries an HMAC, key ids, and
  the recovery code. No driver writes version 2 envelopes yet.
- Added the metrics vault keyring (`src/common/privacy/vault_keyring.lua`): a
  random folder key wrapped in `vault.key` by the recovery code and by each
  device's own key. Once a keyring is attached, the shared typed-text cipher
  seals version 2, refuses a value whose MAC fails, and refuses to store typed
  text while the vault is locked on the device.
- Created from the shared metrics engine, its data and its dashboard helpers,
  served to the app at their old paths by generated mounts.
