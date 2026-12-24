--- tests/unit/layouts/engine/composer/test_xkb_converter_dead_keys.lua

--- ==============================================================================
--- MODULE: Shared XKB Converter, Dead-Key Triggers
--- DESCRIPTION:
--- Runs the shared contract over the keysym each dead key of a small layout sends.
--- ==============================================================================

require("tests.lua.layouts.xkb_converter_dead_keys_contract").register(require("tests.helpers"))
