--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_watchers.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Watchers
--- DESCRIPTION:
--- Proves which native watchers the prediction tooltip owns while it is shown and
--- what every refusal of one of them, at its start or at its stop, leads to.
---
--- WHY:
--- The prediction engine believes a prediction is on screen until the cancel
--- callback says otherwise, so each failure is asked for the cancel as well as for
--- the hidden pixels, and a watcher that would not stop stays owed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Faults = require("tests.support.core.ui.tooltip_native_faults")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local reported = Scenarios.reported
local assert_released = Scenarios.assert_released
local TAG = "tooltip_llm"
local TAPS = 3
local CONTEXTS = 2
local with_shown = Scenarios.with_shown
local with_owner = Scenarios.with_callbacks
local show = Scenarios.show

local LABELS = { "mouse", "modifier", "keyboard" }
local function answering(value) return function() return value end end

local context_faults = {
	{ name = "no Space API", space = true, prepare = function() hs.spaces = nil end },
	{ name = "no Space watcher API", space = true, prepare = function() hs.spaces = {} end },
	{ name = "a Space API that makes nothing", space = true, prepare = function() hs.spaces = { watcher = {} } end },
	{ name = "a Space watcher that cannot be made", space = true, prepare = function()
		hs.spaces = { watcher = { new = function() error("no watcher") end } } end },
	{ name = "no Space watcher", space = true, prepare = function() hs.spaces = { watcher = { new = answering(nil) } } end },
	{ name = "no focused window", detail = "focused window is unavailable", prepare = function(world) world.window = nil end },
	{ name = "no window API", prepare = function() hs.window = nil end },
	{ name = "no focused-window API", prepare = function() hs.window = {} end },
	{ name = "a focused window that raises", detail = "dead",
		prepare = function() hs.window = { focusedWindow = function() error("dead", 0) end } end },
	{ name = "a window that cannot be watched", detail = "focused window is unavailable", prepare = function(world) world.window = { newWatcher = 3 } end },
	{ name = "a window watcher that cannot be made", prepare = function(world)
		world.window = { newWatcher = function() error("no watcher") end } end },
	{ name = "no window watcher", prepare = function(world) world.window = { newWatcher = answering(nil) } end },
}

for index, kind in ipairs({ "Space", "window" }) do
	for name, fault in pairs({
		["without a start"] = function(watcher) watcher.start = nil end,
		["whose start raises"] = function(watcher) watcher.start = function(self) error(self) end end,
		["whose start answers nothing"] = function(watcher) watcher.start = answering(nil) end,
		["whose start answers true"] = function(watcher) watcher.start = answering(true) end,
	}) do
		context_faults[#context_faults + 1] = { name = "a " .. kind .. " watcher " .. name, started = true,
			prepare = function(world)
				world.on_context = function(watcher, count) if count == index then fault(watcher) end; return watcher end
			end }
	end
end

--- Makes a context watcher's start end the tooltip before the native part runs.
local function end_on_start(world, index, action)
	world.on_context = function(watcher, count)
		if count ~= index then return watcher end
		local start = watcher.start
		watcher.start = function(self, ...) action(); return start(self, ...) end
		return watcher
	end
end

local stop_faults = {
	{ name = "a tap that raises on stop", detail = 1, break_it = function(world) world.taps[2].stop = function() error("stop") end end },
	{ name = "a tap without a stop", detail = 0, break_it = function(world) world.taps[2].stop = nil end },
	{ name = "a tap that stays enabled", break_it = function(world) world.taps[2].stop = function() end end },
	{ name = "a tap of unknown state", break_it = function(world) world.taps[2].isEnabled = function() error("status") end end },
	{ name = "a tap whose state is no boolean", break_it = function(world) world.taps[2].isEnabled = answering(0) end },
	{ name = "a Space watcher that raises on stop", context = "active-Space",
		detail = 2, break_it = function(world) world.contexts[1].stop = function(self) error(self) end end },
	{ name = "a Space watcher without a stop", context = "active-Space", detail = 1, break_it = function(world) world.contexts[1].stop = nil end },
	{ name = "a window watcher whose stop answers nothing", context = "focused-window",
		break_it = function(world) world.contexts[2].stop = answering(nil) end },
	{ name = "a window watcher whose stop answers true", context = "focused-window",
		break_it = function(world) world.contexts[2].stop = answering(true) end },
	{ name = "a timer that stays running", timer = true, state = "timer remained running", break_it = function(world) world.timers[1].stop = function() end end },
	{ name = "a timer of unknown state", timer = true, state = "running status is unavailable", break_it = function(world) world.timers[1].running = nil end },
	{ name = "a timer whose state is no boolean", timer = true, state = "timer remained running",
		break_it = function(world) world.timers[1].running = answering(0) end },
	{ name = "a timer whose state is a number", timer = true, state = "running status is unavailable",
		break_it = function(world) world.timers[1].running = 0 end },
	{ name = "a timer without a stop", timer = true, detail = 1, break_it = function(world) world.timers[1].stop = nil end },
}

helpers.describe("prediction tooltip lifecycle: its watchers", function()
	helpers.it("owns three taps, a Space watcher, a window watcher and the idle deadline", function()
		with_owner(function(owner, world)
			helpers.assert_eq(show(owner), true)
			helpers.assert_eq({ #world.taps, #world.listening(), #world.contexts }, { TAPS, TAPS, CONTEXTS })
			helpers.assert_eq({ world.contexts[1].kind, world.contexts[1].started, world.contexts[1].argument_count }, { "space", 1, 0 })
			helpers.assert_eq({ world.contexts[2].kind, world.contexts[2].started, world.contexts[2].events },
				{ "window", 1, { "destroyed" } })
			helpers.assert_eq({ #world.armed(), world.armed()[1].delay }, { 1, 8 })
			helpers.assert_eq(world.logs[1][1], 8, "the armed deadline is written")
			helpers.assert_eq(owner.is_visible(), true)
		end)
	end)

	helpers.it("names the closed-window event itself when the native constant is missing", function()
		for _, uielement in ipairs({ false, {}, { watcher = {} } }) do
			with_owner(function(owner, world)
				hs.uielement = uielement or nil
				helpers.assert_eq(show(owner), true)
				helpers.assert_eq(world.contexts[2].events, { "AXUIElementDestroyed" })
			end)
		end
	end)

	helpers.it("keeps them and renews only the deadline for the next frame", function()
		with_shown(function(owner, world)
			helpers.assert_eq(show(owner), true)
			helpers.assert_eq({ #world.taps, #world.contexts, #world.timers, #world.armed() }, { TAPS, CONTEXTS, 2, 1 })
		end)
	end)

	helpers.it("rebuilds all of them when one tap was lost", function()
		for index = 1, TAPS do
			for _, lose in ipairs({
				function(tap) tap.enabled = false end,
				function(tap) tap.isEnabled = function(self) return self.stops == 0 and 1 or false end end,
				function(tap) tap.isEnabled = function(self) if self.stops == 0 then error("dead tap") end; return false end end,
			}) do
				with_shown(function(owner, world)
					lose(world.taps[index])
					helpers.assert_eq(show(owner), true)
					helpers.assert_eq({ #world.taps, #world.contexts }, { 2 * TAPS, 2 * CONTEXTS })
					for old = 1, TAPS do helpers.assert_eq(world.taps[old].stops, 1) end
					for old = 1, CONTEXTS do helpers.assert_eq(world.contexts[old].stopped, 1) end
				end)
			end
		end
	end)

	helpers.it("shows nothing over a set that can no longer be verified or stopped", function()
		with_shown(function(owner, world)
			world.taps[2].isEnabled = nil
			helpers.assert_eq({ show(owner), owner.is_visible() }, { false, false })
		end)
		with_shown(function(owner, world)
			for _, tap in ipairs(world.taps) do tap.stop = function() end end
			for _, watcher in ipairs(world.contexts) do watcher.stop = function() end end
			helpers.assert_eq(owner.hide(), false)
			helpers.assert_eq({ show(owner), owner.is_visible() }, { false, false }, "an owed set is not a live one")
		end)
	end)
end)

helpers.describe("prediction tooltip lifecycle: its watchers (2)", function()
	for _, case in ipairs(Faults.TAP_START) do
		helpers.it("shows nothing when a tap " .. case.name, function()
			for index = 1, TAPS do
				with_owner(function(owner, world)
					world.on_tap = function(tap, count) if count == index then return case.fault(tap) end; return tap end
					helpers.assert_eq(show(owner), false)
					helpers.assert_eq(world.take(), { "render", "cancel", "hide" })
					helpers.assert_eq(reported(world, "watcher activation failure"), true)
					local errors = world.logged("error")
					helpers.assert_eq(#errors, 1)
					helpers.assert_eq({ table.unpack(errors[1], 1, errors[1].n) },
						case.unnamed and { case.detail } or { LABELS[index], case.detail })
					helpers.assert_eq(owner.is_visible(), false)
					assert_released(world)
				end)
			end
		end)
	end

	helpers.it("shows nothing when a tap cannot tell whether it is enabled, and owes it", function()
		with_owner(function(owner, world)
			world.on_tap = function(tap, count) if count == 1 then tap.isEnabled = nil end; return tap end
			helpers.assert_eq(show(owner), false)
			local report = world.logged("error")[1]
			helpers.assert_eq({ report.n, report[1] }, { 1, "mouse" })
			helpers.assert_eq(world.taps[1].stops, 2, "it is stopped, then stopped again as an owed one")
			helpers.assert_eq(owner.hide(), false)
			world.taps[1].isEnabled = function(self) return self.enabled end
			helpers.assert_eq(owner.hide(), true)
		end)
	end)

	for _, case in ipairs(context_faults) do
		helpers.it("shows nothing over " .. case.name, function()
			with_owner(function(owner, world)
				case.prepare(world)
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq(world.take(), { "render", "cancel", "hide" })
				local errors = world.logged("error")
				helpers.assert_eq(#errors, 1)
				if case.detail then helpers.assert_eq(errors[1][1], case.detail) end
				helpers.assert_eq({ #world.listening(), #world.armed(), owner.is_visible() }, { 0, 0, false })
				if not case.started then helpers.assert_eq(#world.contexts, 1, "the other context watcher is tried all the same") end
			end)
		end)
	end

	helpers.it("gives back a context watcher whose start ended or replaced the tooltip", function()
		for index = 1, CONTEXTS do
			for _, replaced in ipairs({ false, true }) do
				with_owner(function(owner, world)
					end_on_start(world, index, function() owner.hide(); if replaced then show(owner) end end)
					show(owner)
					helpers.assert_eq(world.contexts[index].running, false, "nobody else could stop it any more")
					helpers.assert_eq(world.logged("error"), {})
				end)
			end
		end
	end)
end)

helpers.describe("prediction tooltip lifecycle: its watchers (3)", function()
	helpers.it("reports a stale context watcher it could not give back", function()
		for _, stop in ipairs({ function(self) error(self) end, function() return true end }) do
			for index, label in ipairs({ "active-Space", "focused-window" }) do
				with_owner(function(owner, world)
					end_on_start(world, index, function()
						owner.hide()
						world.contexts[index].stop = stop
					end)
					helpers.assert_eq(show(owner), false)
					local errors = world.logged("error")
					helpers.assert_eq({ #errors, errors[1][1] }, { 1, label })
				end)
			end
		end
	end)

	for _, case in ipairs(stop_faults) do
		helpers.it("hides the pixels, owes " .. case.name .. ", and shows nothing beside it", function()
			with_shown(function(owner, world)
				local objects = { world.taps[2], world.contexts[1], world.contexts[2], world.timers[1] }
				local natives = {}
				for index, object in ipairs(objects) do
					natives[index] = { stop = object.stop, isEnabled = object.isEnabled, running = object.running }
				end
				case.break_it(world)
				helpers.assert_eq(owner.hide(), false)
				helpers.assert_eq({ owner.is_visible(), world.renderer.shown.standard }, { false, nil })
				local errors = world.logged("error")
				helpers.assert_eq({ #errors, errors[1].tag }, { 1, TAG })
				if case.context then helpers.assert_eq(errors[1][1], case.context) end
				if case.detail then helpers.assert_eq(errors[1].n, case.detail) end
				if case.state then helpers.assert_eq(Faults.reason(errors[1][2]), case.state) end
				if case.timer then helpers.assert_eq(errors[1][1], "tooltip idle timer") end
				world.take()
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq(world.take(), { "render", "cancel", "hide" })
				helpers.assert_eq(reported(world, "watcher cleanup failure"), true)
				helpers.assert_eq({ #world.taps, #world.contexts, #world.timers }, { TAPS, CONTEXTS, 1 })
				for index, object in ipairs(objects) do
					for name, native in pairs(natives[index]) do object[name] = native end
				end
				helpers.assert_eq(owner.hide(), true, "a retry settles the owed object alone")
				helpers.assert_eq(world.taps[1].stops, 1)
				helpers.assert_eq(show(owner), true)
			end)
		end)
	end

	helpers.it("reports a timer's stop that raised and then its state", function()
		with_shown(function(owner, world)
			world.timers[1].stop = function() error("stop refused", 0) end
			helpers.assert_eq(owner.hide(), false)
			local errors = world.logged("error")
			helpers.assert_eq({ #errors, errors[1][2] }, { 2, "stop refused" })
		end)
	end)
end)

helpers.describe("prediction tooltip lifecycle: its watchers (4)", function()
	helpers.it("only hides, without a cancel, when a watcher fails after the epoch", function()
		for _, failure in ipairs({
			function(world) world.on_tap = function() return nil end end,
			function(world) world.on_timer = function() return nil end end,
		}) do
			with_owner(function(owner, world)
				failure(world)
				local open = true
				owner.set_runtime_guard(function() return open end)
				world.hooks.render = nil
				local on_shown = world.renderer.render
				world.renderer.render = function(...) open = false; return on_shown(...) end
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq(world.take(), { "render", "hide" })
			end)
		end
		for _, break_it in ipairs({
			function(world) world.taps[1].stop = function() end; world.taps[2].enabled = false end,
			function(world) world.timers[1].stop = function() end end,
		}) do
			with_shown(function(owner, world)
				break_it(world)
				local open = true
				owner.set_runtime_guard(function() return open end)
				local on_shown = world.renderer.render
				world.renderer.render = function(...) open = false; return on_shown(...) end
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq(world.take(), { "render", "hide" })
			end)
		end
	end)
end)

return true
