--- tests/unit/layouts/engine/composer/xkb/test_xkb_converter_levels.lua

--- ==============================================================================
--- MODULE: Shared XKB Converter, Levels and Types
--- DESCRIPTION:
--- Runs the shared contract over the keycode table, the level plan, the types file and the reports about levels and unplaced keys.
--- ==============================================================================

require("tests.lua.layouts.xkb.xkb_converter_levels_contract").register(require("tests.helpers"))
