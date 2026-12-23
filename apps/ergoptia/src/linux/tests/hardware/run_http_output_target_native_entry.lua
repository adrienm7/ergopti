--- tests/hardware/run_http_output_target_native_entry.lua
--- ==============================================================================
--- MODULE: Native Retained Output Fixture Bootstrap
--- DESCRIPTION:
--- Resolves only the supplied source-admitted driver and executes its native fixture.
--- ==============================================================================

local driver = assert(arg[1], "Exact native driver root is required")
package.path = driver .. "/?.lua;" .. driver .. "/?/init.lua;"
    .. driver .. "/../_shared/?.lua;" .. driver .. "/../_shared/?/init.lua;" .. package.path
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local compat = require("core.lifecycle.engine.compat.utf8")
if compat.install then compat.install() end
dofile(driver .. "/tests/hardware/run_http_output_target_native.lua")
