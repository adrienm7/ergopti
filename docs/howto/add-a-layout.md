<!-- docs/howto/add-a-layout.md -->

# Add a layout

The layouts the apps download live in the `@ergopti/layouts` catalog.

1. Copy `packages/layout/layouts/catalog/common/ergol/` to
   `packages/layout/layouts/catalog/common/<id>/` and replace its
   `<id>.keylayout`, `meta.toml` and `manifest.toml`. The allowed `meta.toml`
   keys are listed in `packages/layout/layouts/catalog/common/README.md`; a
   layout under another licence than MIT carries its `LICENSE` file.
2. Optionally add its source, `sources/<id>.toml`, in the format of
   `packages/layout/format/schema/layout-source-format.md`, and rebuild the
   `.keylayout` from it with `node tools/layout-source.cjs`.
3. Regenerate the registry index with `npm run build:layouts-index`; the
   index is generated, never edited.
4. Run the gates: `npm run test:layouts-registry`,
   `npm test --workspace @ergopti/layouts` and, with a source,
   `npm run test:layout-sources`.

Importing third-party layouts into the analyser's library is another task:
the `tools/build/import-*-layouts.cjs` scripts re-encode them, then
`npm run codegen:layout-analysis-data:js` rebuilds the library. The Ergopti
Windows keyboard DLL has its own recipe in
[Windows keyboard layout](../../packages/layout/generator/docs/windows-keyboard-layout.md).
