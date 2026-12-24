--- tests/unit/core/ui/tooltip_behaviour/hotstring/test_hotstring_watchers.lua

--- ==============================================================================
--- MODULE: Hotstring Tooltip Watchers
--- DESCRIPTION:
--- Proves which event taps and idle deadline the hotstring tooltip owns, and what
--- every way one of them can refuse to start or to stop leads to.
---
--- WHY:
--- A tap left enabled after its tooltip slows every later key; a deadline that was
--- not armed leaves a preview on screen for ever. Each refusal must end in the same
--- place: no pixels, no tap, and a report.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")
local Faults = require("tests.support.core.ui.tooltip_native_faults")

local TAG = "tooltip_hotstring"
local TYPES = World.TYPES
local MOUSE = 1
local KEYBOARD = 2

--- Runs a scenario on a fresh owner.
local function with_owner(callback) World.run(World.HOTSTRING, callback) end

--- Runs a scenario on a shown preview, with nothing recorded yet.
local function with_shown(callback)
	with_owner(function(owner, world)
		helpers.assert_eq(owner.show("text", false, true), true)
		world.take()
		callback(owner, world)
	end)
end

local stop_faults = {
	{ name = "raises on stop", break_it = function(tap) tap.stop = function() error("stop") end end, errors = 1 },
	{ name = "has no stop", break_it = function(tap) tap.stop = nil end, errors = 1 },
	{ name = "stays enabled", break_it = function(tap) tap.stop = function() end end, errors = 1 },
	{ name = "answers no boolean", break_it = function(tap) tap.isEnabled = function() return 0 end end, errors = 1 },
	{ name = "raises on its status", break_it = function(tap) tap.isEnabled = function() error("status") end end, errors = 1 },
}

helpers.describe("hotstring tooltip: its watchers", function()
	helpers.it("listens to clicks, scrolls and keys, and arms the idle deadline", function()
		with_shown(function(owner, world)
			helpers.assert_eq(#world.taps, 2)
			helpers.assert_eq(world.taps[MOUSE].types, { TYPES.leftMouseDown, TYPES.rightMouseDown, TYPES.scrollWheel })
			helpers.assert_eq(world.taps[KEYBOARD].types, { TYPES.keyDown })
			helpers.assert_eq(#world.listening(), 2)
			helpers.assert_eq(#world.armed(), 1)
			helpers.assert_eq(world.armed()[1].delay, 6)
			helpers.assert_eq(owner.is_visible(), true)
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("keeps its taps and renews only the deadline for the next preview", function()
		with_shown(function(owner, world)
			world.config.settings.timeout_sec = 3
			helpers.assert_eq(owner.show("next", false, true), true)
			helpers.assert_eq({ #world.taps, world.taps[1].starts, world.taps[1].stops }, { 2, 1, 0 })
			helpers.assert_eq({ #world.timers, #world.armed(), world.armed()[1].delay }, { 2, 1, 3 })
		end)
	end)

	helpers.it("arms no deadline for an endless preview", function()
		with_owner(function(owner, world)
			world.config.settings.timeout_sec = 0
			helpers.assert_eq(owner.show("text", false, true), true)
			helpers.assert_eq({ #world.timers, #world.listening() }, { 0, 2 })
			world.config.settings.timeout_sec = 0.5
			owner.show("text", false, true)
			helpers.assert_eq({ #world.timers, world.timers[1].delay }, { 1, 0.5 })
		end)
	end)

	helpers.it("rebuilds both taps when one of them is no longer enabled", function()
		local losses = {
			function(tap) tap.enabled = false end,
			function(tap) tap.isEnabled = function(self) if self.stops == 0 then error("dead tap") end; return self.enabled end end,
			function(tap) tap.isEnabled = function(self) return self.stops == 0 and 1 or false end end,
		}
		for _, lose in ipairs(losses) do
			for _, index in ipairs({ MOUSE, KEYBOARD }) do
				with_shown(function(owner, world)
					lose(world.taps[index])
					helpers.assert_eq(owner.show("next", false, true), true)
					helpers.assert_eq(#world.taps, 4)
					helpers.assert_eq({ world.taps[1].stops, world.taps[2].stops }, { 1, 1 })
					helpers.assert_eq({ world.taps[3].enabled, world.taps[4].enabled }, { true, true })
					helpers.assert_eq(#world.armed(), 1)
				end)
			end
		end
	end)
end)

helpers.describe("hotstring tooltip: its watchers (2)", function()
	for _, case in ipairs(Faults.TAP_START) do
		for index, label in ipairs({ "mouse", "keyboard" }) do
			helpers.it("shows nothing when the " .. label .. " tap " .. case.name, function()
				with_owner(function(owner, world)
					world.on_tap = function(tap, count) if count == index then return case.fault(tap) end; return tap end
					helpers.assert_eq(owner.show("text", false, true), false)
					helpers.assert_eq(owner.is_visible(), false)
					helpers.assert_eq(world.renderer.shown, {})
					helpers.assert_eq({ #world.listening(), #world.armed() }, { 0, 0 })
					local errors = world.logged("error")
					helpers.assert_eq(#errors, 1)
					helpers.assert_eq(errors[1].tag, TAG)
					local report = { table.unpack(errors[1], 1, errors[1].n) }
					helpers.assert_eq(report, case.unnamed and { case.detail } or { label, case.detail })
					for tap_index, tap in ipairs(world.taps) do
						local kept = tap_index ~= index or case.made ~= false
						helpers.assert_eq(tap.stops, kept and 1 or 0)
					end
					-- Nothing is owed: the next preview starts from two fresh taps.
					world.on_tap = nil
					helpers.assert_eq(owner.show("text", false, true), true)
					helpers.assert_eq(#world.listening(), 2)
				end)
			end)
		end
	end

	helpers.it("shows nothing when a started tap cannot tell whether it is enabled", function()
		with_owner(function(owner, world)
			world.on_tap = function(tap, count) if count == 1 then tap.isEnabled = nil end; return tap end
			helpers.assert_eq(owner.show("text", false, true), false)
			helpers.assert_eq(world.renderer.shown, {})
			local report = world.logged("error")[1]
			helpers.assert_eq({ report.n, report[1] }, { 1, "mouse" })
			helpers.assert_eq(owner.hide(), false, "a tap of unknown state is still owed")
			helpers.assert_eq(world.taps[1].stops >= 2, true)
			world.taps[1].isEnabled = function(self) return self.enabled end
			helpers.assert_eq(owner.hide(), true)
		end)
	end)

	helpers.it("shows nothing over a set that can no longer be verified or stopped", function()
		for _, break_it in ipairs({
			function(world) world.taps[KEYBOARD].isEnabled = nil end,
			function(world) world.taps[MOUSE].enabled = false; world.taps[KEYBOARD].stop = function() end end,
		}) do
			with_shown(function(owner, world)
				break_it(world)
				helpers.assert_eq(owner.show("next", false, true), false)
				helpers.assert_eq({ world.renderer.shown, owner.is_visible(), #world.taps }, { {}, false, 2 })
			end)
		end
	end)

	helpers.it("does not take a set it failed to stop for a live one", function()
		with_shown(function(owner, world)
			for _, tap in ipairs(world.taps) do tap.stop = function() end end
			helpers.assert_eq(owner.hide(), false)
			helpers.assert_eq(owner.show("next", false, true), false)
			helpers.assert_eq(world.renderer.shown, {})
		end)
	end)
end)

helpers.describe("hotstring tooltip: its watchers (3)", function()
	helpers.it("hides what it drew when the activation itself crashes", function()
		for _, draw in ipairs({
			function(owner) return owner.show("text", false, true) end,
			function(owner) return owner.show_stacked({ { text = "a" } }, true) end,
			function(owner) return owner.show_stacked({ { text = "a", duration = 1 }, { text = "b", duration = 2 } }, true) end,
		}) do
			with_owner(function(owner, world)
				hs.eventtap.event = nil
				helpers.assert_eq(draw(owner), false)
				helpers.assert_eq({ world.renderer.shown, owner.is_visible(), #world.armed() }, { {}, false, 0 })
				helpers.assert_eq(#world.logged("error"), 1)
			end)
		end
	end)

	for _, case in ipairs(stop_faults) do
		helpers.it("owes a tap that " .. case.name .. " and retries it alone", function()
			with_shown(function(owner, world)
				local tap = world.taps[KEYBOARD]
				local stop, is_enabled = tap.stop, tap.isEnabled
				case.break_it(tap)
				helpers.assert_eq(owner.hide(), false)
				local errors = world.logged("error")
				helpers.assert_eq(#errors, case.errors)
				helpers.assert_eq(errors[1].n, case.name == "raises on stop" and 1 or 0)
				helpers.assert_eq(world.renderer.shown, {})
				helpers.assert_eq(owner.is_visible(), false, "visibility follows the pixels, not the owed tap")
				helpers.assert_eq(#world.armed(), 0)
				world.take()
				helpers.assert_eq(owner.show("next", false, true), false, "no second tap beside an owed one")
				helpers.assert_eq(#world.taps, 2)
				tap.stop, tap.isEnabled = stop, is_enabled
				helpers.assert_eq(owner.hide(), true)
				helpers.assert_eq({ tap.enabled, world.taps[MOUSE].stops }, { false, 1 })
			end)
		end)
	end
end)

helpers.describe("hotstring tooltip: its idle deadline", function()
	helpers.it("hides the preview once", function()
		with_shown(function(owner, world)
			world.timers[1]:fire()
			helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
			helpers.assert_eq({ owner.is_visible(), #world.listening() }, { false, 0 })
			world.timers[1].fn()
			helpers.assert_eq(world.take(), {}, "a deadline that ended is not delivered twice")
		end)
	end)

	helpers.it("ignores the callback of a deadline it replaced", function()
		with_shown(function(owner, world)
			owner.show("next", false, true)
			world.take()
			world.timers[1].fn()
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(#world.armed(), 1)
			world.timers[2]:fire()
			helpers.assert_eq(owner.is_visible(), false)
		end)
	end)

	helpers.it("ignores a deadline of an older tooltip", function()
		with_shown(function(owner, world)
			world.answers.render = false
			local stop = world.timers[1].stop
			world.timers[1].stop = function() end
			helpers.assert_eq(owner.hide(), false)
			world.take()
			world.timers[1]:fire()
			helpers.assert_eq(world.take(), {})
			world.timers[1].stop = stop
			helpers.assert_eq(owner.hide(), true, "the delivered deadline is owed no more")
		end)
	end)

	helpers.it("ignores a callback delivered before its timer was answered", function()
		with_owner(function(owner, world)
			world.on_timer = function(timer) timer.fn(); return timer end
			for _ = 1, 2 do
				helpers.assert_eq(owner.show("text", false, true), true)
				helpers.assert_eq(owner.is_visible(), true)
				helpers.assert_eq(world.take(), { "hide_stacked", "render" })
			end
		end)
	end)

	helpers.it("does not hide the preview being drawn when the old deadline passes meanwhile", function()
		with_shown(function(owner, world)
			-- The callback runs before the new watchers are armed.
			local render = world.renderer.render
			world.renderer.render = function(content, state, on_shown)
				world.timers[1]:fire()
				return render(content, state, on_shown)
			end
			helpers.assert_eq(owner.show("next", false, true), true)
			helpers.assert_eq(world.take(), { "hide_stacked", "render" })
		end)
	end)
end)

helpers.describe("hotstring tooltip: its idle deadline (2)", function()
	helpers.it("is stopped once, and shows nothing new while it cannot be", function()
		with_shown(function(owner, world)
			owner.hide()
			owner.hide()
			helpers.assert_eq(world.timers[1].stops, 1)
		end)
		with_shown(function(owner, world)
			world.timers[1].stop = function() end
			helpers.assert_eq(owner.show("next", false, true), false)
			helpers.assert_eq({ world.renderer.shown, #world.timers }, { {}, 1 })
			helpers.assert_eq(world.logged("error")[1][1], "tooltip idle timer")
		end)
	end)

	for _, case in ipairs(Faults.TIMER_ARM) do
		helpers.it("shows nothing when the timer service " .. case.name, function()
			for _, already_shown in ipairs({ false, true }) do
				with_owner(function(owner, world)
					if already_shown then owner.show("first", false, true) end
					world.on_timer = case.fault
					helpers.assert_eq(owner.show("text", false, true), false)
					helpers.assert_eq(owner.is_visible(), false)
					helpers.assert_eq(world.renderer.shown, {})
					helpers.assert_eq(#world.listening(), 0)
					local errors = world.logged("error")
					helpers.assert_eq(Faults.reason(errors[1][1]), case.detail)
					if case.owed then helpers.assert_eq(errors[2][1], "invalid tooltip idle timer") end
					helpers.assert_eq(#errors >= 3, case.owed == true)
					world.on_timer = nil
					helpers.assert_eq(owner.hide(), not case.owed, "only a timer proven stopped is let go")
				end)
			end
		end)
	end

	helpers.it("reads a timer whose running state is a plain field", function()
		with_owner(function(owner, world)
			world.on_timer = function(timer)
				timer.running = true
				timer.stop = function(self) self.running = false end
				return timer
			end
			helpers.assert_eq(owner.show("text", false, true), true)
			helpers.assert_eq(owner.hide(), true)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("owes a timer whose stop fails, and reports why", function()
		for _, case in ipairs({
			{ function(timer) timer.stop = function() error("stop refused", 0) end end, 2, "stop refused" },
			{ function(timer) timer.stop = function() end end, 1, "timer remained running" },
			{ function(timer) timer.stop = nil end, 1 },
			{ function(timer) timer.running = function() error("status refused", 0) end end, 1, "status refused" },
			{ function(timer) timer.running = function() return 0 end end, 1, "timer remained running" },
			{ function(timer) timer.running = 0 end, 1, "running status is unavailable" },
		}) do
			with_shown(function(owner, world)
				case[1](world.timers[1])
				helpers.assert_eq(owner.hide(), false)
				local errors = world.logged("error")
				helpers.assert_eq(#errors, case[2])
				helpers.assert_eq(errors[1][1], "tooltip idle timer")
				helpers.assert_eq(errors[1][2] and Faults.reason(errors[1][2]), case[3])
				helpers.assert_eq(world.renderer.shown, {})
				helpers.assert_eq(owner.show("next", false, true), false)
			end)
		end
	end)
end)

return true
