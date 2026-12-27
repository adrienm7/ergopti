--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_historical.lua

--- ==============================================================================
--- MODULE: The Rules Older Releases Deployed
--- DESCRIPTION:
--- An older release's rules are removed from karabiner.json only when they are
--- proven ours, against a graph rebuilt as that release wrote it: its script
--- chords, running and paused, and the facts the proof reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local key, when = RuleBench.key, RuleBench.when

-- The key pressed with the holder, and the sentinel it sent.
local CHORDS = { { "delete_or_backspace", "f14" }, { "return_or_enter", "f13" }, { "escape", "f15" } }

helpers.describe("the script chords of older releases", function()
	local _, historical = RuleBench.new():rules({})

	helpers.it("ran under the physical right Command, then paused under Option", function()
		helpers.assert_eq(#historical, 2 * #CHORDS)
		for index, chord in ipairs(CHORDS) do
			local sent = { key(chord[2], "left_control", "left_shift") }
			helpers.assert_eq(historical[index], {
				description = "Script control: physical rcmd + " .. chord[1] .. " → " .. chord[2],
				manipulators = { { type = "basic", from = { key_code = chord[1], modifiers = { optional = { "any" } } },
					conditions = { when("ke_held_right_command", 1) }, to = sent } },
			})
			helpers.assert_eq(historical[#CHORDS + index], {
				description = "Paused script control: option + " .. chord[1] .. " → " .. chord[2],
				manipulators = { { type = "basic",
					from = { key_code = chord[1], modifiers = { mandatory = { "option" }, optional = { "any" } } }, to = sent } },
			})
		end
	end)

	helpers.it("are handed to the proof with the physical log's path", function()
		local _, _, _, context = RuleBench.new():build({})
		helpers.assert_eq(context.physical_log_path, "/Users/O'Brien/config/metrics/karabiner_kc.log")
		helpers.assert_eq(context.script_control_slots, {
			{ from_key = "delete_or_backspace", sentinel = "f14", slot_label = "backspace" },
			{ from_key = "return_or_enter", sentinel = "f13", slot_label = "return" },
			{ from_key = "escape", sentinel = "f15", slot_label = "escape" },
		})
	end)
end)

helpers.describe("the layer and CapsWord anchors of older releases", function()
	local LAYER = { description = "Old layer", manipulators = { { type = "basic", from = { key_code = "h" },
		to = { key("left_arrow"), key("f19") } } } }
	local COMBOS = { description = "Old combos", manipulators = { { type = "basic", from = { key_code = "a" },
		to = { key("b"), key("f19"), key("c") } } } }

	helpers.it("the generated graph loses its exit signals, the old layer file is kept whole", function()
		COMBOS.manipulators[1].to_after_key_up = { key("f19") }
		local _, historical = RuleBench.new({ ["legacy_layer_keys.json"] = LAYER, ["combos.json"] = COMBOS }):rules({})
		helpers.assert_eq(historical[4], LAYER)
		helpers.assert_eq(historical[5].manipulators[1].to, { key("b"), key("c") })
		helpers.assert_eq(historical[5].manipulators[1].to_after_key_up, {})
	end)
end)
