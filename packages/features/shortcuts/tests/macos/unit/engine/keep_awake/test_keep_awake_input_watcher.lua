--- tests/unit/shortcuts/engine/keep_awake/test_keep_awake_input_watcher.lua

--- ==============================================================================
--- MODULE: Keep-Awake Input Watcher Tests (macOS)
--- DESCRIPTION:
--- Which input ends a keep-awake session: real keys, clicks, scrolls, gestures
--- and pointer moves beyond the jitter, and nothing else. The watcher never
--- consumes what it reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")
local Timings = require("core.timing.engine.timings")

local JITTER = Timings.count("keep_awake", "jitter_px")

local GESTURES = {
	gesture = 29, beginGesture = 19, endGesture = 20, swipe = 31, magnify = 30, rotate = 18,
	directTouch = 37, smartMagnify = 32,
}

--- Delivers one event past the activation grace; returns whether the session ended.
local function ends(fields, options)
	local ended, consumed, forwarded
	Desk.with(options or {}, function(desk)
		assert(desk.system.toggle_awake() == true)
		desk.awake = desk.awake + 60
		local built = type(fields) == "function" and fields(desk) or fields
		consumed, forwarded = desk.taps[1].callback(desk:event(built))
		desk:run_deferred()
		ended = desk.system.is_awake_active() == false
		assert(desk:log_text("error") == "", desk:log_text("error"))
		assert(desk.consumer == "shortcuts.keep_awake")
	end)
	return ended, consumed, forwarded
end

local function typed(name)
	return function(desk)
		return { type = desk.types[name] }
	end
end

helpers.describe("keep-awake input watcher", function()
	helpers.it("watches every button, the wheel, the pointer, keys and the gestures macOS has", function()
		Desk.with({ gesture_types = GESTURES }, function(desk)
			desk.system.toggle_awake()
			local watched = {}
			for _, kind in ipairs(desk.taps[1].types) do watched[kind] = true end
			for name, kind in pairs(desk.types) do
				helpers.assert_true(watched[kind] == true, name .. " is watched")
			end
		end)
		Desk.with({}, function(desk)
			desk.system.toggle_awake()
			helpers.assert_eq(#desk.taps[1].types, 9)
		end)
	end)

	helpers.it("ends on real input without consuming it", function()
		for _, fields in ipairs({
			typed("keyDown"), typed("scrollWheel"), typed("leftMouseDown"),
			function(desk) return { type = desk.types.keyDown, flags = { shift = true } } end,
			function(desk) return { type = desk.types.mouseMoved, pos = { x = 500 + JITTER + 1, y = 400 } } end,
			function(desk) return { type = desk.types.mouseMoved, pos = { x = 500, y = 400 - JITTER - 1 } } end,
		}) do
			local ended, consumed, forwarded = ends(fields)
			helpers.assert_eq(ended, true)
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(forwarded, nil)
		end
	end)

	helpers.it("ignores shortcuts, the jitter's own moves and what it cannot read", function()
		local moved = function(x, y)
			return function(desk) return { type = desk.types.mouseMoved, pos = { x = x, y = y } } end
		end
		local key = function(fields)
			return function(desk)
				fields.type = desk.types.keyDown
				return fields
			end
		end
		local cases = {
			cmd = key({ flags = { cmd = true } }),
			alt = key({ flags = { alt = true } }),
			ctrl = key({ flags = { ctrl = true } }),
			unreadable_flags = key({ raise_getFlags = true, raise_flags = true }),
			bad_flags = key({ flags = "none" }),
			unreadable_type = { raise_type = true },
			jitter_corner = moved(500 + JITTER, 400 - JITTER),
			jitter_other = moved(500 - JITTER, 400 + JITTER),
			unreadable_position = function(desk) return { type = desk.types.mouseMoved, raise_pos = true } end,
			bad_position = function(desk) return { type = desk.types.mouseMoved, pos = "elsewhere" } end,
			numeric_position = function(desk) return { type = desk.types.mouseMoved, pos = 5 } end,
			no_x = function(desk) return { type = desk.types.mouseMoved, pos = { y = 0 } } end,
			no_y = function(desk) return { type = desk.types.mouseMoved, pos = { x = 0 } } end,
			owned = { metadata = { owner = "ergopti" } },
			unreadable_tag = { status = "unreadable" },
		}
		for name, fields in pairs(cases) do
			local ended, consumed = ends(fields)
			helpers.assert_eq(ended, false, name)
			helpers.assert_eq(consumed, false, name)
		end
	end)
end)

helpers.describe("keep-awake input watcher, part 2", function()
	helpers.it("hands older fenced events on with every event it lets through", function()
		local older = { "older" }
		for name, case in pairs({
			owned = { metadata = {} },
			bad_type = { raise_type = true },
			bad_flags = { type = 10, flags = "none" },
			shortcut = { type = 10, flags = { cmd = true } },
			jitter = { type = 5, pos = { x = 500, y = 400 } },
			bad_position = { type = 5, raise_pos = true },
			real = { type = 22 },
		}) do
			case.fence = { events = older }
			local _, consumed, forwarded = ends(case)
			helpers.assert_eq(consumed, false, name)
			helpers.assert_true(forwarded == older, name .. " forwards the fence")
		end
	end)

	helpers.it("consumes an original the provenance fence already replayed", function()
		local older = { "older" }
		for _, case in ipairs({
			{ events = older, forwarded = older },
			{ events = {}, forwarded = nil },
			{ events = nil, forwarded = nil },
		}) do
			local ended, consumed, forwarded = ends({ type = 22, fence = { consume_original = true, events = case.events } })
			helpers.assert_eq(ended, false)
			helpers.assert_eq(consumed, true)
			helpers.assert_true(forwarded == case.forwarded)
			if forwarded then helpers.assert_nil(forwarded._consume_original, "only events are handed on") end
		end
	end)

	helpers.it("does nothing with input delivered after the session", function()
		Desk.with({ tap_plans = { { stop_false = true } } }, function(desk)
			desk.system.toggle_awake()
			desk.system.toggle_awake()
			desk.awake = desk.awake + 60
			desk.taps[1].callback(desk:event({ type = desk.types.scrollWheel }))
			helpers.assert_eq(#desk.queue, 0)
		end)
	end)

	helpers.it("ends on a pointer move when no origin was ever read", function()
		Desk.with({ mouse_raises = true }, function(desk)
			desk.system.toggle_awake()
			desk.awake = desk.awake + 60
			desk.taps[1].callback(desk:event({ type = desk.types.mouseMoved }))
			desk:run_deferred()
			helpers.assert_eq(desk.system.is_awake_active(), false)
		end)
	end)
end)

return true
