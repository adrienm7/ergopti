--- tests/unit/gestures/engine/actions/test_click_hold_zero_clock.lua

--- ==============================================================================
--- MODULE: A Held Button Is Released Whatever the Clock Reads
--- DESCRIPTION:
--- The monotonic clock's origin is arbitrary: only differences between two
--- readings mean anything. A held button's release must not wait for the clock
--- to pass some absolute value, such as on its first reading of zero.
--- ==============================================================================

local helpers = require("tests.helpers")

local PROCESS = "core.process.adapters.owned_process"
local CLOCK = "core.logger.engine.monotonic"

helpers.describe("click hold: the clock's origin", function()
	helpers.it("sends the mouseup on a clock still reading zero", function()
		local starts = {}
		local process = { start = function(_, args, _, completed)
			local child = { started = true, settled = false, completed = completed }
			function child.is_settled(self) return self.settled end
			function child.cancel() end
			starts[#starts + 1] = { command = args[1] .. " " .. args[2], child = child }
			return child
		end }
		local names = { PROCESS, CLOCK, "gestures.engine.click_hold" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		package.loaded[PROCESS] = process
		package.loaded[CLOCK] = { now_ms = function() return 0 end }
		local ok, err = pcall(function()
			local owner = helpers.load_module("gestures.engine.click_hold").new(function() return true end)
			helpers.assert_eq(owner.toggle("1", "tap_3"), true)
			starts[1].child.result, starts[1].child.settled = { ok = true, exit_code = 0 }, true
			starts[1].child.completed(starts[1].child.result)
			helpers.assert_eq(#starts, 1, "the end of the press releases nothing by itself")
			owner.pump()
			owner.toggle("1", "tap_3")
			helpers.assert_eq(#starts, 2, "the release is started at once")
			helpers.assert_eq(starts[2].command, "mouseup 1")
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end)
end)
