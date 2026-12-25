--- tests/unit/layouts/engine/composer/xkb/test_xkb_converter_symbols.lua

--- ==============================================================================
--- MODULE: Shared XKB Converter, Symbols File
--- DESCRIPTION:
--- Runs the shared contract over the symbols file of a small layout: levels, characters, borrowed keysyms, hints and template lines.
--- ==============================================================================

require("tests.lua.layouts.xkb.xkb_converter_symbols_contract").register(require("tests.helpers"))
