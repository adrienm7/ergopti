--- tests/unit/hotstrings/engine/template/test_letters_and_words.lua

--- ==============================================================================
--- MODULE: Hotstring Template Letter And Word Filters
--- DESCRIPTION:
--- What a filter types from a text: sentence case, the programming cases, the
--- accents, the text between two markers, a word or a cut that is not there.
--- ==============================================================================

local helpers = require("tests.helpers")

local Filters = require("hotstrings.engine.template.filters")

local engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"))

--- Applies one filter node to a text.
local function apply(name, value, node)
	local filter = { name = name }
	for key, field in pairs(node or {}) do filter[key] = field end
	return Filters.apply(engine.registry, filter, value, { lang = "en" })
end

--- The text a template types when the clipboard holds a value.
local function typed(template, clipboard)
	local result = engine.render(engine.compile(template), { os = "linux", provider = function() return clipboard end })
	helpers.assert_eq(result.reason, nil, template)
	return result.ops[1] and result.ops[1].text or ""
end

helpers.describe("template filters: letters (hotstring-templates)", function()
	helpers.it("starts a sentence after each sentence mark", function()
		for _, mark in ipairs({ ".", "!", "?", "…" }) do
			helpers.assert_eq(apply("sentence", "one" .. mark .. " two"), "One" .. mark .. " Two")
		end
	end)

	helpers.it("splits words at every end of a separator range", function()
		local separators = { "/", ":", "@", "[", "`", "{", "\194\169", "«", "\194\182", "¸", "»", "¿", "×", "÷",
			"\226\128\128", "\226\129\175", "\227\128\128", "\227\128\132", "\227\128\136", "\227\128\160", "\239\187\191" }
		for _, separator in ipairs(separators) do
			helpers.assert_eq(apply("snake", "a" .. separator .. "b"), "a_b", "separator " .. separator:byte(1, -1))
		end
	end)

	helpers.it("starts a word at a final capital", function()
		helpers.assert_eq(apply("snake", "getX"), "get_x")
		helpers.assert_eq(apply("kebab", "HTTPServer"), "http-server")
		helpers.assert_eq(apply("camel", "get X"), "getX")
	end)

	helpers.it("drops every combining accent and cases a ligature from the next letter", function()
		helpers.assert_eq(apply("unaccent", "a\204\128b\205\175c"), "abc")
		helpers.assert_eq(apply("unaccent", "ŒaB"), "OeaB")
		helpers.assert_eq(apply("unaccent", "ŒA"), "OEA")
	end)

	helpers.it("capitalises the first letter only, and nothing of an empty text", function()
		helpers.assert_eq(apply("capitalize", "a"), "A")
		helpers.assert_eq(apply("capitalize", "éa b"), "Éa b")
		helpers.assert_eq(apply("capitalize", ""), "")
	end)
end)

helpers.describe("template filters: cuts (hotstring-templates)", function()
	helpers.it("reads between markers that stand at the very start", function()
		helpers.assert_eq(typed("{clipboard|between:[,]}", "[x]"), "x")
		helpers.assert_eq(typed("{clipboard|between:[,]|default:none}", "[]x"), "none")
		helpers.assert_eq(typed("{clipboard|between:/d/,}", "x/d/abc"), "abc")
		helpers.assert_eq(typed("{clipboard|between:,/}", "abc/d"), "abc")
	end)

	helpers.it("takes the markers as written, not as patterns", function()
		helpers.assert_eq(typed("{clipboard|between:.,.}", "a.b.c"), "b")
		helpers.assert_eq(typed("{clipboard|between:(,)}", "f(x)y"), "x")
	end)

	helpers.it("answers nothing for a word the text does not have", function()
		helpers.assert_eq(typed("{clipboard|word:2}", "one two"), "two")
		helpers.assert_eq(typed("{clipboard|word:9|default:none}", "one two"), "none")
	end)

	helpers.it("leaves a text shorter than the cut whole", function()
		helpers.assert_eq(apply("truncate", "ab", { n = 5 }), "ab")
		helpers.assert_eq(apply("truncate", "abc", { n = 3 }), "abc")
		helpers.assert_eq(apply("truncate", "éàù", { n = 2 }), "éà")
	end)

	helpers.it("names a filter it has no implementation for", function()
		local ok, failure = pcall(apply, "nope", "x")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, "template filter without implementation: nope")
	end)
end)
