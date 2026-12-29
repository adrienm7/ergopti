--- tests/unit/gestures/engine/engine/test_reading_dispatch.lua

--- ==============================================================================
--- MODULE: Which Slot Answers a Finished Gesture, and When It Is Held Back
--- DESCRIPTION:
--- A diagonal or horizontal swipe whose own slot is empty is answered by its
--- straight or axis slot, a bound slot runs its action once, and a paused,
--- desktop-owned, AI-off or changing binding runs nothing. An incremental
--- slot acts once per step while the fingers move.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local READER = "platform.input.evdev_reader"

--- Runs a case over an enabled manager whose reader delivers `queue`.
--- @param options table World options plus { units, decoder }.
--- @param body function(world, play) `play(events)` pumps the given events.
local function reading(options, body)
	local queue = {}
	options.late = options.late or {}
	options.late[READER] = {
		TOUCHPAD = "touchpad",
		drain = function(callback)
			local count = #queue
			for _, event in ipairs(queue) do callback(event) end
			queue = {}
			return count, "ok"
		end,
		close = function() return true end,
	}
	World.run(options, function(world)
		local decoder = options.decoder or { feed = function(_, event) return event.gesture end }
		world.M._test_begin_reading(decoder, options.units, options.units)
		helpers.assert_true(world.M.enable())
		body(world, function(events)
			queue = events
			return world.M.pump()
		end)
	end)
end

--- Binds each slot of the map to its action.
local function bind(world, bindings)
	for slot, action in pairs(bindings) do helpers.assert_true(world.M.set_action(slot, action), slot) end
end

--- The keys the given gesture pressed.
local function pressed_by(world, fingers, direction, dominant)
	world.pressed = {}
	local ran = world.M.dispatch_gesture({ fingers = fingers, direction = direction, tap = direction == nil,
		dominant = dominant })
	helpers.assert_eq(ran, #world.pressed == 1, "a dispatch answers whether it ran")
	return world.pressed[1]
end

helpers.describe("dispatch: which slot answers", function()
	helpers.it("runs the bound slot exactly once", function()
		reading({}, function(world)
			bind(world, { swipe_3_up = "enter" })
			helpers.assert_eq(pressed_by(world, 3, "up"), world.M.emit_combo_for("enter"))
			helpers.assert_eq(World.count(world, "info", "GESTURE FIRE: slot=swipe_3_up action=enter"), 1)
		end)
	end)

	helpers.it("answers an unbound diagonal with its dominant direction, a bound one with itself", function()
		reading({}, function(world)
			bind(world, { swipe_3_up = "enter", swipe_3_left_down = "tab_next", swipe_3_down = "enter" })
			helpers.assert_eq(pressed_by(world, 3, "right_up", "up"), world.M.emit_combo_for("enter"))
			helpers.assert_eq(pressed_by(world, 3, "left_down", "down"), world.M.emit_combo_for("tab_next"))
			helpers.assert_eq(pressed_by(world, 3, "right_up", nil), nil, "no dominant direction, no answer")
			helpers.assert_eq(pressed_by(world, 3, "right_down", "right"), nil, "the dominant one is empty")
		end)
	end)

	helpers.it("answers a diagonal mostly horizontal with the axis slot of its finger count", function()
		reading({}, function(world)
			bind(world, { swipe_4_horiz = "tab_next" })
			helpers.assert_eq(pressed_by(world, 4, "right_up", "right"), world.M.emit_combo_for("tab_next"))
			helpers.assert_eq(World.count(world, "info", "slot=swipe_4_horiz action=tab_next"), 1)
		end)
	end)

	helpers.it("answers an unbound left or right swipe with the axis slot, never an up one", function()
		reading({}, function(world)
			bind(world, { swipe_3_horiz = "enter", swipe_5_horiz = "tab_next", swipe_3_right = "tab_next" })
			helpers.assert_eq(pressed_by(world, 3, "left"), world.M.emit_combo_for("enter"))
			helpers.assert_eq(pressed_by(world, 3, "right"), world.M.emit_combo_for("tab_next"), "its own slot wins")
			helpers.assert_eq(pressed_by(world, 3, "up"), nil)
			helpers.assert_eq(pressed_by(world, 6, "left"), world.M.emit_combo_for("tab_next"), "six counts as five")
			helpers.assert_eq(pressed_by(world, 4, "left"), nil, "no axis slot bound for four")
		end)
	end)

	helpers.it("answers a tap with its own slot only", function()
		reading({}, function(world)
			bind(world, { tap_3 = "enter", swipe_3_horiz = "tab_next" })
			helpers.assert_eq(pressed_by(world, 3, nil), world.M.emit_combo_for("enter"))
			helpers.assert_eq(pressed_by(world, 4, nil), nil)
		end)
	end)

	helpers.it("has no slot for no finger, or an empty direction", function()
		reading({}, function(world)
			bind(world, { tap_3 = "enter" })
			for _, gesture in ipairs({ { fingers = 0, tap = true }, { fingers = "3", tap = true },
				{ fingers = 3, direction = "", tap = false }, { fingers = 3, direction = 4, tap = false } }) do
				helpers.assert_eq(world.M.dispatch_gesture(gesture), false)
			end
			helpers.assert_eq(World.count(world, "debug", "Gesture with no slot"), 4)
		end)
	end)

	helpers.it("lends the binding's stored value to the action it runs", function()
		local got = {}
		reading({ init = { action_handlers = { open_url = function(...) got[#got + 1] = { ... } end } } },
			function(world)
				helpers.assert_true(world.M.set_action_parameter("swipe_3_up", "open_url", "https://a.example/"))
				bind(world, { swipe_3_up = "open_url" })
				helpers.assert_true(world.M.dispatch_gesture({ fingers = 3, direction = "up" }))
				helpers.assert_eq(got, { { "swipe_3_up", "https://a.example/" } })
			end)
	end)
end)

--- Gesture policy ports: paused state, script-control and AI verdicts.
local function policy(state)
	return {
		init = { is_paused = function() return state.paused end },
		modules = {
			["shortcuts.engine.script_actions"] = {
				runs_while_paused = function(action) return action == "script_reload" end },
			["shortcuts.engine.ai_actions"] = { blocked = function(action) return state.blocked == action end },
		},
	}
end

helpers.describe("dispatch: when it is held back", function()
	helpers.it("holds every gesture but the script controls while paused", function()
		local state, reloads = { paused = false }, 0
		local options = policy(state)
		options.init.action_handlers = { script_reload = function() reloads = reloads + 1 end }
		reading(options, function(world)
			bind(world, { swipe_3_up = "enter", swipe_3_down = "script_reload" })
			state.paused = true
			helpers.assert_eq(pressed_by(world, 3, "up"), nil)
			helpers.assert_eq(World.count(world, "debug", "Gesture swipe_3_up → enter held back: the script is paused."), 1)
			helpers.assert_true(world.M.dispatch_gesture({ fingers = 3, direction = "down" }))
			helpers.assert_eq(reloads, 1)
		end)
	end)

	helpers.it("holds an AI action while the AI is off", function()
		local state = { blocked = "enter" }
		reading(policy(state), function(world)
			bind(world, { swipe_3_up = "enter" })
			helpers.assert_eq(pressed_by(world, 3, "up"), nil)
			helpers.assert_eq(World.count(world, "debug", "held back: the AI is off."), 1)
			state.blocked = nil
			helpers.assert_true(pressed_by(world, 3, "up") ~= nil)
		end)
	end)

	helpers.it("holds the two-finger gestures the desktop reads itself", function()
		reading({}, function(world)
			bind(world, { swipe_2_left = "enter", tap_2 = "enter", swipe_2_up = "enter" })
			helpers.assert_eq(pressed_by(world, 2, "left"), nil)
			helpers.assert_eq(pressed_by(world, 2, nil), nil)
			helpers.assert_eq(World.count(world, "debug", "held back: the desktop uses this gesture."), 2)
		end)
	end)

	helpers.it("refuses a click toggle gesture while its binding is being changed", function()
		reading({}, function(world)
			bind(world, { swipe_3_up = "left_click_toggle", swipe_3_down = "right_click_toggle",
				swipe_3_left = "enter" })
			local finish = world.M.capture_scope_click_retirement()
			helpers.assert_eq(world.M.dispatch_gesture({ fingers = 3, direction = "up" }), false)
			helpers.assert_eq(world.M.dispatch_gesture({ fingers = 3, direction = "down" }), false)
			helpers.assert_true(pressed_by(world, 3, "left") ~= nil, "other actions still run")
			finish(false)
			local owner = {}
			helpers.assert_true(world.M.acquire_parameter_configuration(owner))
			helpers.assert_eq(world.M.dispatch_gesture({ fingers = 3, direction = "up" }), false)
			helpers.assert_eq(world.M.dispatch_gesture({ fingers = 3, direction = "down" }), false)
			helpers.assert_eq(World.count(world, "info", "GESTURE FIRE"), 1)
		end)
	end)
end)

--- A decoder whose every report frame shows the event's live travel.
local function live_decoder()
	local decoder = {}
	function decoder:feed(event)
		self.live_state, self.down = event.live, event.down
		return event.gesture
	end
	function decoder:live() return self.live_state end
	function decoder:touching() return self.down == true end
	return decoder
end

--- One report frame of a touch `mm` millimeters up, at 10 units per mm.
local function up(mm, fields)
	local event = { type = 0, code = 0, down = true, live = { fingers = 3, dx = 0, dy = -mm * 10 } }
	for name, value in pairs(fields or {}) do event[name] = value end
	return event
end

--- A lift that reports the finished swipe.
local function lifted() return { type = 0, code = 0, gesture = { fingers = 3, direction = "up" } } end

helpers.describe("dispatch: incremental swipes through the pump", function()
	--- Runs a case with swipe_3_up stepping every 10 mm.
	local function stepping(units, body)
		reading({ units = units, decoder = live_decoder() }, function(world, play)
			bind(world, { swipe_3_up = "enter" })
			helpers.assert_true(world.M.set_mode("swipe_3_up", "incremental"))
			helpers.assert_true(world.M.set_sensitivity("swipe_3_up", 10))
			body(world, play)
		end)
	end

	helpers.it("acts once per step while moving, and not again at the lift", function()
		stepping(10, function(world, play)
			helpers.assert_eq(play({ up(25) }), 1)
			helpers.assert_eq(#world.pressed, 3)
			play({ lifted() })
			helpers.assert_eq(#world.pressed, 3, "a swipe that stepped is done")
		end)
	end)

	helpers.it("runs the finished swipe once when it never reached a step", function()
		stepping(10, function(world, play)
			play({ up(4), lifted() })
			helpers.assert_eq(#world.pressed, 1)
		end)
	end)

	helpers.it("steps only on a report frame", function()
		stepping(10, function(world, play)
			play({ up(25, { type = 3 }), up(25, { code = 1 }) })
			helpers.assert_eq(#world.pressed, 0)
		end)
	end)

	helpers.it("forgets a touch that ended without a swipe", function()
		stepping(10, function(world, play)
			play({ up(25) })
			-- A finger count in doubt: no travel, but the touch goes on.
			play({ { type = 0, code = 0, down = true } })
			play({ lifted() })
			helpers.assert_eq(#world.pressed, 3, "the stepped swipe is still the same touch")
			play({ up(25) })
			play({ { type = 0, code = 0, down = false } })
			play({ lifted() })
			helpers.assert_eq(#world.pressed, 7, "the next swipe starts over")
		end)
	end)

	helpers.it("stops counting steps the dispatcher refuses", function()
		stepping(10, function(world, play)
			world.M.disable()
			world.M._test_begin_reading(live_decoder(), 10, 10)
			play({ up(25) })
			helpers.assert_eq(#world.pressed, 0)
			helpers.assert_eq(World.count(world, "debug", "GESTURE FIRE"), 0)
		end)
	end)

	helpers.it("fires once, like x1, on a pad with no resolution", function()
		stepping(nil, function(world, play)
			play({ up(25) })
			helpers.assert_eq(#world.pressed, 0)
			play({ lifted() })
			helpers.assert_eq(#world.pressed, 1)
		end)
	end)

	helpers.it("answers the mode and step of the slot the manifest declares until one is chosen", function()
		World.run({}, function(world)
			helpers.assert_eq(world.M.get_mode("swipe_3_up"), world.M.DEFAULT_MODES.swipe_3_up)
			helpers.assert_eq(world.M.get_sensitivity("swipe_3_up"), world.M.DEFAULT_SENSITIVITIES.swipe_3_up)
			helpers.assert_eq(world.M.get_mode("tap_3"), nil)
			helpers.assert_eq(world.M.get_sensitivity("tap_3"), nil)
		end)
	end)
end)
