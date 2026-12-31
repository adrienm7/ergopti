--- tests/unit/hotstrings/engine/matcher/instance/test_cascade_edits.lua

--- ==============================================================================
--- MODULE: The Net Edit of a Cascade (shared)
--- DESCRIPTION:
--- When a chain may start, what it erases and reports, and the delay each of
--- its steps submits to the driver's gate.
--- ==============================================================================

local helpers = require("tests.helpers")
local Drive = require("tests.support.hotstrings.matcher_drive")

local auto, ending, NBSP = Drive.auto, Drive.ending, Drive.NBSP

local CHAIN = { cascade_max_arrows = 3 }

helpers.describe("shared.matcher: which first expansion may chain", function()
	local function chained(fields, options)
		local engine = Drive.engine({ auto("ab", "c", fields), auto("qc", "Z") })
		return Drive.type(engine, "qab", options or CHAIN).replacement
	end

	helpers.it("chains plain text only", function()
		helpers.assert_eq(chained(), "Z")
		for _, fields in ipairs({ { is_private = true }, { has_key_tokens = true }, { action = "open" },
			{ template = {} }, { final_result = true } }) do
			helpers.assert_eq(chained(fields), "c")
		end
	end)

	helpers.it("refuses an arrow bound out of range and says so", function()
		local lines = Drive.logged(function()
			helpers.assert_eq(chained(nil, { cascade_max_arrows = 11 }), "c")
		end)
		local errors = {}
		for _, line in ipairs(lines) do
			if line.level == "error" then errors[#errors + 1] = line.text end
		end
		helpers.assert_eq(#errors, 1)
		helpers.assert_contains(errors[1], "max_arrows must be a whole number from 1 to 10, got 11")
	end)
end)

helpers.describe("shared.matcher: what the chain erases and reports", function()
	helpers.it("erases exactly what an end-character step reaches", function()
		local engine = Drive.engine({ ending("ab", "cd"), ending("cd", "ef") })
		local result = Drive.type(engine, "z cd ab ", CHAIN)
		helpers.assert_eq(result.replacement, "ef")
		helpers.assert_eq(result.backspace_count, 3)
		helpers.assert_eq(engine:current_buffer(), "z ef ef ")
	end)

	helpers.it("keeps the catalogue's spelling when nothing further left is erased", function()
		local engine = Drive.engine({ auto("ab", "c"), auto("c", "d") })
		local result = Drive.type(engine, "AB", CHAIN)
		helpers.assert_eq(result.trigger, "ab")
		helpers.assert_eq(result.typed_trigger, "AB")
		helpers.assert_eq(result.cascade_steps, 2)
	end)

	helpers.it("names all the typed text it erased, without the end character", function()
		local engine = Drive.engine({ ending("ab", "c"), ending("q c", "Z") })
		local result = Drive.type(engine, "q ab ", CHAIN)
		helpers.assert_eq(result.typed_trigger, "q ab")
		helpers.assert_eq(result.trigger, "q ab")
		helpers.assert_eq(result.backspace_count, 5)
	end)

	helpers.it("chains over a no-break space before a semicolon", function()
		local engine = Drive.engine({ ending("ab", "cd" .. NBSP), ending("cd", "ef") })
		local result = Drive.type(engine, "z ab;", CHAIN)
		helpers.assert_eq(result.replacement, "ef")
		helpers.assert_eq(result.backspace_count, 3)
	end)
end)

helpers.describe("shared.matcher: the delay each step submits", function()
	--- Types each character at its time and returns the gaps the gate received.
	local function gaps(engine, keys)
		local seen = {}
		local options = { cascade_max_arrows = 3, cascade_gate = function(step)
			seen[#seen + 1] = step.expander_gap_ms or "untimed"
			return true
		end }
		for _, key in ipairs(keys) do
			options.typed_at_ms = key[2]
			local result = Drive.key(engine, key[1], options)
			if result then engine:apply_expansion(result) end
		end
		return table.concat(seen, " ")
	end

	helpers.it("measures an immediate step from the letter before its last", function()
		local engine = Drive.engine({ auto("ab", "c"), auto("xc", "y") })
		helpers.assert_eq(gaps(engine, { { "x", 100 }, { "a", 200 }, { "b", 500 } }), "400")
	end)

	helpers.it("measures an end step from the letter before the end character", function()
		local engine = Drive.engine({ ending("ab", ""), ending("q", "y") })
		helpers.assert_eq(gaps(engine, { { "q", 100 }, { "a", 200 }, { "b", 300 }, { " ", 900 } }), "800")
	end)

	helpers.it("measures on the times of the text typed since a reset", function()
		local engine = Drive.engine({ auto("ab", "c"), auto("xc", "y") })
		gaps(engine, { { "m", 1 }, { "n", 2 }, { "o", 3 } })
		engine:reset()
		helpers.assert_eq(gaps(engine, { { "x", 100 }, { "a", 200 }, { "b", 500 } }), "400")
	end)
end)
