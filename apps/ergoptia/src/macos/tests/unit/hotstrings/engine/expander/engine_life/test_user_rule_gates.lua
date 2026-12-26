--- tests/unit/hotstrings/engine/expander/engine_life/test_user_rule_gates.lua

--- ==============================================================================
--- MODULE: Who May Fire A User's Programmable Hotstring
--- DESCRIPTION:
--- A programmable hotstring is captured and later published only for the
--- keymap, field, text and magic key it was typed with, within its delay.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local RULE = { suffix = ";x" }

local function destination()
	return { generation = 1, pid = 2, window_id = 3, element = "field", app = "Editor" }
end

local function with_field(body)
	World.with(function(w)
		assert(w.keymap.start() == true)
		w.owned = true
		w.utils.capture_text_destination = function() return destination() end
		w.utils.owns_text_destination = function() return w.owned end
		w.keymap.is_group_enabled = function() return w.group_off ~= true end
		body(w)
	end)
end

--- The capture of a typed suffix, the last key `gap` seconds after the one before.
local function capture_after(w, gap)
	w.state.buffer = ""
	w.type(";")
	w.now = w.now + gap - 0.01
	w.type("x")
	return w.keymap.capture_user_hotstring(RULE)
end

helpers.describe("programmable delay setting", function()
	it("accepts only a finite interval of zero or more", function()
		with_field(function(w)
			local set = w.keymap.set_user_hotstring_time_activation
			helpers.assert_eq({ set(0), set(0.5) }, { true, true })
			for _, refused in ipairs({ "1", -1, 0 / 0, math.huge, false }) do
				helpers.assert_eq(set(refused), false, tostring(refused))
			end
			helpers.assert_eq(w.state.SECTION_DELAYS.dynamichotstrings.user_code, 0.5)
		end)
	end)

	it("keeps the delays of the other dynamic rules and revokes what was captured", function()
		with_field(function(w)
			w.state.SECTION_DELAYS.dynamichotstrings = { date = 2 }
			local capture = capture_after(w, 0.1)
			helpers.assert_eq(w.keymap.set_user_hotstring_time_activation(0.5), true)
			helpers.assert_eq(w.state.SECTION_DELAYS.dynamichotstrings, { date = 2, user_code = 0.5 })
			helpers.assert_eq(w.keymap.owns_user_hotstring(capture), false)
		end)
	end)

	it("gates the capture and the dynamic rules on that exact delay", function()
		with_field(function(w)
			w.keymap.set_user_hotstring_time_activation(0.5)
			helpers.assert_eq(capture_after(w, 0.3) ~= nil, true)
			helpers.assert_eq(capture_after(w, 0.7), nil)
			helpers.assert_eq(w.keymap.dynamic_rule_within_delay("user_code", 0.3), true)
			helpers.assert_eq(w.keymap.dynamic_rule_within_delay("user_code", 0.7), false)
		end)
	end)

	it("does not count a delay before any key was typed", function()
		with_field(function(w)
			w.keymap.set_user_hotstring_time_activation(0.5)
			w.state.buffer = ";x"
			helpers.assert_eq(w.keymap.capture_user_hotstring(RULE) ~= nil, true)
		end)
	end)
end)

helpers.describe("programmable capture refusals", function()
	it("needs the suffix at the end of the typed text", function()
		with_field(function(w)
			w.state.buffer = ";y"
			helpers.assert_eq(w.keymap.capture_user_hotstring(RULE), nil)
			w.state.buffer = "a;x"
			helpers.assert_eq(w.keymap.capture_user_hotstring(RULE).buffer, "a;x")
			w.utils.capture_text_destination = function() return nil end
			helpers.assert_eq(w.keymap.capture_user_hotstring(RULE), nil)
		end)
	end)

	it("leaves the magic key to a registered hotstring that owns it", function()
		with_field(function(w)
			w.state.buffer = ";x"
			local Expander = require("hotstrings.engine.expander.expander")
			local original, resolution = Expander.resolve_magic_action, nil
			Expander.resolve_magic_action = function() return resolution end
			local seen = {}
			for index, answer in ipairs({ false, { attempts = {} }, { attempts = { "mapping" } } }) do
				resolution = answer or nil
				seen[index] = { w.keymap.has_registered_magic_action(";x"),
					w.keymap.capture_user_hotstring(RULE) ~= nil }
			end
			Expander.resolve_magic_action = original
			helpers.assert_eq(seen, { { false, true }, { false, true }, { true, false } })
		end)
	end)
end)

helpers.describe("programmable ownership", function()
	it("holds until any one thing about the input changes", function()
		with_field(function(w)
			local owns = w.keymap.owns_user_hotstring
			local capture = capture_after(w, 0.1)
			helpers.assert_eq(owns(capture), true)
			helpers.assert_eq(owns("capture"), false)
			for _, field in ipairs({ "lifecycle", "input", "epoch", "buffer", "magic" }) do
				local other = {}
				for key, value in pairs(capture) do other[key] = value end
				other[field] = {}
				helpers.assert_eq(owns(other), false, field)
			end
			w.owned = false
			helpers.assert_eq(owns(capture), false)
			w.owned, w.admission = true, false
			helpers.assert_eq(owns(capture), false)
			w.admission, w.state.processing_paused = true, true
			helpers.assert_eq(owns(capture), false)
		end)
	end)

	it("asks the native field last, and checks the input again after it", function()
		with_field(function(w)
			local owns = w.keymap.owns_user_hotstring_publication
			local capture = capture_after(w, 0.1)
			helpers.assert_eq(owns(capture), true)
			w.owned = false
			helpers.assert_eq(owns(capture), false)
			w.utils.owns_text_destination = function()
				w.group_off = true
				return true
			end
			helpers.assert_eq(owns(capture), false)
		end)
	end)
end)
