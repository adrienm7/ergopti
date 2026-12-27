--- tests/unit/diagnostics/ui/test_global_switcher_evidence.lua

--- ==============================================================================
--- MODULE: Global Switcher Probe Event Evidence and Retained Helpers
--- DESCRIPTION:
--- The report must say which identity each posted key was expected to carry and
--- whether it was a release, and a helper whose start was refused but which is
--- still running must be kept as a debt instead of being forgotten.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.global_switcher_world")

helpers.describe("global switcher probe event evidence", function()
	helpers.it("records the expected identity of each key of a healthy chord", function()
		local _, report = World.run()
		helpers.assert_eq(report.status, "observed")
		local recorded = {}
		for _, entry in ipairs(report.event_identity) do
			recorded[#recorded + 1] = { cleanup = entry.cleanup, tag = entry.expected_tag,
				pid = entry.expected_pid, state = entry.expected_state, bound = entry.private_state_bound }
		end
		local expected = {}
		for index = 1, 4 do
			expected[index] = { cleanup = false, tag = 0x47534F00 + index, pid = 303, state = 1649760492,
				bound = true }
		end
		helpers.assert_eq(recorded, expected)
	end)
end)

helpers.describe("global switcher probe refused helper still running", function()
	helpers.it("keeps it as a cleanup debt and reports nothing as retired", function()
		local world = World.run({
			start = function() return false end,
			is_running = function() return true end,
		})
		helpers.assert_eq(world.report.status, "pending")
		helpers.assert_eq(world.report.cleanup_debt, true)
		helpers.assert_eq(world.report.tasks_retired, false)
		helpers.assert_true(next(world.owner.tasks) ~= nil)
		helpers.assert_eq(#world.posts, 0)
	end)
end)
