--- tests/unit/hotstrings/engine/expander/keymap/test_side_taps.lua

--- ==============================================================================
--- MODULE: Keymap Shift, Release And Pointer Taps
--- DESCRIPTION:
--- Which Shift is held, what a key release does and what a click does, each
--- seen through the keymap's own event taps.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local LEFT, RIGHT, OTHER, CAPS = 56, 60, 55, 57
local SHIFT = { shift = true }

--- A world whose Quartz carries the given device bits for each Shift.
local function with_masks(left, right, body)
	World.with(function(w)
		hs.eventtap.event.rawFlagMasks = { deviceLeftShift = left, deviceRightShift = right }
		local ok, err = pcall(body, w)
		hs.eventtap.event.rawFlagMasks = nil
		if not ok then error(err, 0) end
	end)
end

--- One Shift edge: the key, its device bits and whether Shift stays held.
local function edge(w, code, raw, held)
	w.edge(code, { raw = raw, flags = held == false and {} or SHIFT })
	return w.keymap.get_shift_side()
end

helpers.describe("keymap Shift sides from the device bits", function()
	it("names the side from either device bit, whatever key sent the edge", function()
		with_masks(1, 2, function(w) helpers.assert_eq(edge(w, OTHER, 1), "left") end)
		with_masks(2, 1, function(w) helpers.assert_eq(edge(w, OTHER, 1), "right") end)
		with_masks(2, 4, function(w) helpers.assert_eq(edge(w, OTHER, 4), "right") end)
		with_masks(2, 4, function(w) helpers.assert_eq(edge(w, RIGHT, 2), "left") end)
		with_masks(2, 4, function(w) helpers.assert_eq(edge(w, LEFT, 4), "right") end)
	end)

	it("prefers the Shift pressed last while both are held", function()
		with_masks(2, 4, function(w)
			edge(w, LEFT, 2)
			helpers.assert_eq(edge(w, RIGHT, 6), "right")
			helpers.assert_eq(edge(w, OTHER, 6), "right")
		end)
	end)

	it("forgets the order once no Shift is held", function()
		with_masks(2, 4, function(w)
			edge(w, RIGHT, 4)
			helpers.assert_eq(edge(w, RIGHT, 0, false), nil)
			helpers.assert_eq(edge(w, OTHER, 6), "left")
		end)
	end)

	it("keeps the order of a release read without device bits", function()
		with_masks(2, 4, function(w)
			edge(w, RIGHT, nil)
			edge(w, LEFT, nil)
			helpers.assert_eq(edge(w, RIGHT, nil), "left")
			helpers.assert_eq(edge(w, OTHER, 6), "left")
		end)
	end)

	it("follows the key code when the device bits cannot be read", function()
		with_masks(2, 4, function(w)
			w.edge(RIGHT, { flags = SHIFT, raw_error = "no bits" })
			helpers.assert_eq(w.keymap.get_shift_side(), "right")
			w.run_deferred()
			helpers.assert_eq(w.logged("error", "Shift-side detection failure"), 0)
		end)
	end)

	it("reports an edge it cannot read, once off the tap", function()
		with_masks(2, 4, function(w)
			w.edge(LEFT, { flags = SHIFT, raw = 2 })
			w.edge(LEFT, { code_error = "gone" })
			helpers.assert_eq(w.keymap.get_shift_side(), nil)
			w.run_deferred()
			helpers.assert_eq(w.logged("error", "Shift-side detection failure"), 1)
		end)
	end)
end)

helpers.describe("keymap modifier edges", function()
	it("leaves owned edges alone and swallows a consumed fence", function()
		World.with(function(w)
			w.edge(LEFT, { flags = SHIFT, provenance = {} })
			helpers.assert_eq(w.keymap.get_shift_side(), nil)
			local consumed, events = w.edge(LEFT, { flags = SHIFT, fence = { consume_original = true, events = { "e" } } })
			helpers.assert_eq({ consumed, events, w.keymap.get_shift_side() or "none" }, { true, { "e" }, "none" })
			helpers.assert_eq(w.edge(LEFT, { flags = SHIFT, fence = { events = { "e" } } }), false)
			helpers.assert_eq(w.keymap.get_shift_side(), "left")
		end)
	end)

	it("drops the tap-hold modifier record when an edge is unreadable", function()
		World.with(function(w)
			w.state.tap_hold_modifier_hand = {}
			w.edge(LEFT, { status = "unreadable" })
			helpers.assert_eq(w.state.tap_hold_modifier_hand, nil)
		end)
	end)

	it("counts a Caps Lock press with Control", function()
		local presses = 0
		World.with({ prepare = function()
			require("keyboard.engine.keys.capslock_chord_evidence").note_press = function() presses = presses + 1 end
		end }, function(w)
			w.edge(CAPS, { flags = { ctrl = true } })
			w.edge(CAPS, { flags = {} })
			w.edge(OTHER, { flags = { ctrl = true } })
			helpers.assert_eq(presses, 1)
		end)
	end)

	it("reports a layout emulation that fails on a modifier edge", function()
		World.with(function(w)
			local Emulation = require("layouts.engine.registry.emulation")
			Emulation.flags_changed = function() error("boom") end
			w.edge(OTHER, { flags = {} })
			w.run_deferred()
			helpers.assert_eq(w.logged("error", "Layout emulation modifier edge failed"), 1)
		end)
	end)
end)

helpers.describe("keymap releases", function()
	it("says nothing for a release every owner followed", function()
		World.with(function(w)
			helpers.assert_eq(w.up(0), false)
			w.run_deferred()
			helpers.assert_eq(w.logged("error", "release failed"), 0)
		end)
	end)

	it("reports a game chat release that failed", function()
		World.with(function(w)
			require("hotstrings.engine.expander.game_chat_mode").key_up = function() error("boom") end
			w.up(0)
			w.run_deferred()
			helpers.assert_eq(w.logged("error", "Game chat release failed"), 1)
		end)
	end)

	it("swallows the release the layout emulation consumed", function()
		World.with(function(w)
			require("layouts.engine.registry.emulation").key_up = function() return true end
			helpers.assert_eq(w.up(0), true)
		end)
	end)
end)

helpers.describe("keymap pointer", function()
	it("quarantines the predictions at a click", function()
		World.with(function(w)
			w.pointer("leftMouseDown")
			local quarantined
			for _, call in ipairs(w.bridge) do
				if call[1] == "set_runtime_quarantined" then quarantined = call[2] end
			end
			helpers.assert_eq(quarantined, true)
		end)
	end)

	it("returns the fenced output ahead of a click on a stopped keymap", function()
		World.with(function(w)
			w.keymap.stop()
			local consumed, events = w.pointer("leftMouseDown", { fence = { events = { "older" } } })
			helpers.assert_eq({ consumed, events }, { false, { "older" } })
		end)
	end)

	it("treats an unreadable click as lost keys, not as the user's click", function()
		World.with(function(w)
			w.pointer("leftMouseDown", { status = "unreadable" })
			helpers.assert_eq(#w.deferred, 0)
			helpers.assert_eq(w.state.start_is_word_boundary, false)
		end)
	end)

	it("starts on a Mac that lacks one pointer event type", function()
		local types, saved
		World.with({ prepare = function(hs_stub)
			types = hs_stub.eventtap.event.types
			saved, types.smartMagnify = types.smartMagnify, nil
		end }, function(w)
			types.smartMagnify = saved
			w.answers.has_pending_prediction = true
			w.pointer("scrollWheel")
			helpers.assert_eq(w.asked("note_user_activity"), 1)
		end)
	end)
end)
