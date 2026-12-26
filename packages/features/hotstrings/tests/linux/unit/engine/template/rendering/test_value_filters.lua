--- tests/unit/hotstrings/engine/template/rendering/test_value_filters.lua

--- ==============================================================================
--- MODULE: Hotstring Template Value Filters
--- DESCRIPTION:
--- What each short text filter types from a clipboard value, the values it
--- leaves alone, and the refusal of two modules that define one filter.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.unit.hotstrings.engine.template.rendering.render_probe")

local function filtered(filter, value)
	return Probe.of_clipboard("{clipboard|hide|store:a}{clipboard|" .. filter .. "}", value)
end

helpers.describe("template value filters (hotstring-templates)", function()
	helpers.it("decodes a URL and writes a slug without outer dashes", function()
		helpers.assert_eq(filtered("urldecode", "a%20b%41%c3%a9"), "a bAé")
		helpers.assert_eq(filtered("urlencode", "a b"), "a%20b")
		helpers.assert_eq(filtered("slug", " «Héllo, World!» "), "hello-world")
	end)

	helpers.it("keeps the rest of the text when the end marker is absent", function()
		helpers.assert_eq(filtered("between:[,]", "x[abc"), "abc")
		helpers.assert_eq(filtered("between:[,]", "x[abc]y"), "abc")
	end)

	helpers.it("changes case and selects lines and words", function()
		helpers.assert_eq(filtered("lower", "ÀBC"), "àbc")
		helpers.assert_eq(filtered("squash", "a  \n\t b c"), "a b c")
		helpers.assert_eq(filtered("first_line", "one\ntwo"), "one")
		helpers.assert_eq(filtered("line:2", "one\ntwo"), "two")
		helpers.assert_eq(filtered("line:3|default:none", "one\ntwo"), "none")
		helpers.assert_eq(filtered("lines:2", "one\ntwo\nthree"), "one\ntwo")
		helpers.assert_eq(filtered("lines:9", "one"), "one")
		helpers.assert_eq(filtered("word:2", "one  two"), "two")
	end)

	helpers.it("counts, reverses and keeps digits", function()
		helpers.assert_eq(filtered("count_words", " a  bb c "), "3")
		helpers.assert_eq(filtered("length", "été"), "3")
		helpers.assert_eq(filtered("reverse", "abé"), "éba")
		helpers.assert_eq(filtered("digits", "+33 (0)6"), "3306")
		helpers.assert_eq(filtered("replace:a,o", "banana"), "bonono")
		helpers.assert_eq(filtered("regex:[0-9]+", "ab 42 cd"), "42")
	end)

	helpers.it("pads a short value and leaves a long one whole", function()
		helpers.assert_eq(filtered("pad:3", "7"), "007")
		helpers.assert_eq(filtered("pad:3", "abcd"), "abcd")
	end)

	helpers.it("adds a prefix or a suffix to a value that holds text, never to an empty one", function()
		helpers.assert_eq(filtered("prefix:p-", "x"), "p-x")
		helpers.assert_eq(filtered("suffix:-s", "x"), "x-s")
		helpers.assert_eq(filtered("hide|prefix:p-", "x"), "")
		helpers.assert_eq(filtered("hide|suffix:-s", "x"), "")
	end)

	helpers.it("capitalizes a value that is empty", function()
		helpers.assert_eq(filtered("hide|capitalize", "x"), "")
	end)

	helpers.it("refuses to load two modules that define one filter", function()
		local modules = { "hotstrings.engine.template.filters", "hotstrings.engine.template.casing" }
		local saved = {}
		for _, name in ipairs(modules) do saved[name], package.loaded[name] = package.loaded[name], nil end
		package.loaded[modules[2]] = { FILTERS = { upper = function() end }, unaccent = function() end }
		local ok, failure = pcall(require, modules[1])
		for _, name in ipairs(modules) do package.loaded[name] = saved[name] end
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("implemented twice: upper", 1, true) ~= nil, tostring(failure))
	end)
end)
