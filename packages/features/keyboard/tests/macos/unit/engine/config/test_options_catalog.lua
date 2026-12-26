--- tests/unit/keyboard/engine/config/test_options_catalog.lua

--- ==============================================================================
--- MODULE: Hold Options and Key Catalogue (macOS registration)
--- DESCRIPTION:
--- Runs the shared contract tap_hold_options_catalog_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_hold_options_catalog_contract").register(require("tests.helpers"), "macos")
