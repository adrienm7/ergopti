--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_prefix_mappings.lua

--- ==============================================================================
--- MODULE: Dynamic personal prefix mappings
--- DESCRIPTION:
--- The exact hotstrings built from the personal file: which beginning of a value
--- completes it, from which length, under which flags and field name, and that a
--- refused registration is reported without leaving its group context open.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_rules_world")

local PERSONAL = {
	phone_number = "0712345678",
	phone_number_clean = "07 12 34 56 78",
	social_security_number = "1 85 05 78 006 084",
	iban = "FR76 3000 6000 0112",
}
local INTERNATIONAL = "+33712345678"

--- Every registered mapping as "trigger>replacement" lines, in order.
local function mappings(world)
	local out = {}
	for _, call in ipairs(World.calls(world, "add")) do out[#out + 1] = call[1] .. ">" .. call[2] end
	return out
end

local function injected(data, body)
	World.run(function(world, engine)
		World.start(world, engine)
		world.calls = {}
		local ok = engine.inject_data(data, World.MAGIC)
		body(world, ok, engine)
	end)
end

local function list(data, expected)
	injected(data, function(world, ok)
		helpers.assert_eq(ok, true)
		helpers.assert_eq(table.concat(mappings(world), "|"), table.concat(expected, "|"))
	end)
end

helpers.describe("dynamic prefixes: the mappings of a filled personal file", function()
	helpers.it("registers every beginning with its full value", function()
		list(PERSONAL, {
			"07" .. World.MAGIC .. ">0712345678",
			"+3307>" .. INTERNATIONAL,
			"0712>0712345678",
			"+33712>" .. INTERNATIONAL,
			"7123>0712345678",
			"07 12>07 12 34 56 78",
			"18505>1850578006084",
			"1 85 05>1 85 05 78 006 084",
			"FR7630>FR76300060000112",
			"FR76 30>FR76 3000 6000 0112",
		})
	end)

	helpers.it("marks each mapping private, literal and owned by its field", function()
		injected(PERSONAL, function(world)
			local fields = { "phone_number", "phone_number", "phone_number", "phone_number",
				"phone_number", "phone_number_clean", "social_security_number",
				"social_security_number", "iban", "iban" }
			local calls = World.calls(world, "add")
			for index, call in ipairs(calls) do
				local options = call[3]
				helpers.assert_eq(options.field, fields[index])
				helpers.assert_eq(options.is_private, true)
				helpers.assert_eq(options.literal_output, true)
				helpers.assert_eq(options.is_word, true)
				helpers.assert_eq(options.auto_expand, true)
				helpers.assert_eq(options.is_case_sensitive, options.field ~= "iban")
				helpers.assert_eq(options.is_magic_trigger == true, index == 1)
			end
		end)
	end)

	helpers.it("opens the group context, sorts, then closes it", function()
		injected(PERSONAL, function(world)
			local contexts = World.calls(world, "set_group_context")
			helpers.assert_eq(#contexts, 2)
			helpers.assert_eq(contexts[1][1], "dynamichotstrings")
			helpers.assert_eq(contexts[2][1], "nil")
			helpers.assert_eq(#World.calls(world, "sort_mappings"), 1)
			helpers.assert_true(World.logged(world, "info", "Prefix-based dynamic hotstrings registered"))
		end)
	end)

	helpers.it("registers only the sections turned on", function()
		for section, expected in pairs({ phoneprefixes = 4, ssnprefixes = 8, ibanprefixes = 8 }) do
			World.run(function(world, engine)
				World.start(world, engine)
				world.disabled[section] = true
				world.calls = {}
				engine.inject_data(PERSONAL, World.MAGIC)
				helpers.assert_eq(#World.calls(world, "add"), expected)
			end)
		end
		World.run(function(world, engine)
			World.start(world, engine)
			world.keymap.is_section_enabled = nil
			world.calls = {}
			helpers.assert_eq(engine.inject_data(PERSONAL, World.MAGIC), true)
			helpers.assert_eq(#World.calls(world, "add"), 0)
		end)
	end)
end)

helpers.describe("dynamic prefixes: the length each beginning needs", function()
	local magic = World.MAGIC
	helpers.it("registers nothing for one digit and the two short ones from two", function()
		list({ phone_number = "7" }, {})
		list({ phone_number = "71" }, { "71" .. magic .. ">71", "+3371>+3371" })
		list({ phone_number = "712" }, { "71" .. magic .. ">712", "+3371>+33712" })
	end)

	helpers.it("adds the four-character beginnings from four", function()
		list({ phone_number = "7123" }, { "71" .. magic .. ">7123", "+3371>+337123",
			"7123>7123", "+337123>+337123" })
		list({ phone_number = "71234" }, { "71" .. magic .. ">71234", "+3371>+3371234",
			"7123>71234", "+337123>+3371234" })
	end)

	helpers.it("adds the middle beginning from six", function()
		list({ phone_number = "712345" }, { "71" .. magic .. ">712345", "+3371>+33712345",
			"7123>712345", "+337123>+33712345", "1234>712345" })
	end)

	helpers.it("needs five characters of the spaced number", function()
		list({ phone_number_clean = "07 1" }, {})
		list({ phone_number_clean = "07 12" }, { "07 12>07 12" })
	end)

	helpers.it("needs five social security digits and six IBAN characters", function()
		list({ social_security_number = "1850" }, {})
		list({ social_security_number = "18505" }, { "18505>18505" })
		list({ iban = "FR763" }, {})
		list({ iban = "FR7630" }, { "FR7630>FR7630" })
	end)

	helpers.it("keeps the example number to its magic-key mapping", function()
		list({ phone_number = "0600000000", phone_number_clean = "06 00 00 00 00" },
			{ "06" .. magic .. ">0600000000" })
	end)

	helpers.it("reads numbers stored without quotes", function()
		list({ phone_number = 71, phone_number_clean = 12345 }, { "71" .. magic .. ">71",
			"+3371>+3371", "12345>12345" })
		list({ social_security_number = 18505, iban = 123456 },
			{ "18505>18505", "123456>123456" })
	end)

	helpers.it("registers nothing for a personal file that is not a table", function()
		list("oops", {})
		list({}, {})
	end)
end)

helpers.describe("dynamic prefixes: a refused registration", function()
	for _, case in ipairs({
		{ name = "a refused mapping", method = "add", value = function() return false end,
			expected = "prefix mapping registration explicitly refused commitment" },
		{ name = "a keymap without sorting", method = "sort_mappings", value = nil,
			expected = "prefix mapping sort capability is unavailable" },
		{ name = "a refused group context", method = "set_group_context",
			value = function() return false end, expected = "group-context registration" },
		{ name = "a context that will not close", method = "set_group_context",
			value = function(group) return group ~= nil end, expected = "group-context reset" },
	}) do
		helpers.it("fails the injection on " .. case.name, function()
			World.run(function(world, engine)
				World.start(world, engine)
				world.calls = {}
				world.keymap[case.method] = case.value
				helpers.assert_eq(engine.inject_data(PERSONAL, World.MAGIC), false)
				helpers.assert_true(World.logged(world, "error", "prefix registration failed"))
				helpers.assert_eq(#World.calls(world, "log_private"), 0)
			end)
		end)
	end

	helpers.it("closes the group context after a failed mapping and does not sort", function()
		World.run(function(world, engine)
			World.start(world, engine)
			world.keymap.add = function() return false end
			world.calls = {}
			engine.inject_data(PERSONAL, World.MAGIC)
			local contexts = World.calls(world, "set_group_context")
			helpers.assert_eq(contexts[#contexts][1], "nil")
			helpers.assert_eq(#World.calls(world, "sort_mappings"), 0)
		end)
	end)
end)

return true
