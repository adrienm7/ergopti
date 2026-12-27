<!-- docs/howto/README.md -->

# How-to recipes

Short, checked step lists for the tasks a contributor repeats. Each recipe
names the files to edit, the command that regenerates what depends on them and
the gates that prove the result. `tools/test/test-howto-recipes.cjs` checks
that every path and npm script a recipe names exists.

- [Add a language](add-a-language.md): a new locale of the app's interface.
- [Add a layout](add-a-layout.md): a keyboard layout in the downloadable
  registry.
- [Change a data format](change-a-format.md): the layout source or a catalog,
  its version and its migration.
- [Change the social preview picture](../../tools/social-preview/README.md): the
  image shown for a link to the repository or the website.
- [Describe a feature](describe-a-feature.md): what the app does, once, for the
  site, the documentation and the application stores.
- [Publish the Android keyboard on Google Play](publish-on-google-play.md): the
  forms, the texts and the steps, and what F-Droid would need.
- [Publish a package](publish-a-package.md): a module released on npm or PyPI.
- [Debug a Windows keyboard stall](debug-a-windows-keyboard-stall.md): keys
  that stop answering or lag on Windows.
