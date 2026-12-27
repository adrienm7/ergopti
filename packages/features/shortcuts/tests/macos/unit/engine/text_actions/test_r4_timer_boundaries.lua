--- tests/unit/shortcuts/engine/text_actions/test_r4_timer_boundaries.lua

--- ==============================================================================
--- MODULE: Text Timer Boundaries
--- DESCRIPTION:
--- A pause, a completion or a refusal that lands while a text timer is being
--- acquired or observed is honored once: the refused timer is dropped, the
--- finished owner is released and no settlement hook runs a second time.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local PLAIN = World.PLAIN_UTI
local logged = World.logged

--- Makes the next timer half acquired: the native object exists, not committed.
local function reject_next_timer(world)
	world.plan.after = { function(timer) return timer.handle end }
end

--- Runs `before` inside the next timer acquisition, which then succeeds.
local function inside_next_acquisition(before)
	local scheduler = package.loaded["core.events.timer_scheduler"]
	local real = scheduler.after
	scheduler.after = function(delay, callback)
		scheduler.after = real
		before()
		return real(delay, callback)
	end
end

--- Drives a replacement of "abc" to its paste, whose seal, cancel and failsafe
--- stop are all refused: the clipboard restore waits for that failsafe.
--- @return table receipt Set receipt.valid to false to revoke the continuation.
local function stuck_behind_failsafe(world)
	local receipt = { valid = true }
	helpers.assert_true(world.text.replace_copied_selection("abc", "XYZ", nil,
		function() end, function() return receipt.valid end))
	world.complete("complete")
	world.count = world.count + 1
	world.clipboard = { [PLAIN] = "abc" }
	world.fire()
	world.plan.seal = { "false" }
	world.plan.input_cancel = { "false" }
	world.plan.cancel = { "false" }
	world.fire()
	return receipt
end

helpers.describe("text timers: a transaction that ends during an acquisition", function()
	helpers.it("releases the surround whose refused closing timer saw its completion", function()
		World.run(nil, function(world)
			helpers.assert_true(world.text.surround_with_parens())
			world.plan.after = { function() world.complete("complete") end }
			world.terminal(world.batches[1], "dispatched")
			helpers.assert_true(logged(world, "error", "closing timer was refused"))
			helpers.assert_eq(world.text.has_pending_text_action(), false)
		end)
	end)

	helpers.it("keeps the surround until the timer acquired during its completion fires", function()
		World.run(nil, function(world)
			helpers.assert_true(world.text.surround_with_parens())
			inside_next_acquisition(function() world.complete("complete") end)
			world.terminal(world.batches[1], "dispatched")
			helpers.assert_eq(logged(world, "error", "closing timer was refused"), false)
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			helpers.assert_eq(world.text.has_pending_text_action(), false)
		end)
	end)
end)

helpers.describe("text timers: a pause while a restore timer is being observed", function()
	helpers.it("refuses that timer and stops it again", function()
		World.run(nil, function(world)
			helpers.assert_true(world.text.wrap_selection("word", "(", ")"))
			world.fire()
			world.plan.observe = { function()
				helpers.assert_eq(world.text.pause_text_actions(), false)
				return true
			end }
			world.plan.cancel = { "false" }
			local before = world.calls.cancel
			world.complete("complete")
			-- The refused stop of the pause, then the stop of the unadmitted timer
			helpers.assert_eq(world.calls.cancel, before + 2)
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			helpers.assert_eq(world.clipboard, world.initial)
			helpers.assert_eq(world.text.has_pending_text_action(), false)
		end)
	end)
end)

helpers.describe("text timers: one settlement, one hook", function()
	helpers.it("asks for the waiting restore once when a refused stage timer stops", function()
		World.run(nil, function(world)
			stuck_behind_failsafe(world)
			reject_next_timer(world)
			-- The first stop succeeds ("ok" is no refusal), the failsafe stays stuck
			world.plan.cancel = { "ok", "false", "false" }
			local before = world.calls.cancel
			world.complete("complete")
			-- One stop of the refused stage timer, one of the stuck failsafe
			helpers.assert_eq(world.calls.cancel, before + 2)
		end)
	end)
end)

helpers.describe("text timers: a restore that stopped waiting stays so", function()
	helpers.it("arms one transform retry when the refused retry timer stops", function()
		World.run(nil, function(world)
			local receipt = stuck_behind_failsafe(world)
			receipt.valid = false
			reject_next_timer(world)
			world.complete("complete")
			helpers.assert_eq(#world.armed(), 0)
			helpers.assert_eq(#world.deferred, 1)
		end)
	end)

	helpers.it("arms one plain-paste retry when the refused retry timer stops", function()
		World.run(nil, function(world)
			helpers.assert_true(world.text.paste_as_plain_text())
			world.plan.seal = { "false" }
			world.plan.input_cancel = { "false" }
			world.plan.after = { function(timer) return timer.handle end }
			world.plan.cancel = { "false" }
			world.fire()
			reject_next_timer(world)
			world.plan.restore = { "false" }
			world.complete("failed")
			helpers.assert_eq(#world.armed(), 0)
			helpers.assert_eq(#world.deferred, 1)
		end)
	end)
end)
