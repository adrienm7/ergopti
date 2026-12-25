--- tests/unit/core/ui/tooltip_behaviour/hotstring/test_hotstring_released_owners.lua

--- ==============================================================================
--- MODULE: Hotstring Tooltip Released Owners
--- DESCRIPTION:
--- Proves that a timer, a key wait and a tap leave the hotstring tooltip once they
--- are over: none is stopped twice, and a set that a nested preview replaced while
--- it was being started is never taken for the live one.
---
--- WHY:
--- A native object kept after its end is stopped again by every later preview, and
--- a preview published over a half-started set has no key that dismisses it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")

local TIMED = { { text = "a", duration = 1.25 }, { text = "b", duration = 3.25 } }

--- Runs a scenario on a fresh owner.
local function with_owner(callback) World.run(World.HOTSTRING, callback) end

--- Makes the timer service answer timers that never ran.
local function arm_dead_timers(world)
	world.on_timer = function(timer) timer.live = false; return timer end
end

helpers.describe("hotstring tooltip: a timer that is over", function()
	helpers.it("is not stopped again once an endless preview released it", function()
		with_owner(function(owner, world)
			owner.show("text", false, true)
			world.config.settings.timeout_sec = 0
			owner.show("text", false, true)
			helpers.assert_eq(owner.hide(), true)
			helpers.assert_eq(world.timers[1].stops, 1)
		end)
	end)

	helpers.it("is not stopped by the hide it fired", function()
		with_owner(function(owner, world)
			owner.show("text", false, true)
			world.timers[1]:fire()
			helpers.assert_eq({ owner.is_visible(), world.timers[1].stops }, { false, 0 })
		end)
	end)

	helpers.it("is stopped once when it was refused, for one text and for timed rows", function()
		for _, show in ipairs({
			function(owner) return owner.show("text", false, true) end,
			function(owner) return owner.show_stacked(TIMED, true) end,
		}) do
			with_owner(function(owner, world)
				arm_dead_timers(world)
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq({ #world.timers, world.timers[1].stops }, { 1, 1 })
			end)
		end
	end)

	helpers.it("is stopped once when a single text replaces timed rows", function()
		with_owner(function(owner, world)
			owner.show_stacked(TIMED, true)
			owner.show("text", false, true)
			owner.hide()
			helpers.assert_eq(world.timers[1].stops, 1)
		end)
	end)

	helpers.it("is not stopped by the rows it redraws", function()
		with_owner(function(owner, world)
			owner.show_stacked(TIMED, true)
			world.clock = 102
			world.timers[1]:fire()
			helpers.assert_eq({ #world.drawn, world.timers[1].stops, #world.armed() }, { 1, 0, 1 })
		end)
	end)
end)

helpers.describe("hotstring tooltip: a row deadline that was given up", function()
	helpers.it("leaves the rows to the next click when it fires all the same", function()
		with_owner(function(owner, world)
			owner.show_stacked({ { text = "w", duration = 1, on_expire = function() end, lease_token = "w" },
				{ text = "b", duration = 3 } }, true)
			world.clock = 101
			world.answers.hide_stacked = false
			-- The retry can neither be read nor be stopped: it stays owned.
			world.on_timer = function(timer) timer.running = nil; return timer end
			world.timers[1]:fire()
			helpers.assert_eq(#world.logged("warn"), 1)
			world.logged("error")
			world.take()
			world.timers[#world.timers].fn()
			helpers.assert_eq({ world.take(), world.logged("error") }, { {}, {} })
			helpers.assert_eq(owner.has_visible_lease("w"), true)
		end)
	end)
end)

helpers.describe("hotstring tooltip: a key wait that is over", function()
	helpers.it("is cancelled once by the hides that follow", function()
		with_owner(function(owner, world)
			owner.show("text", false, true)
			world.taps[2].fn(World.key(0))
			helpers.assert_eq(#world.scheduled, 1)
			owner.hide()
			owner.hide()
			helpers.assert_eq(world.scheduled[1].cancels, 1)
		end)
	end)
end)

helpers.describe("hotstring tooltip: a watcher set not wholly started", function()
	helpers.it("is refused when a tap that has no start says it is enabled", function()
		for index = 1, 2 do
			with_owner(function(owner, world)
				world.on_tap = function(tap, count)
					if count == index then tap.start, tap.enabled = nil, true end
					return tap
				end
				helpers.assert_eq(owner.show("text", false, true), false)
				helpers.assert_eq({ owner.is_visible(), #world.listening() }, { false, 0 })
			end)
		end
	end)

	helpers.it("is started afresh by a preview drawn in the middle, and the outer one ends", function()
		for _, show in ipairs({
			function(owner) return owner.show("inner", false, true) end,
			function(owner) return owner.show_stacked({ { text = "a", expire_at = 104 } }, true) end,
		}) do
			with_owner(function(owner, world)
				local inner
				world.on_tap = function(tap, count)
					if count == 2 then inner = { show(owner), #world.taps, #world.listening() } end
					return tap
				end
				helpers.assert_eq(owner.show("outer", false, true), false)
				helpers.assert_eq(inner, { true, 4, 2 })
				helpers.assert_eq({ #world.listening(), owner.is_visible(), world.renderer.shown }, { 0, false, {} })
			end)
		end
	end)
end)

return true
