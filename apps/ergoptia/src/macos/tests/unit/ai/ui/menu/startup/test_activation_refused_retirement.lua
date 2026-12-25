--- tests/unit/ai/ui/menu/startup/test_activation_refused_retirement.lua

--- ==============================================================================
--- MODULE: Activation Retirement Refused By Its Timer
--- DESCRIPTION:
--- A completion or a cancellation whose staged timer refuses to stop retires the
--- activation anyway: a later resume continues nothing and stages nothing, and
--- the old authorization admits no work.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_owner = Fixture.with_owner

--- Stages a resume, then retires the activation while its timer refuses to stop.
--- @param f table Owner fixture.
--- @param retire string "complete" or "cancel".
--- @return table token
local function retired(f, retire)
	local token = f.begin()
	f.pause()
	f.stage()
	f.answers["timer.cancel"] = false
	helpers.assert_eq(f.controller[retire](token), false)
	f.answers["timer.cancel"] = nil
	return token
end

helpers.describe("activation retired under a refused timer stop", function()
	helpers.it("continues nothing at a later resume", function()
		with_owner(nil, function(f)
			retired(f, "complete")
			f.owner.resume()
			helpers.assert_eq(f.resumes, {})
		end)
	end)

	helpers.it("admits no work once a later resume restores its authorization", function()
		with_owner(nil, function(f)
			local token = retired(f, "complete")
			f.owner.resume()
			helpers.assert_eq(f.controller.is_current(token, 1), false)
		end)
	end)

	helpers.it("never continues from a timer whose acquisition was refused", function()
		with_owner(nil, function(f)
			f.begin()
			f.pause()
			local handle
			f.answers["timer.after"] = function(armed)
				handle = armed
				armed.timer = nil
				return armed, false
			end
			f.stage()
			handle.callback()
			helpers.assert_eq(f.resumes, {})
		end)
	end)

	helpers.it("stages nothing for a resume while the gate is still closed", function()
		with_owner(nil, function(f)
			retired(f, "complete")
			f.paused = true
			helpers.assert_eq(f.owner.resume(), false)
			helpers.assert_eq(#f.timers, 1)
		end)
	end)

	helpers.it("admits no work under the authorization of a cancelled activation", function()
		with_owner(nil, function(f)
			local token = f.begin()
			f.pause()
			f.stage()
			f.answers["timer.cancel"] = false
			helpers.assert_eq(f.controller.cancel(), false)
			helpers.assert_eq(f.controller.is_current(token, f.controller.capture(token)), false)
		end)
	end)

	helpers.it("observes a timer again that reported while it was still armed", function()
		with_owner(nil, function(f)
			f.begin()
			f.pause()
			f.stage()
			local observers = {}
			f.answers["timer.onSettled"] = function(handle)
				observers[#observers + 1] = handle
				return true
			end
			local observer
			local scheduler = f.scheduler
			local observe = scheduler.onSettled
			scheduler.onSettled = function(handle, callback)
				observer = callback
				return observe(handle, callback)
			end
			f.timers[1].callback()
			helpers.assert_eq(#observers, 1)
			observer()
			helpers.assert_eq(#observers, 2, "the armed timer is watched again")
			helpers.assert_eq(f.resumes, {})
		end)
	end)
end)
