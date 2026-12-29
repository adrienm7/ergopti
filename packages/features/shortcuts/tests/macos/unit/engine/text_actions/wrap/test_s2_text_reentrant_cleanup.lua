--- tests/unit/shortcuts/engine/text_actions/wrap/test_s2_text_reentrant_cleanup.lua

--- ==============================================================================
--- MODULE: Text Actions Re-entrant Cleanup
--- DESCRIPTION:
--- A pause or a late completion may run inside the logger or the scheduler while
--- a text action is cleaning up: once the clipboard is back no recovery is owed,
--- and a closing parenthesis a newer attempt took over is not retried again.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.shortcuts.engine.text_actions.wrap.r2a_helpers")
local Surround = require("tests.unit.shortcuts.engine.text_actions.wrap.surround_helpers")

local World = H.World





-- ==============================
-- ==============================
-- ======= 1/ Plain paste =======
-- ==============================
-- ==============================

helpers.describe("plain paste: a pause inside the report of a refused restore", function()
	helpers.it("queues no recovery for the clipboard the pause already gave back", function()
		World.run(nil, function(world)
			H.until_restore(world)
			world.plan.restore = { "false" }
			local paused
			world.on_log = function(_, text)
				if paused == nil and text:find("clipboard restore refused", 1, true) then
					paused = world.text.pause_text_actions()
				end
			end
			world.fire()
			helpers.assert_eq(paused, true)
			helpers.assert_eq(#world.deferred, 0)
			H.assert_restored(world)
		end)
	end)
end)

helpers.describe("plain paste: the completion arrives while a retry is being armed", function()
	helpers.it("queues no recovery once that completion gave the clipboard back", function()
		World.run(nil, function(world)
			local held
			world.plan.paste = { "throw" }
			world.plan.input_cancel = { "false" }
			-- The paste timer, the first retry, then a retry the completion overtakes
			world.plan.after = { true, true, function(timer)
				held = timer.handle
				world.complete("cancelled")
				return held
			end }
			helpers.assert_eq(world.text.paste_as_plain_text(), true)
			world.fire()
			world.plan.cancel = { "false" }
			world.fire()
			helpers.assert_eq(world.clipboard, world.initial)
			world.settle(held)
			helpers.assert_eq(#world.deferred, 0)
			H.assert_restored(world)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Surround =======
-- ===========================
-- ===========================

--- Lands the opening, fails the first closing and pauses twice while the retries
--- it arms are being observed: three retry timers end up armed.
local function open_with_three_retries(world)
	Surround.open(world)
	world.fire()
	local scheduler = require("core.events.timer_scheduler")
	local observe = scheduler.onSettled
	local pauses = 0
	scheduler.onSettled = function(handle, observer)
		if pauses < 2 then
			pauses = pauses + 1
			world.text.pause_text_actions()
		end
		return observe(handle, observer)
	end
	world.terminal(world.batches[2], "failed")
	scheduler.onSettled = observe
	helpers.assert_eq(#world.armed(), 3)
end

--- While a refused retry is being reported, one armed retry builds a closing and
--- another overtakes that build, fails, and leaves a half-acquired timer.
--- @return table holder Its `handle` is that half-acquired timer.
local function overtake_during_report(world)
	local holder = {}
	local reported = false
	world.plan.chars = { "false" }
	world.plan.after = { "nil", function(timer)
		holder.handle = timer.handle
		return timer.handle
	end }
	world.on_log = function(_, text)
		if reported or not text:find("closing retry remains pending", 1, true) then return end
		reported = true
		world.plan.cancel = { "false" }
		world.plan.key = { function()
			world.plan.dispatch = { function(batch) world.terminal(batch, "failed") return true end }
			world.fire()
			return true
		end }
		world.fire()
	end
	world.fire()
	return holder
end

helpers.describe("surround: a refused retry reported while closings overlap", function()
	helpers.it("builds nothing when the overtaken half-acquired timer settles", function()
		World.run(nil, function(world)
			open_with_three_retries(world)
			local holder = overtake_during_report(world)
			world.terminal(world.batches[#world.batches], "failed")
			local built = #world.batches
			world.settle(holder.handle)
			helpers.assert_eq(#world.batches, built)
		end)
	end)
end)

helpers.describe("surround: an adapter that answers without a transaction", function()
	helpers.it("reports the acquisition and builds no opening", function()
		World.run(nil, function(world)
			world.plan.begin = { "false" }
			world.plan.retain = { function() return { active = true } end }
			world.plan.on_complete = { function() end }
			helpers.assert_eq(world.text.surround_with_parens(), false)
			H.assert_logged(world, "transaction acquisition failed")
			H.assert_silent(world, "opening build failed")
			helpers.assert_eq(world.text.has_pending_text_action(), false)
		end)
	end)
end)
