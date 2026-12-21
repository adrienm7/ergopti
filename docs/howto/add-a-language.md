<!-- docs/howto/add-a-language.md -->

# Add a language

The interface text lives once, in the `@ergopti/i18n` package; the drivers
read a generated mount of it. Never edit the mount.

1. Add the code to the `order` array of
   `packages/services/i18n/catalog/common/locale_order.json`, the one list of
   locales.
2. Give it its native name and flag emoji in
   `packages/services/i18n/catalog/common/locale_names.json`. A right-to-left
   script is detected from the native name, so nothing else marks the
   direction.
3. Create `packages/services/i18n/locales/<code>.json` from `en.json`, the
   canonical key set, and translate every value. `npm run new:locale-key`
   adds a key to every locale at once later on.
4. Draw the flag: add a builder to `REGISTRY` in
   `tools/locale/generate_flags.py`, then run
   `python tools/locale/generate_flags.py` (it needs Pillow) to write the PNG
   and BMP icons.
5. Add the code to the Linux menu flag outputs listed in
   `tools/build/generators.cjs`, then regenerate everything with `npm run gen`
   (the mount, the Windows and macOS locale tables and the flag icons).
6. List what is still untranslated with `npm run i18n:missing -- --locale <code>`.
7. Run the gates: `npm run test:locale-order`, `npm run test:locale-names`,
   `npm run gen:check` and `node ./tools/test/verify-change.cjs`.
