--- tests/unit/hotstrings/engine/template/test_argument_bounds.lua

--- ==============================================================================
--- MODULE: Hotstring Template Argument Bounds
--- DESCRIPTION:
--- Each argument of a tag at its exact limit and one step beyond it: counts,
--- durations, key repeats, date offsets, paths, addresses, names and lists, with
--- the refusal the loader logs and the editor shows.
--- ==============================================================================

local helpers = require("tests.helpers")

local engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), require("core.fs.engine.file_head").read)

--- Asserts that templates compile.
local function accepts(...)
	for _, template in ipairs({ ... }) do
		local result = engine.compile(template, { os = "linux" })
		helpers.assert_eq(result.reason, nil, template)
		helpers.assert_eq(result.ok, true, template)
	end
end

--- Asserts that templates are refused for one reason.
local function refuses(reason, ...)
	for _, template in ipairs({ ... }) do
		local result = engine.compile(template, { os = "linux" })
		helpers.assert_eq(result.ok, false, template)
		helpers.assert_eq(result.reason, reason, template)
	end
end

helpers.describe("template argument bounds: numbers and time (hotstring-templates)", function()
	helpers.it("reads a count of digits only, up to nine digits", function()
		refuses("bad_argument", "{clipboard|line:abc}", "{repeat:abc}x{/repeat}", "{clipboard|line:1.5}")
		accepts("{random:100000000-999999999}", "{random:0-5}")
	end)

	helpers.it("names the variable of a random range that is no range", function()
		local result = engine.compile("{random:abc}")
		helpers.assert_eq(result.reason, "bad_argument")
		helpers.assert_eq(result.name, "random")
	end)

	helpers.it("takes a name of thirty-two characters and no more", function()
		accepts("{counter:" .. string.rep("a", 32) .. "}")
		refuses("bad_argument", "{counter:" .. string.rep("a", 33) .. "}")
	end)

	helpers.it("refuses a duration that ends with its dot or rounds below one millisecond", function()
		refuses("bad_duration", "{wait:1.s}", "{wait:0.0001s}", "{wait:0}")
		accepts("{wait:1}", "{wait:0.001s}")
	end)

	helpers.it("repeats a key from one to fifty times", function()
		accepts("{key:a*1}", "{key:a*50}")
		refuses("bad_key", "{key:a*0}", "{key:a*51}")
	end)

	helpers.it("takes an offset amount up to a hundred thousand written in six digits", function()
		accepts("{date:+100000d}", "{date:+000001d}")
		refuses("bad_argument", "{date:+100001d}", "{date:+0000001d}")
	end)
end)

helpers.describe("template argument bounds: paths and texts (hotstring-templates)", function()
	helpers.it("keeps a file path relative, plain and of bounded length", function()
		accepts("{file:" .. string.rep("a", 120) .. "}", "{file:a/b.txt}")
		refuses("bad_argument", "{file:" .. string.rep("a", 121) .. "}", "{file:~x}", "{file:a\\:b}", "{file:a:b}",
			"{file:a\\b}", "{file:a\tb}", "{file:/a}", "{file:a//b}", "{file:a/./b}", "{file:a/../b}", "{file:a/..}")
	end)

	helpers.it("takes a calculation of two hundred characters and no more", function()
		accepts("{calc:1" .. string.rep("+1", 99) .. " }")
		refuses("bad_expression", "{calc:10" .. string.rep("+1", 99) .. " +1}", "{calc:-" .. string.rep("1", 200) .. "}")
		accepts("{calc:" .. string.rep("1", 200) .. "}")
	end)

	helpers.it("takes a workflow identifier of sixty-four characters and no more", function()
		accepts("{workflow:" .. string.rep("a", 64) .. "}")
		refuses("bad_argument", "{workflow:" .. string.rep("a", 65) .. "}")
	end)

	helpers.it("takes a category of eighty characters and no control character", function()
		accepts("{random:#" .. string.rep("é", 80) .. "}")
		refuses("bad_argument", "{random:#" .. string.rep("é", 81) .. "}", "{random:#a\tb}", "{random:#   }")
	end)

	helpers.it("takes a padding width from 1 to 999 and one padding character", function()
		accepts("{clipboard|pad:1}", "{clipboard|pad:999}", "{clipboard|pad:5,é}")
		refuses("bad_argument", "{clipboard|pad:1000}", "{clipboard|pad:5,a,b}", "{clipboard|pad:5,ab}",
			"{clipboard|pad:5,}")
	end)

	helpers.it("names the filter whose argument is missing", function()
		local result = engine.compile("{clipboard|line}")
		helpers.assert_eq(result.reason, "missing_argument")
		helpers.assert_eq(result.name, "line")
	end)

	helpers.it("knows a language tag only when it is written as one", function()
		accepts("{clipboard|number:fr}", "{clipboard|number:fr-CH}")
		refuses("bad_argument", "{clipboard|number:fr1}", "{clipboard|number:f}")
	end)

	helpers.it("counts sixteen local names and refuses a seventeenth, stored or set", function()
		local stores = {}
		for index = 1, 16 do stores[index] = "{clipboard|store:n" .. index .. "|hide}" end
		accepts(table.concat(stores))
		refuses("too_many_locals", table.concat(stores) .. "{clipboard|store:extra}")
		refuses("too_many_locals", table.concat(stores) .. "{set:extra=1}")
	end)

	helpers.it("accepts a template of two thousand characters and no more", function()
		accepts(string.rep("é", 2000))
		refuses("template_too_long", string.rep("é", 2001))
	end)
end)
