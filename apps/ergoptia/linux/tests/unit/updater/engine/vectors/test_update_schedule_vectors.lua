--- linux/tests/unit/updater/engine/vectors/test_update_schedule_vectors.lua

--- ==============================================================================
--- MODULE: Update-Check Schedule Vectors (Linux)
--- DESCRIPTION:
--- Holds the Linux driver to the shared update-check schedule contract
--- (_shared/tests/lua/updater/schedule_contract.lua).
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.updater.schedule_contract")(helpers, helpers.driver_root() .. "/../_shared/updater/data/", "Linux")
