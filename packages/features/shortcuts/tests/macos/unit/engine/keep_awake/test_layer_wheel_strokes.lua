--- tests/unit/shortcuts/engine/keep_awake/test_layer_wheel_strokes.lua

--- ==============================================================================
--- MODULE: Layer Wheel Tests (macOS)
--- DESCRIPTION:
--- A turn of the wheel while the navigation layer is held: consumed only when the
--- layer binds that direction, run once per notch after the tap returned, and
--- answered false when a key could not be sent.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

local LISTENER = "shortcuts.layer_wheel"

local function media()
	return { code = "WheelUp", strokes = { { system = "SOUND_UP" } } }
end

local function keys()
	return { code = "WheelDown", strokes = { { mods = { "cmd" }, keycode = 12 }, { mods = {}, keycode = 13 } } }
end

--- Binds the wheel; returns the owner and the directions the layer was asked for.
local function bind(desk, slot, admission)
	local asked = {}
	local owner = desk.system.bind_layer_wheel(admission, function(axis, direction)
		asked[#asked + 1] = axis .. " " .. direction
		return slot
	end)
	return owner, asked
end

local function layer(desk, signal)
	desk.listeners[LISTENER](signal)
end

local function turn(desk, dy, dx, extra)
	local fields = { type = desk.types.scrollWheel, properties = { axis1 = dy, axis2 = dx } }
	for key, value in pairs(extra or {}) do fields[key] = value end
	return desk.taps[1].callback(desk:event(fields))
end

helpers.describe("layer wheel", function()
	helpers.it("requires the slot lookup", function()
		Desk.with({}, function(desk)
			local ok, err = pcall(desk.system.bind_layer_wheel, nil, {})
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "bind_layer_wheel: wheel_slot must be a function")
		end)
	end)

	helpers.it("consumes turns only while the layer is held", function()
		Desk.with({}, function(desk)
			local _, asked = bind(desk, media())
			helpers.assert_eq(turn(desk, 1), false)
			layer(desk, "entered")
			layer(desk, "shift")
			helpers.assert_eq(turn(desk, 1), true)
			helpers.assert_eq(desk.consumer, "shortcuts.layer_wheel")
			helpers.assert_eq(desk.queue[1].label, "layer wheel WheelUp")
			layer(desk, "exited")
			helpers.assert_eq(turn(desk, 1), false)
			helpers.assert_eq(asked, { "vertical 1" })
		end)
	end)

	helpers.it("reads the direction and the notches of each axis", function()
		for _, case in ipairs({
			{ dy = 1, asked = "vertical 1", notches = 1 },
			{ dy = -2, asked = "vertical -1", notches = 2 },
			{ dy = 2.9, asked = "vertical 1", notches = 2 },
			{ dy = 0.5, asked = "vertical 1", notches = 1 },
			{ dy = 0, dx = 1, asked = "horizontal -1", notches = 1 },
			{ dy = 0, dx = -3, asked = "horizontal 1", notches = 3 },
			{ dy = 0, dx = 0.5, asked = "horizontal -1", notches = 1 },
		}) do
			Desk.with({}, function(desk)
				local _, asked = bind(desk, media())
				layer(desk, "entered")
				helpers.assert_eq(turn(desk, case.dy, case.dx), true)
				helpers.assert_eq(asked, { case.asked })
				helpers.assert_eq(desk:run_deferred(), { true })
				helpers.assert_eq(#desk.system_keys, 2 * case.notches, case.asked)
			end)
		end
	end)

	helpers.it("lets through a scroll phase, an unbound direction and owned output", function()
		for name, case in pairs({
			phase = { dy = 0, dx = 0, slot = media() },
			unbound = { dy = 1 },
			no_strokes = { dy = 1, slot = { code = "WheelUp" } },
			bad_slot = { dy = 1, slot = "WheelUp" },
			owned = { dy = 1, slot = media(), extra = { metadata = {} } },
		}) do
			Desk.with({}, function(desk)
				bind(desk, case.slot)
				layer(desk, "entered")
				helpers.assert_eq(turn(desk, case.dy, case.dx, case.extra), false, name)
				helpers.assert_eq(#desk.queue, 0, name)
				helpers.assert_eq(desk:log_text("error"), "", name)
			end)
		end
	end)
end)

helpers.describe("layer wheel, part 2", function()
	helpers.it("sends the strokes once per notch and ends a held right click", function()
		for _, held in ipairs({ true, false }) do
			local cleaned = 0
			local gestures = {
				isRightClickHeld = function() return held end,
				forceCleanup = function() cleaned = cleaned + 1 end,
			}
			Desk.with({ gestures = gestures }, function(desk)
				bind(desk, keys())
				layer(desk, "entered")
				turn(desk, -2)
				helpers.assert_eq(desk:run_deferred(), { true })
				local sent = {}
				for index, stroke in ipairs(desk.strokes) do
					sent[index] = stroke.key
					helpers.assert_eq(stroke.delay, 0)
				end
				helpers.assert_eq(sent, { 12, 13, 12, 13 })
				helpers.assert_eq(cleaned, held and 1 or 0)
			end)
		end
		Desk.with({ gestures = false }, function(desk)
			bind(desk, keys())
			layer(desk, "entered")
			turn(desk, -1)
			helpers.assert_eq(desk:run_deferred(), { true })
		end)
	end)

	helpers.it("answers false when a key could not be sent", function()
		Desk.with({ emit_refused = true }, function(desk)
			bind(desk, keys())
			layer(desk, "entered")
			turn(desk, -1)
			helpers.assert_eq(desk:run_deferred(), { false })
		end)
		for name, case in pairs({
			construct_raise = { { construct_raise = true }, "construction failed" },
			no_event = { { no_event = true }, "construction failed" },
			false_event = { { no_event = true, event_value = false }, "construction failed" },
			post_raise = { { post_raise = true }, "post was refused" },
			post_false = { { post_false = true }, "post was refused" },
			post_nil = { { post_nil = true }, "post was refused" },
		}) do
			Desk.with({ system_key_plan = case[1] }, function(desk)
				bind(desk, media())
				layer(desk, "entered")
				turn(desk, 1)
				helpers.assert_eq(desk:run_deferred(), { false }, name)
				helpers.assert_contains(desk:log_text("error"), "SOUND_UP down " .. case[2])
				helpers.assert_contains(desk:log_text("error"), "SOUND_UP up " .. case[2])
			end)
		end
	end)

	helpers.it("answers false when only the press or only the release is refused", function()
		for _, refused in ipairs({ "SOUND_UP+", "SOUND_UP-" }) do
			Desk.with({}, function(desk)
				bind(desk, media())
				layer(desk, "entered")
				turn(desk, 1)
				local phase = refused:sub(-1) == "+"
				local build = hs.eventtap.event.newSystemKeyEvent
				hs.eventtap.event.newSystemKeyEvent = function(key, is_down)
					if is_down == phase then return nil end
					return build(key, is_down)
				end
				helpers.assert_eq(desk:run_deferred(), { false }, refused)
			end)
		end
	end)
end)

helpers.describe("layer wheel, part 3", function()
	helpers.it("lets a turn through when the layer's admission is withdrawn", function()
		Desk.with({}, function(desk)
			local admitted = true
			local _, asked = bind(desk, media(), function() return admitted end)
			layer(desk, "entered")
			helpers.assert_eq(turn(desk, 1), true)
			admitted = false
			helpers.assert_eq(desk:run_deferred(), { false })
			helpers.assert_eq(desk.system_keys, {})
			helpers.assert_eq(turn(desk, 1), false)
			helpers.assert_eq(#asked, 1)
		end)
	end)

	helpers.it("stops listening and watching when deleted, and can be deleted twice", function()
		Desk.with({}, function(desk)
			local owner = bind(desk, media())
			helpers.assert_eq(owner.delete(), true)
			helpers.assert_nil(desk.listeners[LISTENER])
			helpers.assert_eq(desk.taps[1].enabled, false)
			helpers.assert_eq(owner.delete(), true)
		end)
		Desk.with({ tap_plans = { { stop_false = true } } }, function(desk)
			local owner = bind(desk, media())
			helpers.assert_eq(owner.delete(), false)
			desk.tap_plans[1].stop_false = false
			helpers.assert_eq(owner.delete(), true)
		end)
	end)

	helpers.it("binds nothing when its tap does not start", function()
		Desk.with({ tap_plans = { { enabled = false } } }, function(desk)
			helpers.assert_nil(bind(desk, media()))
			helpers.assert_nil(desk.listeners[LISTENER])
			helpers.assert_contains(desk:log_text("error"), "'layer wheel' activation")
		end)
	end)
end)

return true
