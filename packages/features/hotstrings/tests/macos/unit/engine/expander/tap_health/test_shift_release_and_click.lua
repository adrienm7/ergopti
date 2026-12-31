--- tests/unit/hotstrings/engine/expander/tap_health/test_shift_release_and_click.lua

--- ==============================================================================
--- MODULE: Keymap Shift Sides, Key Releases And Clicks
--- DESCRIPTION:
--- The other keymap taps: which Shift is active after missed edges, the key
--- code a release is followed with, and the error a failed click reset raises
--- to the deferred owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapWorld = require("tests.support.hotstrings.worlds.tap_world")

local LEFT, RIGHT, CONTROL = 56, 60, 59
local LEFT_MASK, RIGHT_MASK = 2, 4

local function tap_of(w, event_type)
	for _, tap in ipairs(w.hs.eventtap.__taps) do
		if #tap.types == 1 and tap.types[1] == event_type then return tap end
	end
	error("no tap for the event type")
end

--- One modifier edge. `raw` is the device mask, nil where macOS gives none.
local function edge(w, keycode, raw, options)
	options = options or {}
	local event = w.event({ keycode = keycode, flags = { shift = true } })
	event.rawFlags = function() return raw end
	if options.broken then event.getFlags = function() error("flags refused") end end
	tap_of(w, w.hs.eventtap.event.types.flagsChanged).fn(event)
end

local function shift_world()
	local w = TapWorld.new()
	w.hs.eventtap.event.rawFlagMasks = { deviceLeftShift = LEFT_MASK, deviceRightShift = RIGHT_MASK }
	return w
end

local BOTH = LEFT_MASK | RIGHT_MASK

helpers.describe("keymap Shift side", function()
	for _, case in ipairs({
		{ label = "an edge that cannot be read", lose = function(w)
			w.classify(function() return nil, "unreadable" end)
			edge(w, RIGHT, BOTH)
			w.classify(nil)
		end },
		{ label = "a side detection failure", lose = function(w) edge(w, RIGHT, BOTH, { broken = true }) end },
	}) do
		helpers.it("forgets which side was pressed last after " .. case.label, function()
			local w = shift_world()
			edge(w, RIGHT, RIGHT_MASK)
			helpers.assert_eq(w.keymap.get_shift_side(), "right")
			case.lose(w)
			helpers.assert_nil(w.keymap.get_shift_side())
			-- Both sides found held without a press seen: the left one by default.
			edge(w, CONTROL, BOTH)
			helpers.assert_eq(w.keymap.get_shift_side(), "left")
			w.restore()
		end)
	end

	helpers.it("does not take a release for the latest press", function()
		local w = shift_world()
		edge(w, LEFT, nil)
		edge(w, RIGHT, nil)
		helpers.assert_eq(w.keymap.get_shift_side(), "right")
		edge(w, LEFT, nil)
		edge(w, CONTROL, BOTH)
		helpers.assert_eq(w.keymap.get_shift_side(), "right")
		w.restore()
	end)
end)

helpers.describe("keymap key release", function()
	helpers.it("follows the release with the key code already read", function()
		local w = TapWorld.new()
		local followed = w.spy("layouts.engine.registry.emulation", "key_up")
		local event = w.event({ keycode = 14 })
		local reads = 0
		event.getKeyCode = function()
			reads = reads + 1
			assert(reads == 1, "the event answers its key code once")
			return 14
		end
		tap_of(w, w.hs.eventtap.event.types.keyUp).fn(event)
		helpers.assert_eq(followed[1] and followed[1][2], 14)
		w.restore()
	end)
end)

helpers.describe("keymap click reset failure", function()
	helpers.it("raises the failure with its own trace to the deferred owner", function()
		local w = TapWorld.new()
		local queued
		w.module("platform.input.synthetic_input").defer_after_callback = function(_, run)
			queued = run
			return true
		end
		w.module("ai.engine.bridge").check_nav_reset = function() error("reset refused", 0) end
		w.keymap.note_click()
		local ok, message = pcall(queued)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(message:sub(1, #"reset refused"), "reset refused")
		w.restore()
	end)
end)
