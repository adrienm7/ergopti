--- tests/unit/keyboard/engine/config/test_key_pair_owner.lua

--- ==============================================================================
--- MODULE: Ordered Key Pair Owner (macOS registration)
--- DESCRIPTION:
--- Runs the shared contract key_combination_owner_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.key_combination_owner_contract").register(require("tests.helpers"), "macos")
