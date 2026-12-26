--- tests/unit/keyboard/engine/generator/test_tap_dance_graph.lua

--- ==============================================================================
--- MODULE: The Generated Tap-Dance Rules
--- DESCRIPTION:
--- What the deployed rule graph of a dance carries: the thresholds the field
--- check reads, variables scoped to the lease, and nothing for a key without one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.tap_dance_rig")
local FIELDS = require("keyboard.engine.runtime.defaults").tap_dance_fields
local engine_of, typed, tap, TERM_MS = Rig.engine_of, Rig.typed, Rig.tap, Rig.TERM_MS

local DOUBLE, AFTER_ONE = FIELDS.taps[2], FIELDS.holds[2]

helpers.describe("the generated tap-dance rules", function()
	helpers.it("tap-dance-graph the field check accepts the deployed thresholds, the lone tap window included", function()
		local engine = engine_of({ left_shift = { tap = "tap_1", hold = "hold_1", [DOUBLE] = "tap_2",
			[AFTER_ONE] = "hold_1" } }, { "left_shift" }, 500)
		local Check = require("diagnostics.engine.field_check.tap_hold_thresholds")
		local result = Check.compare({ profiles = { { complex_modifications = { rules = engine.rules } } } },
			{ left_shift = { id = "left_shift", ms = Rig.Generator.last_tap_timeouts().left_shift, term_ms = TERM_MS } },
			require("keyboard.adapters.karabiner.lease_contract").MANAGED_TAG_LABEL)
		helpers.assert_eq(result, { checked = 2, mismatches = {} })
		helpers.assert_eq(Rig.Generator.last_tap_waits(), { left_shift = 2 * TERM_MS })
	end)

	helpers.it("tap-dance-graph a key without a slot is generated as before", function()
		local with = engine_of({ left_shift = { tap = "tap_1", hold = "hold_1" } }, { "left_shift" })
		local without = engine_of({ left_shift = { tap = "tap_1", hold = "hold_1", [DOUBLE] = "none" } }, { "left_shift" })
		helpers.assert_eq(without.rules, with.rules)
		tap(with, "left_shift", 80)
		helpers.assert_eq(typed(with), { "1" }, "its tap runs at the release")
	end)

	helpers.it("tap-dance-graph every variable, in expressions too, belongs to the lease", function()
		local engine = engine_of({ left_shift = { tap = "tap_1", hold = "hold_1", [DOUBLE] = "tap_2" } }, { "left_shift" })
		local expressions = 0
		local function walk(value)
			if type(value) ~= "table" then return end
			for _, text in ipairs({ value.name or "", value.expression or "" }) do
				if type(text) == "string" then
					for name in text:gmatch("[%w_]*ke_held_[%w_]*") do
						helpers.assert_true(name:match("^ergopti_ke_held_.*_" .. Rig.TOKEN .. "$") ~= nil, name)
						if text == value.expression then expressions = expressions + 1 end
					end
				end
			end
			for _, nested in pairs(value) do walk(nested) end
		end
		walk(engine.rules)
		helpers.assert_true(expressions > 0)
	end)
end)
