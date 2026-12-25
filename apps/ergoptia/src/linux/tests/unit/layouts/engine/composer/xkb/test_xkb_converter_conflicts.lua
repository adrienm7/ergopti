--- tests/unit/layouts/engine/composer/xkb/test_xkb_converter_conflicts.lua

--- ==============================================================================
--- MODULE: Shared XKB Converter, Compose Conflicts
--- DESCRIPTION:
--- Runs the shared contract over the conflicts two actions of one state meet, and the order its compositions take.
--- ==============================================================================

require("tests.lua.layouts.xkb.xkb_converter_conflicts_contract").register(require("tests.helpers"))
