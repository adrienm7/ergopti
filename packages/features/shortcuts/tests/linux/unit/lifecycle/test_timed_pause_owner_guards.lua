--- tests/unit/shortcuts/lifecycle/test_timed_pause_owner_guards.lua

--- ==============================================================================
--- MODULE: What the timed pause owner refuses and forgets (Linux)
--- DESCRIPTION:
--- A start before the install, an install without a pause controller and a
--- second install of one controller are refused at their caller. The log lines
--- carry the module's tag, and a reset ends the timer and forgets the
--- controller.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

--- A fresh, not yet installed owner over a recorded scheduler.
local function with_owner(body)
	local seen = { tags = {}, cancelled = 0, paused = false }
	replace("core.logger.engine.shim", setmetatable({}, { __index = function()
		return function(tag) seen.tags[#seen.tags + 1] = tag end
	end }))
	replace("core.events.timer_scheduler", {
		after = function() return {} end,
		cancel = function() seen.cancelled = seen.cancelled + 1 return true end,
	})
	seen.controller = {
		is_paused = function() return seen.paused end,
		toggle_pause = function() seen.paused = not seen.paused end,
	}
	local previous = package.loaded["shortcuts.engine.timed_pause_owner"]
	package.loaded["shortcuts.engine.timed_pause_owner"] = nil
	local Owner = require("shortcuts.engine.timed_pause_owner")
	local ok, err = pcall(body, Owner, seen)
	Owner._reset()
	package.loaded["shortcuts.engine.timed_pause_owner"] = previous
	put_back()
	if not ok then error(err, 0) end
end

--- Asserts that a call is refused with this message, blamed on the calling line.
--- @param caller function Calls the refused function and records its own line.
--- @param message string
local function refused_at_caller(caller, message)
	local line
	local ok, err = pcall(caller, function() line = debug.getinfo(2, "l").currentline end)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(err):find("test_timed_pause_owner_guards.lua:" .. line .. ": " .. message, 1, true) ~= nil,
		tostring(err))
end

helpers.describe("timed pause owner (Linux): refusals and reset", function()
	helpers.it("(mutation-timed-pause) a start before the install is refused at its caller and says nothing", function()
		with_owner(function(Owner, seen)
			refused_at_caller(function(mark)
				mark() Owner.start(5)
			end, "the timed pause is not installed")
			helpers.assert_eq(seen.tags, {})
		end)
	end)

	helpers.it("(mutation-timed-pause) an install without a controller is refused at its caller", function()
		with_owner(function(Owner)
			refused_at_caller(function(mark)
				mark() Owner.install(nil)
			end, "the timed pause needs the pause controller")
		end)
	end)

	helpers.it("(mutation-timed-pause) a second install of one controller is refused at its caller", function()
		with_owner(function(Owner, seen)
			Owner.install(seen.controller)
			refused_at_caller(function(mark)
				mark() Owner.install(seen.controller)
			end, "the timed pause is already installed for this controller")
		end)
	end)

	helpers.it("(mutation-timed-pause) its log lines carry the timed pause tag", function()
		with_owner(function(Owner, seen)
			Owner.install(seen.controller)
			Owner.start(5)
			helpers.assert_eq(seen.tags, { "timed_pause", "timed_pause" })
		end)
	end)

	helpers.it("(mutation-timed-pause) a reset ends the timer and forgets the controller", function()
		with_owner(function(Owner, seen)
			Owner.install(seen.controller)
			Owner.start(5)
			Owner._reset()
			helpers.assert_eq(seen.cancelled, 1)
			helpers.assert_eq(pcall(Owner.start, 5), false, "nothing is installed any more")
			Owner.install(seen.controller)
			helpers.assert_eq(Owner.start(5), true)
		end)
	end)
end)
