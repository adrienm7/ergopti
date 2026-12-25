--- _shared/tests/lua/ai/policy/process_limits_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Process Limits Behaviour Contract
--- DESCRIPTION:
--- The default cadences and output bound every process owner starts from, and
--- the independence of the tables two owners receive.
--- ==============================================================================

local M = {}

local ProcessLimits = require("ai.engine.policy.process_limits")

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Process limits: the defaults", function()
		for _, case in ipairs({
			{ "a worker is retried every 25 ms", "worker_retry_ms", 25 },
			{ "a process group is observed every 25 ms", "group_recheck_ms", 25 },
			{ "a process keeps at most 64 KiB of output", "max_output_bytes", 65536 },
		}) do
			helpers.it(case[1], function()
				helpers.assert_eq(ProcessLimits.defaults()[case[2]], case[3])
			end)
			helpers.it(case[1] .. ", even after another owner changed its own copy", function()
				local held = ProcessLimits.defaults()
				ProcessLimits.defaults()[case[2]] = 1
				helpers.assert_eq(held[case[2]], case[3], "a copy already held")
				helpers.assert_eq(ProcessLimits.defaults()[case[2]], case[3], "a later copy")
			end)
		end
	end)
end

return M
