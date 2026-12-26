--- tests/unit/hotstrings/engine/template/test_french_typography.lua

--- ==============================================================================
--- MODULE: Hotstring Template French Typography
--- DESCRIPTION:
--- Where the French typography filter puts its no-break spaces, guillemets and
--- curly apostrophes, and where it leaves a text as written.
--- ==============================================================================

local helpers = require("tests.helpers")

local Filters = require("hotstrings.engine.template.filters")

local engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), require("core.fs.engine.file_head").read)

local SPACES = engine.registry.data.french_spaces
local HIGH, COLON, QUOTES, UNIT = SPACES.high, SPACES.colon, SPACES.quotes, SPACES.units

local function typeset(value)
	return Filters.apply(engine.registry, { name = "french_typography" }, value, { lang = "fr" })
end

local function each(cases)
	for _, case in ipairs(cases) do helpers.assert_eq(typeset(case[1]), case[2], "typography of " .. case[1]) end
end

helpers.describe("template French typography: marks (hotstring-templates)", function()
	helpers.it("spaces a mark that ends a word", function()
		each({
			{ "a:", "a" .. COLON .. ":" }, { "a: b", "a" .. COLON .. ": b" }, { "a:\nb", "a" .. COLON .. ":\nb" },
			{ "a:\rb", "a" .. COLON .. ":\rb" }, { "a:\tb", "a" .. COLON .. ":\tb" }, { "a:b", "a:b" },
		})
		for _, space in ipairs({ " ", "\194\160", "\226\128\175", "\226\128\137" }) do
			helpers.assert_eq(typeset("a" .. space .. ":"), "a" .. COLON .. ":", "replaces the space " .. space:byte(1))
		end
	end)

	helpers.it("spaces a doubled mark before any closing sign", function()
		for _, closer in ipairs({ "»", ")", "]", "”", "\"", "’", "'", "…" }) do
			local got = typeset("a!" .. closer)
			helpers.assert_eq(got:sub(1, #("a" .. HIGH .. "!")), "a" .. HIGH .. "!", "before " .. closer)
		end
		each({ { "a!x", "a!x" }, { "a?!", "a" .. HIGH .. "?!" } })
	end)

	helpers.it("adds no space at a line start, after an opener or after a space run alone", function()
		each({ { "!", "!" }, { " !", " !" }, { "x\n!", "x\n!" }, { "x\r!", "x\r!" }, { "(!)", "(!)" }, { "[?]", "[?]" },
			{ "¿?", "¿?" }, { "¡!", "¡!" } })
	end)
end)

helpers.describe("template French typography: quotes and units (hotstring-templates)", function()
	helpers.it("pairs the straight quotes of each line", function()
		local function quoted(word) return "«" .. QUOTES .. word .. QUOTES .. "»" end
		each({
			{ "\"a\"", quoted("a") }, { "\"a\" \"b\"", quoted("a") .. " " .. quoted("b") },
			{ "x\n\"a\"", "x\n" .. quoted("a") }, { "\"a\"\n\"b\"", quoted("a") .. "\n" .. quoted("b") },
			{ "\"a", "\"a" },
		})
	end)

	helpers.it("curls an apostrophe between two letters only", function()
		each({ { "l'a", "l’a" }, { "xl'ab", "xl’ab" }, { "a' b", "a' b" }, { "l'1", "l'1" }, { "'a'", "'a'" } })
	end)

	helpers.it("joins a unit to the number before it", function()
		for _, unit in ipairs({ "%", "€", "$", "£", "¥", "‰", "°" }) do
			helpers.assert_eq(typeset("x5 " .. unit), "x5" .. UNIT .. unit, "unit " .. unit)
		end
		each({ { "a %", "a %" } })
	end)
end)
