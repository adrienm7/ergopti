--- _shared/tests/lua/keyboard/rules/wrap_pair_contract.lua

--- ==============================================================================
--- MODULE: Wrap Pair Contract
--- DESCRIPTION:
--- The symbols of « wrap the selection » (keyboard/engine/wrap_pair): the keys a
--- delimiter is typed with, the user's choices, the menu titles and the reading
--- of a stored parameter.
--- ==============================================================================

local M = {}

local refused = require("tests.lua.keyboard.rules.refusal")

local NBSP, NARROW = "\194\160", "\226\128\175"
local PAIRS = { { left = "(", right = ")" }, { left = "« ", right = " »" }, { left = '"', right = '"' } }

local function register_triggers(helpers, WrapPair)
	helpers.it("types a spaced delimiter bare or with either non-breaking space", function()
		helpers.assert_eq(WrapPair.trigger_keys("« "),
			{ "« ", "«", "«" .. NBSP, "«" .. NARROW })
		helpers.assert_eq(WrapPair.trigger_keys(" »"),
			{ " »", "»", NBSP .. "»", NARROW .. "»" })
		helpers.assert_eq(WrapPair.trigger_keys("("), { "(" }, "a bare symbol is one key")
		helpers.assert_eq(WrapPair.trigger_keys(" "), { " " })
		helpers.assert_eq(WrapPair.trigger_keys(""), {})
	end)

	helpers.it("registers both ends of a pair under their keys, the last winning", function()
		local lookup = {}
		for _, pair in ipairs(PAIRS) do WrapPair.register(lookup, pair) end
		helpers.assert_eq(lookup[")"], { left = "(", right = ")" })
		helpers.assert_eq(lookup["»" ], { left = "« ", right = " »" })
		helpers.assert_eq(lookup[NARROW .. "»"], lookup["«"])
		WrapPair.register(lookup, { left = "(", right = "]" })
		helpers.assert_eq(lookup["("], { left = "(", right = "]" })
	end)
end

local function register_choices(helpers, WrapPair)
	helpers.it("follows the user's choice, else the group's default", function()
		local dash = { left = "-", right = "-", enabled_by_default = false }
		helpers.assert_eq(WrapPair.is_enabled(dash, nil), false)
		helpers.assert_eq(WrapPair.is_enabled(PAIRS[1], {}), true)
		local states = {}
		WrapPair.set_enabled(states, dash, true)
		WrapPair.set_enabled(states, PAIRS[1], false)
		helpers.assert_eq(states, { ["-"] = true, ["("] = false })
		helpers.assert_eq(WrapPair.is_enabled(dash, states), true)
		helpers.assert_eq(WrapPair.is_enabled(PAIRS[1], states), false)
		refused(helpers, function() WrapPair.set_enabled(nil, dash, true) end, "a wrap choice needs its states and a boolean")
		refused(helpers, function() WrapPair.set_enabled({}, dash, "yes") end, "a wrap choice needs its states and a boolean")
		helpers.assert_eq(WrapPair.group_default({ default_enabled = true }), true)
		helpers.assert_eq(WrapPair.group_default({ default_enabled = 1 }), false)
		helpers.assert_eq(WrapPair.group_default(nil), false)
	end)
end

local function register_labels(helpers, WrapPair)
	helpers.it("names a pair and samples a group from its own pairs", function()
		helpers.assert_eq(WrapPair.label(PAIRS[1]), "( … )")
		helpers.assert_eq(WrapPair.label(PAIRS[3]), '"')
		helpers.assert_eq(WrapPair.label({ left = "—", right = "—", show_codepoint = true }), "—  U+2014")
		helpers.assert_eq(WrapPair.group_sample(PAIRS), '( ) « » "')
		helpers.assert_eq(WrapPair.group_sample(nil), "")
		local many = {}
		for index = 1, 9 do many[index] = { left = tostring(index), right = tostring(index) } end
		helpers.assert_eq(WrapPair.group_sample(many), "1 2 3 4 5 6 7 8", "eight symbols at most")
		helpers.assert_eq(WrapPair.group_label("Quotes", PAIRS), 'Quotes  ( ) « » "')
		helpers.assert_eq(WrapPair.group_label("Quotes", {}), "Quotes")
	end)

	helpers.it("lists the catalogue's pairs for the prompt, skipping what is no pair", function()
		helpers.assert_eq(WrapPair.describe({ PAIRS[1], false, { left = 5, right = ")" }, { left = "[" }, PAIRS[2] }),
			"(…)   «…»")
		helpers.assert_eq(WrapPair.describe(nil), "")
	end)
end

local function register_parsing(helpers, WrapPair)
	helpers.it("reads either symbol of a catalogue pair, or a custom pair", function()
		local catalogue = { false, { left = 5 }, PAIRS[1], PAIRS[2], { left = " ", right = " " } }
		for _, value in ipairs({ "(", ")", "  )  " }) do
			helpers.assert_eq({ WrapPair.parse(value, catalogue) }, { "(", ")" }, value)
		end
		helpers.assert_eq({ WrapPair.parse("»", catalogue) }, { "« ", " »" })
		helpers.assert_eq({ WrapPair.parse("ab|cd", catalogue) }, { "ab", "cd" })
		helpers.assert_eq({ WrapPair.parse("<|>", {}) }, { "<", ">" })
		helpers.assert_eq(WrapPair.SEPARATOR, "|")
	end)

	helpers.it("names no pair for anything else", function()
		local catalogue = { PAIRS[1], { left = " ", right = " " } }
		for _, value in ipairs({ "", "   ", "zz", "|a", "a|", "a||b", "|x|y", "a|b|c", "x\n|y", "x|\ry", "|" }) do
			helpers.assert_eq(select("#", WrapPair.parse(value, catalogue)), 2, "two answers: " .. value)
			helpers.assert_eq({ WrapPair.parse(value, catalogue) }, {}, value)
		end
		for _, case in ipairs({ { nil, catalogue }, { 5, catalogue }, { "a|b" }, { "a|b", "list" } }) do
			helpers.assert_eq(select("#", WrapPair.parse(case[1], case[2])), 2)
			helpers.assert_nil((WrapPair.parse(case[1], case[2])))
		end
	end)
end

--- Registers the pair checks.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local WrapPair = require("keyboard.engine.wrap_pair")
	helpers.describe("wrap pairs (shared-wrap-pair)", function()
		register_triggers(helpers, WrapPair)
		register_choices(helpers, WrapPair)
		register_labels(helpers, WrapPair)
		register_parsing(helpers, WrapPair)
	end)
end

return M
