--- tests/unit/shortcuts/lifecycle/test_timed_pause_owner_reports.lua

--- ==============================================================================
--- MODULE: What the timed pause says and ends (Linux)
--- DESCRIPTION:
--- A timed pause reports its start and its resume, a refused duration says so
--- and pauses nothing, and a resume by hand ends the timer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

--- A fresh owner installed over a recorded daemon.
local function with_owner(body)
	local seen = { logs = {}, timers = {}, cancelled = 0, paused = false }
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(_, message, ...) seen.logs[#seen.logs + 1] = level .. ": " .. string.format(message, ...) end
	end }))
	replace("core.events.timer_scheduler", {
		after = function(seconds, fn) seen.timers[#seen.timers + 1] = { seconds = seconds, fn = fn } return {} end,
		cancel = function() seen.cancelled = seen.cancelled + 1 return true end,
	})
	local previous = package.loaded["shortcuts.engine.timed_pause_owner"]
	package.loaded["shortcuts.engine.timed_pause_owner"] = nil
	local Owner = require("shortcuts.engine.timed_pause_owner")
	local ok, err = pcall(function()
		Owner.install({
			is_paused = function() return seen.paused end,
			toggle_pause = function() seen.paused = not seen.paused end,
		})
		body(Owner, seen)
	end)
	Owner._reset()
	package.loaded["shortcuts.engine.timed_pause_owner"] = previous
	put_back()
	if not ok then error(err, 0) end
end

helpers.describe("timed pause owner (Linux): what it says", function()
	helpers.it("(mutation-timed-pause) reports the pause and the resume it did", function()
		with_owner(function(Owner, seen)
			helpers.assert_eq(Owner.start(15), true)
			helpers.assert_eq(seen.logs, { "start: Pausing for 15 min…", "success: Paused for 15 min." })
			helpers.assert_eq(seen.timers[1].seconds, 900)
			Owner.changed(true)
			seen.timers[1].fn()
			helpers.assert_eq(seen.paused, false)
			helpers.assert_eq(seen.logs[3], "success: Timed pause of 15 min over: resumed.")
		end)
	end)

	helpers.it("(mutation-timed-pause) a refused duration warns and pauses nothing", function()
		with_owner(function(Owner, seen)
			helpers.assert_eq(Owner.start(0), false)
			helpers.assert_eq(seen.paused, false)
			helpers.assert_eq(seen.logs, { "start: Pausing for 0 min…", "warn: The timed pause of 0 min was refused." })
		end)
	end)

	helpers.it("(mutation-timed-pause) a resume by hand ends the running timer", function()
		with_owner(function(Owner, seen)
			Owner.start(15)
			Owner.changed(true)
			helpers.assert_eq(seen.cancelled, 0)
			seen.paused = false
			Owner.changed(false)
			helpers.assert_eq(seen.cancelled, 1)
		end)
	end)
end)
