--- tests/unit/core/process/test_relaunch_breaker.lua

--- ==============================================================================
--- MODULE: Helper Relaunch Breaker Tests (Linux)
--- DESCRIPTION:
--- Registers the shared relaunch breaker contract: a helper that always exits
--- at once is launched a bounded number of times, then never again.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.relaunch_breaker_contract").register(helpers, { driver = "linux" })
