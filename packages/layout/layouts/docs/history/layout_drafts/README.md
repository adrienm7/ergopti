<!-- packages/layout/layouts/docs/history/layout_drafts/README.md -->

# Layout drafts

The drafts that led to Ergopti: seven steps from Optimot, 37 drafts of Optim7 on
an ErgoDox and 23 on an ISO keyboard. The site draws them one by one on
`/ergopti/history`.

- `optimot_ergodox_v<n>.keylayout`, `optim7_ergodox_v<n>.keylayout` and
  `optim7_iso_v<n>.keylayout`: what the keys with a macOS code type, on four layers.
- `drafts.json`: the rest of each draft, by KLAnext's key number. A `.keylayout`
  has no place for the ErgoDox keys without a macOS code (outer and inner columns,
  row under the letters, thumbs), nor for Tab, Shift or an arrow put elsewhere. It
  also keeps the finger of each key, the words of the file's name (`note`) and a
  fingerprint of the source.
- `advantage360_optim7.jpg` and `advantage360_optimot.jpg`: two arrangements for a
  Kinesis Advantage360 that no other file holds.

The seven Optimot drafts existed only as pictures. Two readers transcribed them
apart. The AltGr sign of the 7 key is `<unknown>`: the font of the pictures draws
the minus and the non-breaking hyphen alike. The pictures name Patrick Jamet, the
author of [Optimot](https://optimot.fr), so these files stay under the license of
his layout (`catalog/common/optimot/NOTICE`).

The picture of the ISO version 36 showed two keys otherwise than its file:
`pictured` keeps them.

`tools/maintainer/convert_layout_drafts.cjs` wrote these files from the KLAnext
files and pictures Git still holds, and its `--check` compares every key and layer
with them. `npm run test:layout-drafts` proves the same from the fingerprints.
