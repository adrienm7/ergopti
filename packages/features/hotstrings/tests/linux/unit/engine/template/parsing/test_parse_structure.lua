--- tests/unit/hotstrings/engine/template/parsing/test_parse_structure.lua

--- ==============================================================================
--- MODULE: Hotstring Template Parse Structure
--- DESCRIPTION:
--- The shape of a template: literal braces, raw text arguments, block tags and
--- their ends, what may follow the cursor and the conditions a block reads.
--- ==============================================================================

local helpers = require("tests.helpers")

local Template = require("hotstrings.engine.template")
local Entry = require("hotstrings.engine.template.entry")

local REGISTRY_PATH = require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json")
local engine = Entry.load_engine(REGISTRY_PATH, require("core.fs.engine.file_head").read)

--- Types a template that needs no value and returns its text operations.
local function typed(template)
	local compiled = engine.compile(template, { os = "linux" })
	helpers.assert_eq(compiled.reason, nil, template)
	local result = engine.render(compiled, { os = "linux", provider = function() return "clip" end })
	helpers.assert_eq(result.reason, nil, template)
	local out = {}
	for index, op in ipairs(result.ops) do out[index] = op.text or op.paste or op.notify or op.open end
	return table.concat(out, "|")
end

--- Asserts one refusal with its reason and offending name.
local function refuses(template, reason, name)
	local result = engine.compile(template, { os = "linux" })
	helpers.assert_eq(result.ok, false, template)
	helpers.assert_eq(result.reason, reason, template)
	if name then helpers.assert_eq(result.name, name, template) end
end

helpers.describe("template structure: literals (hotstring-templates)", function()
	helpers.it("types doubled braces as one brace each and loses nothing around them", function()
		helpers.assert_eq(typed("{{abc}}def"), "{abc}def")
		helpers.assert_eq(typed("x{clipboard}{{"), "xclip{")
		helpers.assert_eq(typed("a{{b}}c"), "a{b}c")
		helpers.assert_eq(typed("}}"), "}")
	end)

	helpers.it("keeps a pipe inside the arguments that are read verbatim", function()
		helpers.assert_eq(typed("{type:a|b}"), "a|b")
		helpers.assert_eq(typed("{paste:a|b}"), "a|b")
		helpers.assert_eq(typed("{notify:a|b}"), "a|b")
		helpers.assert_eq(typed("{set:x=a|b}{get:x}"), "a|b")
		helpers.assert_eq(typed("{open:https://example.org/a|b}"), "https://example.org/a|b")
		helpers.assert_eq(#engine.compile("{choose:a|b}").nodes[1].options, 2)
	end)
end)

helpers.describe("template structure: blocks (hotstring-templates)", function()
	helpers.it("accepts nothing after a block end or an else", function()
		refuses("{repeat:2}a{/repeat:2}", "unexpected_argument", "/repeat")
		refuses("{if:clipboard}a{/if x}", "unexpected_argument", "/if")
		refuses("{if:clipboard}a{else x}b{/if}", "unexpected_argument", "else")
		refuses("{if:clipboard}a{else:1}b{/if}", "unexpected_argument", "else")
	end)

	helpers.it("needs the argument of a block", function()
		refuses("{repeat}a{/repeat}", "missing_argument", "repeat")
		refuses("{repeat|3}a{/repeat}", "missing_argument", "repeat")
		refuses("{if}a{/if}", "missing_argument", "if")
		refuses("{if|x}a{/if}", "missing_argument", "if")
		helpers.assert_eq(typed("{repeat:1}a{/repeat}"), "a")
	end)

	helpers.it("refuses a condition that reads a flow tag", function()
		refuses("{if:repeat:1}x{/if}", "bad_condition", "repeat")
		refuses("{if:repeat:2}x{/if}", "bad_condition", "repeat")
		refuses("{if:if:a}x{/if}", "bad_condition", "if")
	end)

	helpers.it("refuses a condition on a system whose registry has none", function()
		local handle = assert(io.open(REGISTRY_PATH, "rb"))
		local data = require("core.text.engine.json").decode(handle:read("*a"))
		handle:close()
		for _, variable in ipairs(data.variables) do
			if variable.id == "if" then variable.os.linux = "no" end
		end
		local limited = Template.new(data)
		local result = limited.compile("{if:clipboard}a{/if}", { os = "linux" })
		helpers.assert_eq(result.reason, "unavailable_on_os")
		helpers.assert_eq(result.name, "if")
		helpers.assert_eq(limited.compile("{if:clipboard}a{/if}", { os = "macos" }).ok, true)
		helpers.assert_eq(limited.compile("{if:clipboard}a{/if}").ok, true)
	end)
end)

helpers.describe("template structure: the cursor is last (hotstring-templates)", function()
	helpers.it("refuses every action after the cursor", function()
		local actions = { "{key:a}", "{enter}", "{tab}", "{wait:1}", "{sleep:1}", "{paste:x}", "{notify:x}", "{beep}",
			"{open:https://example.org}", "{workflow:w}", "{ask:q}", "{click}", "{clipboard|paste}",
			"{clipboard|open}" }
		for _, action in ipairs(actions) do
			local result = engine.compile("{cursor}" .. action)
			helpers.assert_eq(result.reason, "cursor_not_last", action)
		end
	end)

	helpers.it("lets text, values and blocks follow the cursor", function()
		for _, template in ipairs({ "{cursor}abc", "{cursor}{clipboard}", "{cursor}{clipboard|upper}",
			"{cursor}{repeat:2}a{/repeat}", "{cursor}{if:clipboard}a{/if}" }) do
			helpers.assert_eq(engine.compile(template).reason, nil, template)
		end
	end)
end)

helpers.describe("template structure: errors that are not refusals (hotstring-templates)", function()
	--- An engine whose variable lookup fails with the given error.
	local function broken(failure)
		local damaged = Entry.load_engine(REGISTRY_PATH, require("core.fs.engine.file_head").read)
		setmetatable(damaged.registry.var, { __index = function() error(failure, 0) end })
		return damaged
	end

	helpers.it("raises the error itself, unchanged", function()
		local ok, failure = pcall(broken("boom").compile, "{unknown}")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, "boom")
		local details = { code = 1 }
		ok, failure = pcall(broken(details).compile, "{unknown}")
		helpers.assert_eq(ok, false)
		helpers.assert_true(rawequal(failure, details), "the same error object")
	end)
end)
