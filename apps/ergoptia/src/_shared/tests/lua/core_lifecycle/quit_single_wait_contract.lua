--- _shared/tests/lua/core_lifecycle/quit_single_wait_contract.lua

--- ==============================================================================
--- MODULE: One Quit Waits At A Time
--- DESCRIPTION:
--- Clicking Quit again while it waits for a write to finish must not start a
--- second wait: its poll found the exit the first one had started, and told the
--- user that Quit was refused while the driver was quitting.
--- ==============================================================================

local QuitAdmission = require("core.lifecycle.engine.shutdown.quit_admission")

--- Ports over a clock and a writer the case moves.
--- @return table ports, table seen
local function build()
	local seen = { clock = 0, writing = true, exiting = false, timers = {}, admitted = 0, refused = {} }
	return {
		facts = function()
			return { owner_available = true, exit_pending = seen.exiting, reload_pending = false,
				writer_active = seen.writing, publication_pending = false }
		end,
		schedule = function(_, callback) seen.timers[#seen.timers + 1] = callback; return true end,
		now = function() return seen.clock end,
		timeout = 10, poll = 1,
		on_admitted = function() seen.admitted = seen.admitted + 1; seen.exiting = true end,
		on_refused = function(decision)
			seen.refused[#seen.refused + 1] = decision.already_waiting and "already waiting" or decision.cause
		end,
		warn = function() end,
	}, seen
end

--- Fires every poll armed so far, once each.
local function fire(seen)
	local timers = seen.timers
	seen.timers = {}
	for _, callback in ipairs(timers) do callback() end
end

return function(helpers)
	helpers.describe("one Quit waits at a time (quit-single-wait)", function()
		helpers.it("(quit-single-wait) three clicks during a write start one exit and no late refusal", function()
			local await = QuitAdmission.single_wait()
			local ports, seen = build()
			for _ = 1, 3 do helpers.assert_eq(await(ports), "waiting") end
			helpers.assert_eq(#seen.timers, 1, "three clicks arm one poll")
			helpers.assert_eq(seen.refused, { "already waiting", "already waiting" }, "each later click is told")
			seen.writing = false
			fire(seen)
			helpers.assert_eq(seen.admitted, 1)
			helpers.assert_eq(#seen.refused, 2, "the exit brings no refusal of its own")
			helpers.assert_eq(#seen.timers, 0)
		end)

		helpers.it("(quit-single-wait) a click after an expired wait starts a new one", function()
			local await = QuitAdmission.single_wait()
			local ports, seen = build()
			await(ports)
			seen.clock = 10
			fire(seen)
			helpers.assert_eq(seen.refused, { "writer_active" }, "the wait expired")
			helpers.assert_eq(await(ports), "waiting")
			helpers.assert_eq(#seen.timers, 1, "a second wait is armed")
		end)

		helpers.it("(quit-single-wait) a Quit admitted at once leaves nothing waiting", function()
			local await = QuitAdmission.single_wait()
			local ports, seen = build()
			seen.writing = false
			helpers.assert_eq(await(ports), "admitted")
			seen.exiting, seen.writing = false, true
			helpers.assert_eq(await(ports), "waiting", "the next click has its own wait")
			helpers.assert_eq(#seen.refused, 0)
		end)
	end)
end
