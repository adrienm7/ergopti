--- tests/unit/metrics/engine/lifecycle/test_session_first_instants.lua

--- A typing session at the ends of its clock: one opened on the first
--- millisecond, the first one after a long silence, and an input stamped
--- before the idle tick that was handled ahead of it.
local helpers = require("tests.helpers")
local Session = require("metrics.engine.session_machine")

local LIMITS = { micro_idle_ms = 100, session_timeout_ms = 1000 }

local function session()
	local rows = {}
	local state = { session_generation = 4, session_start_time = 0, session_last_active = 0, is_micro_idle = false }
	return state, rows, function(row) rows[#rows + 1] = row end
end

helpers.describe("typing session first instants", function()
	helpers.it("ends a session opened on the first millisecond", function()
		local state, rows, append = session()
		Session.input(state, append, LIMITS, 1, true)
		Session.input(state, append, LIMITS, 31, true)
		Session.close(state, append)
		helpers.assert_eq(rows, { { type = "session_start" }, { type = "session_end", duration_ms = 30 } })
	end)

	helpers.it("ends that session before the next one when no tick saw the timeout", function()
		local state, rows, append = session()
		Session.input(state, append, LIMITS, 1, true)
		Session.input(state, append, LIMITS, 5000, true)
		helpers.assert_eq(rows, { { type = "session_start" }, { type = "session_end", duration_ms = 0 },
			{ type = "session_start" } })
		helpers.assert_eq({ state.session_start_time, state.session_generation }, { 5000, 5 })
	end)

	helpers.it("opens a first session without ending one that never was", function()
		local state, rows, append = session()
		Session.input(state, append, LIMITS, 5000, true)
		helpers.assert_eq(rows, { { type = "session_start" } })
		helpers.assert_eq(state.session_generation, 4)
	end)

	helpers.it("gives no idle time to an input stamped before the idle tick", function()
		local state, rows, append = session()
		Session.input(state, append, LIMITS, 10, true)
		helpers.assert_eq(Session.tick(state, append, LIMITS, 111), "idle_start")
		Session.input(state, append, LIMITS, 105, true)
		helpers.assert_eq(rows[3], { type = "idle_end", duration_ms = 0 })
	end)
end)
