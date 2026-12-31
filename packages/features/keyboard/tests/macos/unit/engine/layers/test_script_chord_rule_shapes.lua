--- tests/unit/keyboard/engine/layers/test_script_chord_rule_shapes.lua

--- ==============================================================================
--- MODULE: Script Chord Rule Shapes (macOS)
--- DESCRIPTION:
--- The exact Karabiner rules of the script chords, and what making them a
--- sequence changes in the rules around them. A wrong modifier or condition
--- here pauses Ergopti while its user types, or leaves the pause chord dead.
---
--- COVERAGE:
--- 1. The running and paused rules, whole.
--- 2. Which manipulators end the sequence, and which are left as they are.
--- 3. The rule that ends it on any other key.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local HOLDER = "ke_held_right_command"
local SEQUENCE = HOLDER .. "_sequence"
-- The function key each chord becomes, by the Karabiner key of its slot.
local SENTINELS = { delete_forward = "f18", delete_or_backspace = "f14", return_or_enter = "f13", escape = "f15" }
local EVERY_SLOT = { script_altgr_enter = true, script_altgr_backspace = true, script_altgr_delete = true,
	script_altgr_escape = true }

--- Loads the rules over the shipped files.
local function with_rules(scenario)
	Recorded.with("keyboard.engine.layers.script_chord_rules", {
		["core.fs.engine.paths"] = { shared = function(rel) return helpers.shared(rel) end },
	}, scenario)
end

local function set(name, value) return { set_variable = { name = name, value = value } } end

--- The event that types a chord's sentinel.
local function sentinel(key) return { key_code = SENTINELS[key], modifiers = { "left_control", "left_shift" } } end

--- What each slot reads, as { key, extra modifier or nil }, in rule order.
local ROWS = {
	{ "delete_forward", { "delete_forward" }, { "delete_or_backspace", "fn" } },
	{ "return_or_enter", { "return_or_enter" } }, { "delete_or_backspace", { "delete_or_backspace" } },
	{ "escape", { "escape" } },
}





-- =============================
-- =============================
-- ======= 1/ The chords =======
-- =============================
-- =============================

helpers.describe("Script chord rules, whole", function()
	--- Every rule of a set, built from the table above.
	local function expected(description, mandatory, conditions, events)
		local rules = {}
		for index, row in ipairs(ROWS) do
			local manipulators = {}
			for position = 2, #row do
				local modifiers, required = { optional = { "any" } }, {}
				required[1] = mandatory
				required[#required + 1] = row[position][2]
				if #required > 0 then modifiers.mandatory = required end
				manipulators[position - 1] = { type = "basic", from = { key_code = row[position][1], modifiers = modifiers },
					conditions = conditions, to = events(row[1]) }
			end
			rules[index] = { description = description .. row[1] .. " → " .. SENTINELS[row[1]], manipulators = manipulators }
		end
		return rules
	end

	helpers.it("reads right Command then the key while the app runs", function()
		with_rules(function(rules)
			helpers.assert_eq(rules.running({ normal = EVERY_SLOT, paused = {} }, HOLDER),
				expected("Script control: physical rcmd + ", nil,
					{ { type = "variable_if", name = HOLDER, value = 1 }, { type = "variable_if", name = SEQUENCE, value = 1 } },
					function(key) return { set(SEQUENCE, 0), sentinel(key) } end))
			helpers.assert_eq(rules.running({ normal = {}, paused = EVERY_SLOT }, HOLDER), {})
			helpers.assert_eq(rules.HOLDER_KEY, "right_command")
		end)
	end)

	helpers.it("reads the real Option key while Ergopti is paused", function()
		with_rules(function(rules)
			helpers.assert_eq(rules.paused({ normal = {}, paused = EVERY_SLOT }),
				expected("Paused script control: option + ", "option", nil, function(key) return { sentinel(key) } end))
			helpers.assert_eq(rules.paused({ normal = EVERY_SLOT, paused = {} }), {})
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ The sequence =======
-- ===============================
-- ===============================

helpers.describe("Script chord sequence over the deployed rules", function()
	helpers.it("lowers the sequence at another key, and leaves fn, chords and other types alone", function()
		local ends = set(SEQUENCE, 0)
		local cases = {
			{ why = "a key", manipulator = { type = "basic", from = { key_code = "a" }, to = { { key_code = "b" } } },
				to = { ends, { key_code = "b" } } },
			{ why = "a key that sends nothing", manipulator = { type = "basic", from = { key_code = "a" } }, to = { ends } },
			{ why = "a manipulator without its key", manipulator = { type = "basic", to = { { key_code = "b" } } },
				to = { ends, { key_code = "b" } } },
			{ why = "a mouse button", manipulator = { type = "basic", from = { pointing_button = "button4" }, to = {} },
				to = { ends } },
			{ why = "a key raising the sequence", to = { ends, set(SEQUENCE, 1) },
				manipulator = { type = "basic", from = { key_code = "a" }, to = { set(SEQUENCE, 1) } } },
			{ why = "a key lowering another variable", to = { ends, set("other", 0) },
				manipulator = { type = "basic", from = { key_code = "a" }, to = { set("other", 0) } } },
			{ why = "a key releasing the holder", to = { ends, set(HOLDER, 0) },
				manipulator = { type = "basic", from = { key_code = "a" }, to = { set(HOLDER, 0) } } },
			{ why = "fn alone", manipulator = { type = "basic", from = { key_code = "fn" }, to = { { key_code = "fn" } } },
				to = { { key_code = "fn" } } },
			{ why = "a chord that already lowers it", to = { ends, sentinel("escape") },
				manipulator = { type = "basic", from = { key_code = "escape" }, to = { ends, sentinel("escape") } } },
			{ why = "a mouse motion", manipulator = { type = "mouse_motion_to_scroll", from = {}, to = {} }, to = {} },
		}
		for _, case in ipairs(cases) do
			with_rules(function(rules)
				rules.apply_sequence({ { manipulators = { case.manipulator } } }, HOLDER)
				helpers.assert_eq(case.manipulator.to, case.to, case.why)
				helpers.assert_nil(case.manipulator.to_after_key_up, case.why)
			end)
		end
	end)

	helpers.it("raises the sequence with the holder and lowers it at its release", function()
		with_rules(function(rules)
			local released = { set(HOLDER, 0) }
			local holder = { type = "basic", from = { key_code = "right_command" },
				to = { set(HOLDER, 1), { key_code = "right_option" } }, to_after_key_up = released }
			rules.apply_sequence({ { manipulators = { holder } } }, HOLDER)
			helpers.assert_eq(holder.to, { set(HOLDER, 1), set(SEQUENCE, 1), { key_code = "right_option" } })
			helpers.assert_eq(holder.to_after_key_up, { set(HOLDER, 0), set(SEQUENCE, 0) })
		end)
	end)

	helpers.it("ends it on every other key of the board, which still types", function()
		with_rules(function(rules)
			local deployed = rules.apply_sequence({}, HOLDER)
			local last, codes = deployed[#deployed], {}
			helpers.assert_eq(last.description, rules.SEQUENCE_RULE_DESCRIPTION)
			helpers.assert_eq(last.description, "Script control: another key after physical rcmd ends the chord sequence")
			for index, manipulator in ipairs(last.manipulators) do
				local code = manipulator.from.key_code
				codes[index] = code
				helpers.assert_eq(manipulator, { type = "basic", from = { key_code = code, modifiers = { optional = { "any" } } },
					conditions = { { type = "variable_if", name = SEQUENCE, value = 1 } },
					to = { set(SEQUENCE, 0), { key_code = code } } })
			end
			helpers.assert_true(#codes > 80, "the board's keys")
			local sorted = { table.unpack(codes) }
			table.sort(sorted)
			helpers.assert_eq(codes, sorted, "one regeneration writes the same file as the next")
		end)
	end)
end)
