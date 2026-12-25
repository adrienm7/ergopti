--- tests/unit/metrics/engine/storage/test_transfer_job.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Job Contract (Linux)
--- DESCRIPTION:
--- Runs the shared statistics transfer contract with this driver's own AES. The
--- other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local aes = require("tests.support.metrics.native_aes")

require("tests.lua.metrics.transfer_job_contract").register(helpers,
	{ aes = aes, json = require("core.text.engine.json"), random = require("core.crypto.engine.random_source").bytes })
require("tests.lua.metrics.transfer_ports_contract").register(helpers, { json = require("core.text.engine.json") })
require("tests.lua.metrics.backup_ports_contract").register(helpers, { json = require("core.text.engine.json") })
require("tests.lua.metrics.transfer_service_contract").register(helpers, { json = require("core.text.engine.json") })
