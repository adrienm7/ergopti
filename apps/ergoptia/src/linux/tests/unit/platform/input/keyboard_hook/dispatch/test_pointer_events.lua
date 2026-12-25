--- tests/unit/platform/input/keyboard_hook/dispatch/test_pointer_events.lua

--- ==============================================================================
--- MODULE: What An Observed Pointer Tells The Daemon
--- DESCRIPTION:
--- A mouse or touchpad the hook only observes still matters: a press moves the
--- caret, a click or a wheel turn makes a held tap-hold a chord, and the metrics
--- hear of every movement, contact and frame. Moving the mouse alone does none
--- of that to a tap-hold.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local EV_SYN, EV_KEY, EV_REL, EV_ABS = Dispatch.EV_SYN, Dispatch.EV_KEY, Dispatch.EV_REL, Dispatch.EV_ABS
local LEFT, TOUCH, TOOL, MUTE = 0x110, 0x14a, 0x145, 113
local SLOT = Dispatch.MOUSE_SLOT

--- Feeds pointer events and returns the calls in order: "click:code" and
--- "kind:code:value".
local function reports(events, options)
	options = options or {}
	local calls, seen = {}, {}
	local start = {
		onClick = options.no_click ~= true and function(code)
			calls[#calls + 1] = "click:" .. code
			if options.on_click then options.on_click(seen.s) end
		end or nil,
		onPointerEvent = options.no_reports ~= true and function(kind, code, value)
			calls[#calls + 1] = kind .. ":" .. tostring(code) .. ":" .. tostring(value)
			if options.on_report then options.on_report(seen.s, kind, calls) end
		end or nil,
	}
	Dispatch.session({ pointers = { Dispatch.MOUSE }, start = start, engine = options.engine, observe = options.observe }, function(s)
		seen.s = s
		s.mouse(unpack(events))
		seen.running = s.hook.isRunning()
		seen.last = s.reports[#s.reports]
		seen.calls = {}
		for index, call in ipairs(calls) do seen.calls[index] = call end
		if options.after then options.after(s, seen) end
	end)
	return seen
end

helpers.describe("pointer: presses and contacts", function()
	helpers.it("reports a press before the click that withdraws its field, once", function()
		assert_eq(reports({ { EV_KEY, LEFT, 1 }, { EV_KEY, LEFT, 0 } }).calls, { "press:272:1", "click:272" })
		assert_eq(reports({ { EV_KEY, LEFT, 1 } }, { no_click = true }).calls, { "press:272:1" })
		assert_eq(reports({ { EV_KEY, LEFT, 1 } }, { no_reports = true }).calls, { "click:272" })
	end)

	helpers.it("reports a finger as a contact at both ends, and its landing as a click", function()
		for _, code in ipairs({ TOUCH, TOOL, 0x140, 0x14f }) do
			assert_eq(reports({ { EV_KEY, code, 1 }, { EV_KEY, code, 2 }, { EV_KEY, code, 0 } }).calls,
				{ "contact:" .. code .. ":1", "click:" .. code, "press:" .. code .. ":1", "contact:" .. code .. ":0" }, "contact " .. code)
		end
	end)

	helpers.it("reports no media key and no key past the touch tools as a press", function()
		for _, code in ipairs({ MUTE, 0xff, 0x120, 0x13f, 0x150 }) do
			assert_eq(reports({ { EV_KEY, code, 1 }, { EV_KEY, code, 0 } }).calls, {}, "key " .. code)
		end
	end)

	helpers.it("names the slot with each report and stamps each frame", function()
		local seen = reports({ { EV_SYN, 0, 0, 4200 } })
		assert_eq(seen.calls, { "frame:0:0" })
		assert_eq({ seen.last[4], seen.last[5] }, { SLOT, 4200 })
		assert_eq(reports({ { EV_REL, 0, 7 } }).last, { n = 4, "motion", 0, 7, SLOT })
	end)
end)

helpers.describe("pointer: movements", function()
	helpers.it("reports relative movement and wheel turns with their values", function()
		assert_eq(reports({ { EV_REL, 1, -4 }, { EV_REL, 8, 1 } }).calls, { "motion:1:-4", "motion:8:1" })
	end)

	helpers.it("reports a touch's coordinates and says when one changed", function()
		local seen = reports({ { EV_ABS, 0, 100 }, { EV_ABS, 0, 100 }, { EV_ABS, 0, 130 } })
		assert_eq(seen.calls, { "contact:0:100", "contact:0:100", "contact:0:130", "absolute_motion:0:130" })
		assert_eq(seen.last, { n = 4, "absolute_motion", 0, 130, SLOT })
	end)

	helpers.it("takes the next touch's first coordinate for a landing, not a movement", function()
		local events = { { EV_ABS, 0, 100 }, { EV_KEY, TOUCH, 0 }, { EV_ABS, 0, 400 } }
		assert_eq(reports(events).calls, { "contact:0:100", "contact:330:0", "contact:0:400" })
		events[2] = { EV_KEY, TOOL, 0 }
		assert_eq(reports(events).calls[4], "absolute_motion:0:400", "only the touch's own release ends it")
		events[2] = { EV_KEY, TOUCH, 1 }
		assert_eq(reports(events, { no_click = true }).calls[5], "absolute_motion:0:400", "nor does its landing")
	end)

	helpers.it("reports a lost queue and ignores its leftovers up to the next frame", function()
		local seen = reports({ { EV_SYN, 3, 0 }, { EV_REL, 0, 9 }, { EV_KEY, LEFT, 1 }, { EV_SYN, 1, 0 }, { EV_SYN, 0, 0 }, { EV_REL, 0, 2 } })
		assert_eq(seen.calls, { "dropped:3:0", "frame:0:0", "motion:0:2" })
		assert_eq(seen.running, true)
	end)

	helpers.it("says nothing of other event types", function()
		assert_eq(reports({ { 4, 4, 9 }, { EV_SYN, 2, 0 } }).calls, {})
	end)
end)

helpers.describe("pointer: a held tap-hold", function()
	--- How often the engine heard of activity and of time for some events.
	local function engaged(events, observe)
		local engine = Engines.new({}, { has_combinations = false })
		reports(events, { engine = engine, observe = observe })
		return { Engines.count(engine, "activity"), Engines.count(engine, "tick") }
	end

	helpers.it("becomes a chord with a click, a media key or a wheel turn", function()
		-- One tick when the queues empty, one more per event that is activity.
		assert_eq(engaged({ { EV_KEY, LEFT, 1 } }), { 1, 2 }, "a press")
		assert_eq(engaged({ { EV_KEY, LEFT, 0 } }), { 1, 2 }, "a release")
		assert_eq(engaged({ { EV_KEY, MUTE, 1 } }), { 1, 2 }, "a media key of the mouse")
		assert_eq(engaged({ { EV_KEY, 1, 1 } }), { 1, 2 }, "the first key code")
		for _, axis in ipairs({ 6, 8, 11, 12 }) do assert_eq(engaged({ { EV_REL, axis, 1 } }), { 1, 2 }, "wheel " .. axis) end
	end)

	helpers.it("stays a tap when the mouse moves, a finger lands or a button repeats", function()
		for name, event in pairs({ movement = { EV_REL, 0, 5 }, finger = { EV_KEY, TOUCH, 1 }, ["button repeat"] = { EV_KEY, LEFT, 2 },
			["reserved key"] = { EV_KEY, 0, 1 }, frame = { EV_SYN, 0, 0 }, coordinate = { EV_ABS, 0, 3 }, ["touch wheel"] = { EV_ABS, 8, 3 } }) do
			assert_eq(engaged({ event }), { 0, 1 }, name)
		end
	end)

	helpers.it("hears of activity but not of time while the hook only observes", function()
		assert_eq(engaged({ { EV_KEY, LEFT, 1 }, { EV_REL, 8, 1 }, { EV_KEY, MUTE, 1 } }, true), { 3, 0 })
	end)
end)

helpers.describe("pointer: a capture that ends inside a callback", function()
	--- The calls made after a callback stopped or replaced the capture.
	local function ended(events, kind, restart, no_click)
		local done = false
		local function finish(s)
			if done then return end
			done = true
			s.hook.stop()
			if restart then s.hook.start(s.start) end
		end
		return reports(events, { no_click = no_click, on_click = kind == "click" and finish or nil,
			on_report = function(s, reported) if reported == kind then finish(s) end end }).calls
	end

	helpers.it("reports nothing more of that event", function()
		for _, restart in ipairs({ false, true }) do
			local name = restart and "replaced" or "stopped"
			assert_eq(ended({ { EV_KEY, LEFT, 1 } }, "press", restart), { "press:272:1", "reset:nil:nil" }, name .. " by the press")
			assert_eq(ended({ { EV_KEY, TOUCH, 1 } }, "contact", restart), { "contact:330:1", "reset:nil:nil" }, name .. " by the contact")
			assert_eq(ended({ { EV_KEY, LEFT, 1 }, { EV_REL, 0, 1 } }, "click", restart),
				{ "press:272:1", "click:272", "reset:nil:nil" }, name .. " by the click")
			assert_eq(ended({ { EV_ABS, 0, 1 }, { EV_ABS, 0, 9 } }, "contact", restart),
				{ "contact:0:1", "reset:nil:nil" }, name .. " by a coordinate")
		end
	end)
end)
