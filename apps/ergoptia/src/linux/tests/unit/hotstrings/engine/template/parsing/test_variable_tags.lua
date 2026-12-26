--- tests/unit/hotstrings/engine/template/parsing/test_variable_tags.lua

--- ==============================================================================
--- MODULE: Template Variable Tags
--- DESCRIPTION:
--- What a `{name:argument}` tag loads as: the argument each variable needs, its
--- bounds, and the refusal the user reads when it is wrong.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

local typed, refuses, ops = World.typed, World.refuses, World.ops

helpers.describe("template variable tags: missing and extra arguments (hotstring-templates)", function()
	helpers.it("refuses a tag without a name", function()
		refuses("{}", "empty_tag", nil, 1)
		refuses("a{:x}", "empty_tag", nil, 2)
		refuses("{|upper}", "empty_tag", nil, 1)
	end)

	helpers.it("refuses an argument where none is taken", function()
		refuses("{enter:x}", "unexpected_argument", "enter")
		refuses("{clipboard:x}", "unexpected_argument", "clipboard")
	end)

	helpers.it("asks for a required argument that is absent or empty", function()
		refuses("{counter}", "missing_argument", "counter")
		refuses("{counter:}", "missing_argument", "counter")
		refuses("{wait:}", "missing_argument", "wait")
	end)

	helpers.it("calls an empty optional argument a bad one", function()
		refuses("{short_id:}", "bad_argument", "short_id")
		refuses("{random:}", "bad_argument", "random")
		helpers.assert_eq(typed("a{type:}b"), "ab")
	end)
end)

helpers.describe("template variable tags: bounds (hotstring-templates)", function()
	helpers.it("keeps the bounds of each generator, not those of a repeat", function()
		helpers.assert_eq(World.engine.compile("{password:128}").ok, true)
		helpers.assert_eq(World.engine.compile("{sleep:60}").ok, true)
		refuses("{password:7}", "bad_argument")
		refuses("{short_id:3}", "bad_argument")
	end)

	helpers.it("draws between the two bounds of a range", function()
		helpers.assert_eq(typed("{random:3-9}"), "9")
		helpers.assert_eq(typed("{random:4-4}"), "4")
		refuses("{random:9-3}", "bad_argument")
		refuses("{random:3}", "bad_argument", "random")
	end)

	helpers.it("waits the seconds of a sleep", function()
		helpers.assert_eq(ops("{sleep:2}")[1].wait, 2000)
	end)

	helpers.it("types one of the options of a random choice", function()
		helpers.assert_eq(typed("{random_choice:a,b,c}"), "c")
	end)
end)

helpers.describe("template variable tags: checked arguments (hotstring-templates)", function()
	helpers.it("knows only the personal fields of the registry", function()
		helpers.assert_eq(typed("{pi:iban}", "FR76"), "FR76")
		refuses("{pi:shoe_size}", "bad_argument", "pi")
	end)

	helpers.it("refuses a calculation it cannot read", function()
		refuses("{calc:1+}", "bad_expression", "calc")
		helpers.assert_eq(typed("{calc:1+2}"), "3")
	end)

	helpers.it("runs a workflow only by a plain id", function()
		helpers.assert_eq(ops("{workflow:my_flow-2}")[1].workflow, "my_flow-2")
		refuses("{workflow:two words}", "bad_argument", "workflow")
		refuses("{workflow:a/b}", "bad_argument", "workflow")
	end)

	helpers.it("needs a name and a value to set", function()
		refuses("{set:name}", "bad_argument", "set")
		helpers.assert_eq(typed("{set:x=1}{get:x}"), "1")
	end)
end)
