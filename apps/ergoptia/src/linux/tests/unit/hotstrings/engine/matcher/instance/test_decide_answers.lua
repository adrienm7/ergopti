--- tests/unit/hotstrings/engine/matcher/instance/test_decide_answers.lua

--- ==============================================================================
--- MODULE: What the Pure Matcher Answers (shared)
--- DESCRIPTION:
--- The answers of decide, mapping_fires, best_match_at and final_end_outranks,
--- which a driver with its own buffer calls directly: refusals, mismatched
--- arguments and the second value a caller reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("hotstrings.engine.matcher")
local SuffixIndex = require("hotstrings.engine.matcher.suffix_index")
local Drive = require("tests.support.hotstrings.matcher_drive")

local function rule(fields)
	local mapping = { trigger = "ab", trigger_folded = "ab", tlen = 2, match_mode = "exact",
		replacement = "X", is_word = false, auto_expand = true, priority = 0 }
	for key, value in pairs(fields or {}) do mapping[key] = value end
	return mapping
end

--- Both values of decide, which must be nil or a text and a boolean.
local function decided(expected, noop, ...)
	local eff, is_noop = Engine.decide(...)
	helpers.assert_eq(eff, expected)
	helpers.assert_eq(is_noop, noop)
end

helpers.describe("shared.matcher.decide: the answer and whether it changes nothing", function()
	helpers.it("answers a plain refusal to arguments of the wrong kind", function()
		decided(nil, false, nil, "X", "ab", nil, true)
		decided(nil, false, rule({ match_mode = "fold", trigger_folded = "" }), "X", nil, nil, true)
		decided(nil, false, rule(), 42, "ab", nil, true)
	end)

	helpers.it("answers a plain refusal to a mismatch or a blocked word start", function()
		decided(nil, false, rule(), "X", "cd", nil, true)
		decided(nil, false, rule({ is_word = true }), "X", "ab", nil, false)
		decided(nil, false, rule({ is_word = true }), "X", "ab", "z", true)
		decided("X", false, rule({ is_word = true }), "X", "ab", " ", false)
	end)

	helpers.it("refuses a rule without a match mode and says so in the log", function()
		local lines = Drive.logged(function()
			decided(nil, false, rule({ match_mode = false }), "X", "ab", nil, true)
			decided(nil, false, rule({ match_mode = "loose" }), "X", "AB", nil, true)
		end)
		helpers.assert_eq(#lines, 2)
		helpers.assert_eq(lines[1].level, "error")
		helpers.assert_contains(lines[1].text, "mapping 'ab' has no match_mode")
	end)

	helpers.it("never takes a shifted punctuation for a casing of a conforming trigger", function()
		local comma = rule({ trigger = ",", match_mode = "conform", tlen = 1 })
		decided(nil, false, comma, "X", Drive.NNBSP .. ":", nil, true)
		decided("X", false, comma, "X", ",", nil, true)
	end)
end)

helpers.describe("shared.matcher: the module functions on a driver's own buffer", function()
	local cps = { "a", "b" }

	helpers.it("answers nothing to arguments it cannot read", function()
		helpers.assert_nil(Engine.mapping_fires(nil, cps, 2, true))
		helpers.assert_nil(Engine.mapping_fires(rule(), nil, 2, true))
		helpers.assert_nil(Engine.mapping_fires(rule({ tlen = false }), cps, 2, true))
		helpers.assert_nil(Engine.mapping_fires(rule(), cps, nil, true))
		helpers.assert_nil(Engine.best_match_at(nil, {}, 2, true, true))
		helpers.assert_nil(Engine.best_match_at(cps, nil, 2, true, true))
		helpers.assert_nil(Engine.best_match_at(cps, { b = { rule() } }, nil, true, true))
		helpers.assert_nil(Engine.best_match_at(cps, { b = { rule() } }, "2", true, true))
		helpers.assert_eq(Engine.final_end_outranks(cps, {}, 2, true, rule()), false)
	end)

	helpers.it("indexes a published bucket once, however many keys ask for it", function()
		local built, new = 0, SuffixIndex.new
		SuffixIndex.new = function(...)
			built = built + 1
			return new(...)
		end
		local buckets = { b = { rule() } }
		local ok, err = pcall(function()
			for _ = 1, 3 do helpers.assert_not_nil(Engine.best_match_at(cps, buckets, 2, true, true)) end
		end)
		SuffixIndex.new = new
		assert(ok, err)
		helpers.assert_eq(built, 1)
	end)

	helpers.it("names the magic key", function()
		helpers.assert_eq(Engine.MAGIC_KEY_CHAR, "★")
	end)
end)
