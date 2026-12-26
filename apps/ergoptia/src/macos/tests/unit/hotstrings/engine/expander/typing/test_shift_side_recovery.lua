--- tests/unit/hotstrings/engine/expander/typing/test_shift_side_recovery.lua

--- ==============================================================================
--- MODULE: Keymap Shift Side Recovery
--- DESCRIPTION:
--- Which Shift the keymap reports held when edges are missed, unreadable or
--- arrive without device bits, and what the other owners of an edge are told.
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

--- One Shift edge, then the side reported.
local function edge(w, code, raw, flags)
	w.edge(code, { raw = raw, flags = flags or SHIFT })
	return w.keymap.get_shift_side() or "none"
end

helpers.describe("keymap order of two held Shifts", function()
	it("names the left one when it was pressed last", function()
		with_masks(2, 4, function(w)
			edge(w, RIGHT, 4)
			helpers.assert_eq(edge(w, LEFT, 6), "left")
		end)
	end)

	it("keeps the order through a repeated edge of the first Shift", function()
		with_masks(2, 4, function(w)
			edge(w, LEFT, 2)
			edge(w, RIGHT, 6)
			helpers.assert_eq(edge(w, LEFT, 6), "right")
		end)
	end)

	it("takes no order from another modifier's edge", function()
		with_masks(2, 4, function(w)
			edge(w, RIGHT, 4)
			edge(w, OTHER, 4)
			helpers.assert_eq(edge(w, OTHER, 6), "right")
		end)
	end)

	it("follows the key code when Shift is held but no device bit says which", function()
		with_masks(2, 4, function(w) helpers.assert_eq(edge(w, LEFT, 0), "left") end)
	end)

	it("follows the key code when one Shift has no device bit on this Mac", function()
		with_masks(0, 4, function(w) helpers.assert_eq(edge(w, LEFT, 4), "left") end)
		with_masks(4, 0, function(w) helpers.assert_eq(edge(w, RIGHT, 4), "right") end)
	end)
end)

helpers.describe("keymap Shift edges it missed or cannot read", function()
	it("takes no Shift from another key's edge", function()
		World.with(function(w) helpers.assert_eq(edge(w, OTHER), "none") end)
	end)

	it("releases both sides once no Shift is held", function()
		World.with(function(w)
			edge(w, LEFT)
			edge(w, RIGHT)
			helpers.assert_eq(edge(w, OTHER, nil, {}), "none")
			helpers.assert_eq(edge(w, RIGHT), "right", "the right side was not left marked down")
		end)
	end)

	it("forgets both sides when reading an edge fails", function()
		World.with(function(w)
			edge(w, RIGHT)
			local consumed, events = w.edge(OTHER,
				{ flags = SHIFT, flags_error = "gone", fence = { events = { "older" } } })
			helpers.assert_eq({ consumed, events }, { false, { "older" } })
			helpers.assert_eq(w.keymap.get_shift_side(), nil)
			helpers.assert_eq(edge(w, RIGHT), "right")
		end)
	end)

	it("forgets the held Shift when the provenance of an edge is unreadable", function()
		World.with(function(w)
			local asked = 0
			require("layouts.engine.registry.emulation").flags_changed = function() asked = asked + 1 end
			edge(w, RIGHT)
			asked = 0
			w.edge(LEFT, { flags = SHIFT, status = "unreadable" })
			helpers.assert_eq(w.keymap.get_shift_side(), nil)
			helpers.assert_eq(asked, 0)
		end)
	end)

	it("asks no emulation about an edge whose key cannot be read", function()
		World.with(function(w)
			local asked = 0
			require("layouts.engine.registry.emulation").flags_changed = function() asked = asked + 1 end
			w.edge(LEFT, { flags = SHIFT, code_error = "gone" })
			helpers.assert_eq(asked, 0)
		end)
	end)

	it("resets an emulation that failed and names its deferred report", function()
		World.with(function(w)
			local Emulation = require("layouts.engine.registry.emulation")
			local resets = 0
			Emulation.flags_changed = function() error("boom") end
			Emulation.reset = function() resets = resets + 1 end
			w.edge(OTHER, { flags = {} })
			helpers.assert_eq(resets, 1)
			helpers.assert_eq(w.deferred[1].label ~= "", true)
		end)
	end)

	it("names the deferred report of an edge it cannot read", function()
		World.with(function(w)
			w.edge(LEFT, { code_error = "gone" })
			helpers.assert_eq(w.deferred[#w.deferred].label ~= "", true)
		end)
	end)

	it("counts each Caps Lock press with Control", function()
		local presses = 0
		World.with({ prepare = function()
			require("keyboard.engine.keys.capslock_chord_evidence").note_press = function() presses = presses + 1 end
		end }, function(w)
			w.edge(CAPS, { flags = { ctrl = true } })
			w.edge(CAPS, { flags = { ctrl = true } })
			helpers.assert_eq(presses, 2)
		end)
	end)
end)

helpers.describe("keymap edges and releases of the driver and the user", function()
	it("passes an edge the driver made", function()
		World.with(function(w)
			helpers.assert_eq(w.edge(LEFT, { flags = SHIFT, provenance = {} }), false)
		end)
	end)

	it("cancels a programmable expansion waiting when the user presses Shift", function()
		World.with(function(w)
			assert(w.keymap.start() == true)
			w.utils.capture_text_destination = function() return {} end
			w.utils.owns_text_destination = function() return true end
			w.keymap.has_registered_magic_action = function() return false end
			w.type("ax")
			local capture = w.keymap.capture_user_hotstring({ suffix = "x" })
			helpers.assert_eq(w.keymap.owns_user_hotstring(capture), true)
			w.edge(LEFT, { flags = SHIFT })
			helpers.assert_eq(w.keymap.owns_user_hotstring(capture), false)
		end)
	end)

	it("hands no unreadable release to the emulation or game chat", function()
		World.with(function(w)
			local asked = 0
			require("layouts.engine.registry.emulation").key_up = function() asked = asked + 1 end
			require("hotstrings.engine.expander.game_chat_mode").key_up = function() asked = asked + 1 end
			helpers.assert_eq(w.up(0, { code_error = "gone" }), false)
			helpers.assert_eq(asked, 0)
		end)
	end)

	it("names the deferred report of a release that failed", function()
		World.with(function(w)
			require("hotstrings.engine.expander.game_chat_mode").key_up = function() error("boom") end
			w.up(0)
			helpers.assert_eq(w.deferred[1].label ~= "", true)
		end)
		World.with({ modules = { ["keyboard.adapters.one_shot_shift"] = { new = function()
			return setmetatable({ key_up = function() error("boom") end },
				{ __index = function() return function() return false end end })
		end } } }, function(w)
			assert(w.keymap.start() == true)
			w.up(0)
			helpers.assert_eq(w.deferred[#w.deferred].label ~= "", true)
		end)
	end)

	it("returns the fenced output ahead of the user's click", function()
		World.with(function(w)
			helpers.assert_eq({ w.pointer("leftMouseDown", { fence = { events = { "older" } } }) },
				{ false, { "older" } })
		end)
	end)

	it("returns the fenced output ahead of a click it cannot attribute", function()
		World.with(function(w)
			helpers.assert_eq({ w.pointer("leftMouseDown",
				{ status = "unreadable", fence = { events = { "older" } } }) }, { false, { "older" } })
		end)
	end)

	it("starts a new word in the field a click moved to, unless clicks keep the word", function()
		for enabled, moved in pairs({ [true] = true, [false] = false }) do
			World.with(function(w)
				w.keymap.set_click_resets_word(enabled)
				w.type("ab")
				w.pointer("leftMouseDown")
				w.state.start_is_word_boundary = false
				w.generation, w.field_changed = 1, true
				w.down(0, "c")
				helpers.assert_eq(w.state.start_is_word_boundary, moved, tostring(enabled))
			end)
		end
	end)
end)
