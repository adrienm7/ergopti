--- tests/unit/keyboard/engine/config/test_migration_registry.lua

--- ==============================================================================
--- MODULE: Tap-Hold Migration Registry (macOS registration)
--- DESCRIPTION:
--- Runs the shared contract tap_hold_migration_registry_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_hold_migration_registry_contract").register(require("tests.helpers"), "macos")
