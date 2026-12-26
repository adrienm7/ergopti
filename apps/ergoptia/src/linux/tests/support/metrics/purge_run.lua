--- tests/support/metrics/purge_run.lua

--- ==============================================================================
--- MODULE: Native Purge Fixture
--- DESCRIPTION:
--- Asks a real collector to purge its history and drives the flush loop until
--- the dashboard's request is answered.
--- ==============================================================================

local M = {}

local Timings = require("core.timing.engine.timings")

--- Purges and waits for the answer.
--- @param collector table Isolated collector with a real writer.
--- @return table reply { success, path, recorded }
function M.run(collector)
	local uv = require("luv")
	local reply = nil
	assert(collector.request_metrics_maintenance("purge", function(success, path, recorded)
		assert(reply == nil, "a purge is answered once")
		reply = { success = success, path = path, recorded = recorded }
	end), "the purge was not accepted")
	-- Two writes at most: a flush already under way, then the tombstone's
	local deadline = uv.hrtime() + 4 * Timings.ms("keystats", "sqlite_operation_timeout_ms") * 1000000
	while reply == nil do
		assert(uv.hrtime() < deadline, "the purge was never answered")
		uv.sleep(1)
		uv.run("nowait")
		collector.pump_flush()
	end
	return reply
end

return M
