--- tests/unit/hotstrings/engine/template/parsing/test_blocks_and_conditions.lua

--- ==============================================================================
--- MODULE: Template Braces, Blocks And Conditions
--- DESCRIPTION:
--- How a template with braces, `{if}` and `{repeat}` blocks, a cursor or a draw
--- loads: what it types, and where a broken one is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

local typed, refuses = World.typed, World.refuses

helpers.describe("template braces (hotstring-templates)", function()
	helpers.it("points at a brace that has no partner", function()
		refuses("a}b", "unbalanced_brace", nil, 2)
		refuses("\195\169{clipboard", "unbalanced_brace", nil, 2)
		refuses("{clip{board}", "unbalanced_brace", nil, 1)
	end)

	helpers.it("limits the size of a template and reports it at its start", function()
		local limit = World.engine.limits.template_max_chars
		helpers.assert_eq(World.engine.compile(string.rep("a", limit)).ok, true)
		refuses(string.rep("a", limit + 1), "template_too_long", nil, 1)
	end)
end)

helpers.describe("template blocks (hotstring-templates)", function()
	helpers.it("closes only the block that is open", function()
		refuses("{if:clipboard}a{/repeat}", "unexpected_block_end", "/repeat")
		refuses("a{else}b", "unexpected_block_end", "else")
		refuses("{repeat:2}a{else}{/repeat}", "unexpected_block_end", "else")
		refuses("{if:clipboard}a{else}b{else}c{/if}", "unexpected_block_end", "else")
	end)

	helpers.it("types one branch of a condition, never both", function()
		helpers.assert_eq(typed("{if:clipboard=y}a{else}b{/if}", "y"), "a")
		helpers.assert_eq(typed("{if:clipboard=y}a{else}b{/if}", "n"), "b")
	end)

	helpers.it("stops at the nesting limit", function()
		local depth = World.engine.limits.nesting_max
		local function nested(count)
			return string.rep("{repeat:1}", count) .. "x" .. string.rep("{/repeat}", count)
		end
		helpers.assert_eq(typed(nested(depth)), "x")
		refuses(nested(depth + 1), "nesting_too_deep", "repeat")
	end)

	helpers.it("names the innermost block left open", function()
		refuses("{repeat:2}a", "unclosed_block", "repeat", 1)
		refuses("{if:clipboard}{repeat:2}x", "unclosed_block", "repeat", 15)
	end)

	helpers.it("limits the named values of one template", function()
		local function sets(count)
			local out = {}
			for index = 1, count do out[index] = "{set:v" .. index .. "=1}" end
			return table.concat(out)
		end
		local limit = World.engine.limits.locals_max
		helpers.assert_eq(World.engine.compile(sets(limit)).ok, true)
		refuses(sets(limit + 1), "too_many_locals", nil, 1)
	end)
end)

helpers.describe("template conditions (hotstring-templates)", function()
	helpers.it("tells different from contains", function()
		helpers.assert_eq(typed("{if:clipboard!=x}a{else}b{/if}", "y"), "a")
		helpers.assert_eq(typed("{if:clipboard!=x}a{else}b{/if}", "x"), "b")
	end)

	helpers.it("reads a stored value and filters it", function()
		helpers.assert_eq(typed("{set:x=a}{if:get:x|upper=A}ok{/if}"), "ok")
	end)

	helpers.it("refuses a draw or a sending filter as a condition", function()
		refuses("{if:random:#greetings}a{/if}", "not_whole_output", "random")
		refuses("{if:clipboard|paste}a{/if}", "bad_condition", "paste")
		refuses("{if:if:a|b}x{/if}", "bad_condition", "if")
	end)
end)

helpers.describe("template cursor and draws (hotstring-templates)", function()
	helpers.it("places one cursor, outside every repeat", function()
		refuses("{cursor}a{cursor}", "duplicate_cursor")
		refuses("{repeat:2}a{cursor}{/repeat}", "cursor_not_last", "cursor")
		helpers.assert_eq(typed("{if:clipboard}a{cursor}b{/if}"), "ab")
	end)

	helpers.it("keeps a draw as the whole output", function()
		local draw = World.engine.compile("{random:#greetings}")
		helpers.assert_eq(draw.draw.category, "greetings")
		refuses("Hi {random:#greetings}", "not_whole_output", "random")
		refuses("{if:clipboard}{random:#greetings}{/if}", "not_whole_output", "random")
		refuses("{random:#greetings|upper}", "not_whole_output", "random")
	end)
end)
