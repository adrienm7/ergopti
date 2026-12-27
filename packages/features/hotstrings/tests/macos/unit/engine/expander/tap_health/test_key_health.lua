--- tests/unit/hotstrings/engine/expander/tap_health/test_key_health.lua

--- ==============================================================================
--- MODULE: Keymap Physical Key Health
--- DESCRIPTION:
--- What the key-down tap records of each physical key for the pairing counters
--- and for the keys synthetic text must avoid, the age from which a key is
--- treated as already in the application, and how Ergopti's own tagged events
--- are told from typing.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapWorld = require("tests.support.hotstrings.worlds.tap_world")

local F16 = 106

local function health(w) return w.spy("core.logger.engine.key_event_health", "note") end

--- Sends one physical key whose native autorepeat property reads `repeated`.
local function down(w, repeated)
	local property = w.hs.eventtap.event.properties.keyboardEventAutorepeat
	local event = w.event({ chars = "a" })
	event.getProperty = function(_, asked)
		if asked ~= property then return 0 end
		if repeated == "unreadable" then error("property refused") end
		return repeated
	end
	w.tap.fn(event)
end

helpers.describe("keymap physical key health", function()
	for _, case in ipairs({
		{ label = "a first press", value = 0, expected = false },
		{ label = "a held key", value = 1, expected = true },
		{ label = "a property macOS does not give", value = nil, expected = false },
		{ label = "a property that cannot be read", value = "unreadable", expected = false },
	}) do
		helpers.it("records the autorepeat of " .. case.label, function()
			local w = TapWorld.new()
			local notes = health(w)
			down(w, case.value)
			helpers.assert_eq(notes[1][1], "down")
			helpers.assert_eq(notes[1][3], case.expected)
			w.restore()
		end)
	end

	helpers.it("records a release as no autorepeat", function()
		local w = TapWorld.new()
		local notes = health(w)
		local key_up = w.hs.eventtap.event.types.keyUp
		for _, tap in ipairs(w.hs.eventtap.__taps) do
			if #tap.types == 1 and tap.types[1] == key_up then
				local repeated = w.hs.eventtap.event.properties.keyboardEventAutorepeat
				tap.fn(w.event({ chars = "a", properties = { [repeated] = 1 } }))
			end
		end
		helpers.assert_eq(notes[1][1], "up")
		helpers.assert_eq(notes[1][3], false)
		w.restore()
	end)

	for _, case in ipairs({
		{ label = "types a character", answer = function() return "a" end, expected = true },
		{ label = "types nothing", answer = function() return nil end, expected = false },
		{ label = "cannot be looked up", answer = function() error("no layout") end, expected = false },
	}) do
		helpers.it("records whether a key that " .. case.label .. " has a character", function()
			local w = TapWorld.new()
			local notes = health(w)
			w.module("platform.input.keycodes").character_for = case.answer
			w.send({ chars = "a" })
			helpers.assert_eq(notes[1][4], case.expected)
			w.restore()
		end)
	end

	helpers.it("tells synthetic text only about keys that have a numeric code", function()
		local w = TapWorld.new()
		local held = w.spy("platform.input.unicode_carrier", "note_physical_key")
		w.send({ chars = "a", keycode = 14 })
		local event = w.event({ chars = "a" })
		event.getKeyCode = function() return "unknown" end
		w.tap.fn(event)
		helpers.assert_eq(#held, 1)
		helpers.assert_eq(held[1][1], "down")
		helpers.assert_eq(held[1][2], 14)
		w.restore()
	end)

	for _, case in ipairs({
		{ label = "exactly as old as the limit", offset = 0, typed = "" },
		{ label = "just younger than the limit", offset = -1, typed = " a" },
	}) do
		helpers.it("takes a key " .. case.label .. " for what it is", function()
			local w = TapWorld.new()
			local limit = w.module("platform.input.synthetic_input").STALE_PHYSICAL_EVENT_MS
			local Clock = w.module("core.events.clock")
			local lateness = Clock.lateness_ms
			Clock.lateness_ms = function() return limit + case.offset, 1 end
			w.send({ chars = "a" })
			Clock.lateness_ms = lateness
			helpers.assert_eq(w.buffer(), case.typed)
			w.restore()
		end)
	end
end)

helpers.describe("keymap tagged events", function()
	helpers.it("consumes its live loopback and passes its other output untyped", function()
		local w = TapWorld.new()
		w.classify(function() return { loopback = true, stale_loopback = false }, "owned" end)
		helpers.assert_eq((w.send({ chars = "", keycode = F16 })), true)
		w.classify(function() return { loopback = false, stale_loopback = false }, "owned" end)
		helpers.assert_eq((w.send({ chars = "z" })), false)
		w.classify(nil)
		helpers.assert_eq(w.buffer(), " ")
		w.restore()
	end)
end)
