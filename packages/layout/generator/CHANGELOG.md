<!-- packages/layout/generator/CHANGELOG.md -->

# @ergopti/generator

## Unreleased

- Created from the Windows KLC generator and the keyboard layout DLL writer.
- Took the macOS .keylayout and bundle generator and its Python helpers; the
  generator now takes its input and output folders as arguments.
- The source converter takes the physical-key registry as input instead of
  reading it from the repository.
- Removed the macOS Ergopti++ variant, paused since v2.2.2 and now abandoned.
