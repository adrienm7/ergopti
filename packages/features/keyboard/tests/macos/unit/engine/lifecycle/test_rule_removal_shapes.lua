--- tests/unit/keyboard/engine/lifecycle/test_rule_removal_shapes.lua

--- ==============================================================================
--- MODULE: Rule Removal, Shapes of karabiner.json
--- DESCRIPTION:
--- Every malformed or unexpected shape of the user's file has its own refusal
--- and changes nothing; every valid value beside the rules is stepped over and
--- kept byte for byte. A decoder that disagrees with the scan stops the removal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.rule_removal_fixture")

local MANAGED = Fixture.MANAGED
local PERSONAL = Fixture.PERSONAL

--- Checks one table of refused files.
--- @param cases table Rows of { content, expected refusal }.
local function assert_refusals(cases)
	for _, case in ipairs(cases) do
		helpers.assert_eq(Fixture.refusal(case[1]), case[2], case[1])
	end
end

helpers.describe("Rule removal names the byte where the JSON breaks", function()
	helpers.it("in an array, an object or a member", function()
		assert_refusals({
			{ '{"k":[1 2]}', "invalid JSON at byte 9: expected ',' or ']'" },
			{ '{"k":[1', "invalid JSON at byte 8: expected ',' or ']'" },
			{ '{"k":[1,]}', "invalid JSON at byte 9: unexpected character" },
			{ "{k:1}", "invalid JSON at byte 2: expected a member name" },
			{ '{"k":1,}', "invalid JSON at byte 8: expected a member name" },
			{ '{"k" 1}', "invalid JSON at byte 6: expected ':'" },
			{ '{"k":1 "j":2}', "invalid JSON at byte 8: expected ',' or '}'" },
			{ '{"k":{}', "invalid JSON at byte 8: expected ',' or '}'" },
		})
	end)

	helpers.it("in a number or a value that is none", function()
		assert_refusals({
			{ "", "invalid JSON at byte 1: unexpected character" },
			{ " \n\t ", "invalid JSON at byte 5: unexpected character" },
			{ '{"k":x}', "invalid JSON at byte 6: unexpected character" },
			{ '{"k":+1}', "invalid JSON at byte 6: unexpected character" },
			{ '{"k":tru}', "invalid JSON at byte 6: unexpected character" },
			{ '{"k":', "invalid JSON at byte 6: unexpected character" },
			{ '{"k":-}', "invalid JSON at byte 6: invalid number" },
			{ '{"k":-x}', "invalid JSON at byte 6: invalid number" },
			{ '{"k":01}', "invalid JSON at byte 7: expected ',' or '}'" },
			{ '{"k":1.}', "invalid JSON at byte 7: expected ',' or '}'" },
			{ '{"k":1e}', "invalid JSON at byte 7: expected ',' or '}'" },
		})
	end)

	helpers.it("after the document", function()
		assert_refusals({
			{ "{}x", "invalid JSON at byte 3: trailing content" },
			{ "{}  {}", "invalid JSON at byte 3: trailing content" },
			{ Fixture.document("") .. "]", "invalid JSON at byte 54: trailing content" },
		})
	end)

	helpers.it("reports nesting too deep to follow instead of raising", function()
		local detail = Fixture.refusal('{"k":' .. string.rep("[", 250000))
		helpers.assert_eq(detail:sub(1, 26), "managed-rule scan raised: ")
		helpers.assert_contains(detail, "stack overflow")
	end)
end)

helpers.describe("Rule removal names the member that has the wrong shape", function()
	helpers.it("at the root and in the profiles", function()
		assert_refusals({
			{ "[1]", "karabiner.json must be a JSON object" },
			{ '"text"', "karabiner.json must be a JSON object" },
			{ "null", "karabiner.json must be a JSON object" },
			{ '{"profiles":{}}', "profiles must be an array" },
			{ '{"profiles":"none"}', "profiles must be an array" },
			{ '{"profiles":[],"profiles":[]}', "duplicate 'profiles' member in the root object" },
			{ '{"profiles":[{},7]}', "profile 2 must be an object" },
		})
	end)

	helpers.it("in the complex modifications and the rules", function()
		assert_refusals({
			{ '{"profiles":[{},{"complex_modifications":[]}]}',
				"profile 2 complex_modifications must be an object" },
			{ '{"profiles":[{"complex_modifications":{},"complex_modifications":{}}]}',
				"duplicate 'complex_modifications' member in profile 1" },
			{ '{"profiles":[{"complex_modifications":{"rules":{}}}]}',
				"profile 1 complex_modifications.rules must be an array" },
			{ '{"profiles":[{"complex_modifications":{"rules":[],"rules":[]}}]}',
				"duplicate 'rules' member in profile 1 complex_modifications" },
			{ Fixture.document(MANAGED .. ',"text"'), "profile 1 rule 2 must be an object" },
		})
	end)

	helpers.it("refuses a content that is not text", function()
		Fixture.with_removal({}, function(env)
			for _, content in ipairs({ 42, {}, false }) do
				local stripped, reason = env.Removal.strip_managed_rules(content)
				helpers.assert_nil(stripped)
				helpers.assert_eq(reason, "karabiner.json content must be a string")
			end
		end)
	end)
end)

helpers.describe("Rule removal steps over every valid value", function()
	helpers.it("keeps each value written before the rules", function()
		for _, value in ipairs({
			"0", "-0", "-1", "-10", "10", "1.25", "1e5", "1E+5", "-1.5e-10",
			"true", "false", "null", '""', '"a"', "{}", "{ }", "[]", "[ ]",
			"[ 1 ,\r\n\t2 ]", '{ "a" : 1 ,\r\n\t"b" : {} }',
		}) do
			local member = '"k" :\t' .. value .. "\r\n,"
			Fixture.accept(Fixture.document(MANAGED, member), Fixture.document("", member), 1)
		end
	end)

	helpers.it("answers « unchanged » where there is no rule to look at", function()
		for _, content in ipairs({
			"{}", " { } \r\n\t", '{"profiles":[]}', '{"profiles":[{}]}',
			'{"profiles":[{"complex_modifications":{}}]}', Fixture.document(""),
			Fixture.document(PERSONAL),
		}) do
			Fixture.accept(content, content, 0)
		end
	end)

	helpers.it("keeps the separators of the rules that stay", function()
		local other = '{"description":"Other"}'
		for _, case in ipairs({
			{ " " .. MANAGED .. " , " .. PERSONAL .. " ", " " .. PERSONAL .. " " },
			{ " " .. PERSONAL .. " , " .. MANAGED .. "\n", " " .. PERSONAL .. "\n" },
			{ PERSONAL .. " ,\t" .. MANAGED .. " , " .. other, PERSONAL .. " ,\t" .. other },
			{ "\n" .. MANAGED .. "\n", "\n" },
		}) do
			Fixture.accept(Fixture.document(case[1]), Fixture.document(case[2]), 1)
		end
	end)

	helpers.it("cleans any number of profiles and leaves an empty one alone", function()
		local function profiles(count, rules)
			local texts = {}
			for index = 1, count do
				texts[index] = string.format('{"name":"%d","complex_modifications":{"rules":[%s]}}', index, rules)
			end
			texts[count + 1] = '{"complex_modifications":{"rules":[]}}'
			return '{"profiles":[' .. table.concat(texts, ",") .. "]}"
		end
		for count = 1, 10 do
			Fixture.accept(profiles(count, MANAGED .. "," .. PERSONAL), profiles(count, PERSONAL), count)
		end
	end)
end)

--- Decodes like the native decoder, which refuses some texts by returning nil
--- (nesting beyond its limit, for one).
--- @param refused function fn(text) -> boolean.
--- @return table options
local function decoder_refusing(refused)
	return { decode = function(text, real)
		if refused(text) then return nil end
		return real(text)
	end }
end

helpers.describe("Rule removal trusts no result the decoder disagrees with", function()
	local original = Fixture.document(MANAGED .. "," .. PERSONAL)
	local stripped = Fixture.document(PERSONAL)
	local NO_VALUE = " does not decode: native JSON decoder returned no value."

	helpers.it("names the text the decoder refused", function()
		for refused, label in pairs({
			[PERSONAL] = "profile 1 rule 2",
			[original] = "the original karabiner.json",
			[stripped] = "the stripped karabiner.json",
		}) do
			helpers.assert_eq(Fixture.refusal(original, decoder_refusing(function(text)
				return text == refused
			end)), label .. NO_VALUE)
		end
	end)

	helpers.it("refuses a result that is not the original minus the marked rules", function()
		helpers.assert_eq(Fixture.refusal(original, { decode = function(text, real)
			local value = real(text)
			if text == stripped then value.profiles[1].complex_modifications.rules = {} end
			return value
		end }), "the stripped document differs beyond the selected rules")
	end)

	helpers.it("needs no decoding of the whole file when nothing is marked", function()
		Fixture.accept(stripped, stripped, 0, decoder_refusing(function(text) return text == stripped end))
	end)
end)
