--- macos/tests/unit/updater/engine/test_update_schedule_vectors.lua

--- ==============================================================================
--- MODULE: Update-Check Schedule Vectors (macOS)
--- DESCRIPTION:
--- Holds the macOS driver to the shared update-check schedule contract
--- (_shared/tests/lua/updater/schedule_contract.lua).
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.updater.schedule_contract")(helpers, helpers.shared("updater/data/"), "macOS")
