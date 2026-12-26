--- tests/unit/keyboard/tap_hold/test_shared_contracts.lua

--- ==============================================================================
--- MODULE: Shared Tap-Hold Contracts (Linux registration)
--- DESCRIPTION:
--- Runs the shared tap-hold contracts in this driver's suite, so both
--- interpreters judge the common code.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.keyboard.home_row_machine_contract").register(helpers, "linux")
require("tests.lua.keyboard.home_row_window_edges_contract").register(helpers, "linux")
require("tests.lua.keyboard.keyboards_editor_edges_contract").register(helpers, "linux")
require("tests.lua.keyboard.key_combination_owner_contract").register(helpers, "linux")
require("tests.lua.keyboard.tap_hold_keyboard_names_contract").register(helpers, "linux")
require("tests.lua.keyboard.tap_hold_copy_report_contract").register(helpers, "linux")
require("tests.lua.keyboard.tap_hold_migration_registry_contract").register(helpers, "linux")
require("tests.lua.keyboard.tap_hold_options_catalog_contract").register(helpers, "linux")
require("tests.lua.keyboard.tap_hold_small_rules_contract").register(helpers, "linux")
require("tests.lua.keyboard.tap_dance_machine_contract").register(helpers, "linux")
require("tests.lua.keyboard.tap_hold_translation_reading_contract").register(helpers)
require("tests.lua.keyboard.tap_hold_translation_writing_contract").register(helpers)
