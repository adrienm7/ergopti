--- tests/unit/platform/input/keyboard_hook/dispatch/test_mask_key_callbacks.lua

--- ==============================================================================
--- MODULE: The Mask Key Is No Key Of The User's
--- DESCRIPTION:
--- Before a lone Alt or Super hold is released, the home row and the tap-hold
--- engine tap F24 so the release opens no menu. That tap reaches the desktop,
--- and no callback: told of it, the statistics counted a key nobody pressed on
--- the heatmap, timed its hold, and could store it as a shortcut, since it is
--- sent while the modifier is still down.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, ALT, SHIFT, ESCAPE, F24 = 30, 56, 42, 1, 194
local EV_KEY = Dispatch.EV_KEY
local HOLD_MS, LONE_TAP_MS = 200, 400
local MASKED_ALT = { ALT .. ":1", F24 .. ":1", F24 .. ":0", ALT .. ":0" }

--- The codes a callback list was told of.
local function told(calls, code)
	local count = 0
	for _, call in ipairs(calls) do if call[1] == code then count = count + 1 end end
	return count
end

--- What every callback heard of the mask.
local function heard(s)
	local shortcuts = 0
	for _, call in ipairs(s.keys) do if call[1] == "shortcut" then shortcuts = shortcuts + 1 end end
	return { physical = told(s.physical, F24), holds = told(s.holds, F24), shortcuts = shortcuts }
end

local SILENT = { physical = 0, holds = 0, shortcuts = 0 }

--- A layout that names F24, as a keymap with a symbol on it does.
local function named_mask(s)
	local process = s.layout.process
	s.layout.process = function(code, value)
		if code == F24 then return nil, "F24", nil end
		return process(code, value)
	end
end

helpers.describe("the mask key in the hook", function()
	helpers.it("linux-mask-key: a lone home row hold is masked without telling the callbacks", function()
		Dispatch.session(nil, function(s)
			named_mask(s)
			s.hook.set_home_row({ keys = { [A] = "alt" }, hands = {}, flow = {}, modifiers = { [SHIFT] = true },
				escape = ESCAPE, tap_hold = true, opposite_hand = false, hold_ms = HOLD_MS, prior_idle_ms = 0,
				quick_tap_ms = 0, lone_tap_ms = LONE_TAP_MS })
			s.type({ A, 1 })
			s.now = 1000 + HOLD_MS
			s.hook.pump()
			s.now = 1000 + LONE_TAP_MS + HOLD_MS
			s.type({ A, 0 })
			local written, callbacks = s.written(), heard(s)
			-- The stage outlives the hook's reload: the next session starts without it.
			s.hook.set_home_row(nil)
			assert_eq(written, MASKED_ALT, "the desktop still gets the mask")
			assert_eq(callbacks, SILENT)
		end)
	end)

	helpers.it("linux-mask-key: the tap-hold engine's mask stays on the wire only", function()
		local engine = Engines.new({
			process = function(_, _, value)
				if value == 1 then return { { code = ALT, value = 1 } } end
				return { { code = F24, value = 1, mask = true }, { code = F24, value = 0, mask = true },
					{ code = ALT, value = 0 } }
			end,
		}, { has_combinations = false })
		Dispatch.session({ engine = engine }, function(s)
			named_mask(s)
			s.type({ A, 1 }, { A, 0 })
			assert_eq(s.written(), MASKED_ALT)
			assert_eq(heard(s), SILENT)
		end)
	end)

	helpers.it("linux-mask-key: a tap set to F24 is reported and runs its shortcut", function()
		local engine = Engines.new({
			process = function(_, _, value)
				if value == 1 then return { { code = ALT, value = 1 } } end
				return { { code = F24, value = 1 }, { code = F24, value = 0 }, { code = ALT, value = 0 } }
			end,
		}, { has_combinations = false })
		Dispatch.session({ engine = engine }, function(s)
			named_mask(s)
			s.type({ A, 1 }, { A, 0 })
			local callbacks = heard(s)
			assert_eq(callbacks.physical, 2, "the user's own F24 is on the heatmap")
			assert_eq(callbacks.shortcuts, 1, "and Alt+F24 is still the user's shortcut")
		end)
	end)

	helpers.it("linux-mask-key: an F24 the keyboard itself sends is still reported", function()
		Dispatch.session(nil, function(s)
			s.keyboard({ EV_KEY, F24, 1 }, { EV_KEY, F24, 0 })
			assert_eq(told(s.physical, F24), 2)
		end)
	end)
end)
