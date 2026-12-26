--- tests/unit/shortcuts/test_timed_pause_owner.lua

--- ==============================================================================
--- MODULE: Timed Pause Owner Test (Linux driver)
--- DESCRIPTION:
--- Each daemon boot owns the timed pause: a new boot in the same process takes
--- it over and ends the previous boot's timer, one controller binds only once,
--- and a pause change before the install is ignored.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A daemon pause controller.
local function controller()
	local c = { paused = false }
	function c.is_paused() return c.paused end
	function c.toggle_pause() c.paused = not c.paused end
	return c
end

helpers.describe("timed pause owner (Linux)", function()
	helpers.it("lets a new daemon boot take the timed pause over, once per controller", function()
		local saved = package.loaded["core.events.timer_scheduler"]
		local cancelled = 0
		package.loaded["core.events.timer_scheduler"] = {
			after = function() return {} end,
			cancel = function() cancelled = cancelled + 1; return true end,
		}
		local Owner = require("shortcuts.engine.timed_pause_owner")
		local ok, detail = pcall(function()
			Owner._reset()
			Owner.changed(true)
			local first = controller()
			Owner.install(first)
			helpers.assert_true(not pcall(Owner.install, first), "one controller binds once")
			helpers.assert_true(Owner.start(5), "the timed pause starts")
			helpers.assert_true(first.paused)
			Owner.install(controller())
			helpers.assert_eq(cancelled, 1, "the previous boot's timer ends")
		end)
		Owner._reset()
		package.loaded["core.events.timer_scheduler"] = saved
		if not ok then error(detail, 0) end
	end)
end)
