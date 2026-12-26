<!-- docs/howto/add-a-language.md -->

# Add a language

The interface text lives once, in the `@ergopti/i18n` package; the drivers
read a generated mount of it. Never edit the mount. The example below adds
Finnish, `fi`.

1. Add the code to the `order` array of
   `packages/services/i18n/catalog/common/locale_order.json`, the one list of
   locales. Add it at the same place to the `enum_values` of the typography
   language in `apps/ergoptia/src/_shared/settings/data/features/manifest.toml`,
   which offers every interface language in that order.
2. Give it its native name and flag emoji in
   `packages/services/i18n/catalog/common/locale_names.json`. A right-to-left
   script is detected from the native name, so nothing else marks the
   direction.
3. Create `packages/services/i18n/locales/<code>.json` from `en.json`, the
   canonical key set, and translate every value. `npm run new:locale-key`
   adds a key to every locale at once later on.
4. Translate the texts that live beside their data, one entry per language:
   - the descriptions of the hotstring packs, in
     `packages/features/hotstrings/catalog/common/catalogue/`,
     `packages/features/hotstrings/catalog/languages/` and
     `packages/layout/layouts/catalog/common/ergopti/hotstrings/`;
   - the quotes, dash and example of
     `packages/features/hotstrings/catalog/common/typography.json`;
   - the screen reading language of
     `packages/features/shortcuts/catalog/common/ocr_languages.json`.
5. Draw the flag: add a builder to `REGISTRY` in
   `tools/locale/generate_flags.py`, then run
   `python tools/locale/generate_flags.py` (it needs Pillow) to write the PNG
   and BMP icons. Commit the new flag only: another Pillow version can redraw
   the others by a few pixels.
6. Add the code to the Linux menu flag outputs listed in
   `tools/build/generators/generators.cjs`. Then run `npm run gen`, which regenerates the
   mount, the Windows and macOS locale tables and the flag icons. It stops with
   the name of any text step 4 left out.
7. List what is still untranslated with `npm run i18n:missing -- --locale <code>`.
8. Run the gates: `npm run test:locale-order`, `npm run test:locale-names`,
   `npm run gen:check` and `node ./tools/test/verify-change.cjs`. Some driver
   tests state the number of languages on purpose, so that none disappears
   unseen: raise that number where the gate names it.
