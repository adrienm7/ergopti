--- tests/unit/metrics/engine/storage/sqlite/test_open_probe_queries.lua

--- ==============================================================================
--- MODULE: How Many Processes The Open Probe Costs
--- DESCRIPTION:
--- Each query is one sqlite3 process. A file that held nothing has no seed to
--- ask about, so it is probed with one of them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("metrics.engine.journal.open_probe")

helpers.describe("open probe: its processes", function()
	helpers.it("open-probe: a new store is asked once, without the seed question", function()
		local questions = {}
		local missing, devices, unfinished = Probe.read(function(sql)
			questions[#questions + 1] = sql
			return ""
		end, false)
		helpers.assert_eq(#questions, 1)
		helpers.assert_eq({ missing, devices, unfinished }, { {}, "", false })
		helpers.assert_true(not questions[1]:find("unfinished", 1, true), questions[1])
	end)
end)
