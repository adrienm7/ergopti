--- tests/unit/hotstrings/engine/template/test_render_bounds.lua

--- ==============================================================================
--- MODULE: Hotstring Template Render Bounds
--- DESCRIPTION:
--- Each render limit at its exact value and one beyond, the conditions of a
--- block, what a driver must give the renderer, the one-line preview and the
--- values and actions a driver learns before it renders.
--- ==============================================================================

local helpers = require("tests.helpers")

local engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), require("core.fs.engine.file_head").read)

--- Renders a template with the given env fields over a minimal env.
local function render(template, fields)
	local env = { os = "linux", provider = function() return "clip" end }
	for key, value in pairs(fields or {}) do env[key] = value end
	local compiled = engine.compile(template)
	helpers.assert_eq(compiled.reason, nil, template)
	return engine.render(compiled, env)
end

--- Renders with a clipboard of a given value.
local function with_clipboard(template, value)
	return render(template, { provider = function() return value end })
end

local function refused(template, reason, fields)
	local result = render(template, fields)
	helpers.assert_eq(result.ok, false, template)
	helpers.assert_eq(result.reason, reason, template)
end

--- Asserts that an env or a value is rejected with a message.
local function raises(fn, message)
	local ok, failure = pcall(fn)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
end

helpers.describe("template render limits (hotstring-templates)", function()
	helpers.it("types two hundred operations and refuses one more, text or key", function()
		local keys = "{repeat:50}{key:a*4}{/repeat}"
		helpers.assert_eq(#render(keys).ops, 200)
		refused(keys .. "{beep}", "too_many_operations")
		refused(keys .. "x", "too_many_operations")
		helpers.assert_eq(#render("{repeat:50}{key:a*3}{/repeat}{repeat:49}{key:a}{/repeat}x").ops, 200)
	end)

	helpers.it("types twenty thousand characters and refuses one more", function()
		helpers.assert_eq(#with_clipboard("{clipboard}", string.rep("a", 20000)).ops[1].text, 20000)
		helpers.assert_eq(with_clipboard("{clipboard}", string.rep("a", 20001)).reason, "output_too_long")
	end)

	helpers.it("reads a value of a hundred thousand characters and refuses one more", function()
		helpers.assert_eq(with_clipboard("{clipboard|length}", string.rep("a", 100000)).ops[1].text, "100000")
		local result = with_clipboard("{clipboard|length}", string.rep("a", 100001))
		helpers.assert_eq(result.reason, "value_too_long")
		helpers.assert_eq(result.name, "clipboard")
	end)

	helpers.it("waits ten seconds in all and refuses one millisecond more", function()
		helpers.assert_eq(render("{wait:4s}{wait:6s}").ok, true)
		refused("{wait:10s}{wait:1}", "wait_too_long")
	end)

	helpers.it("refuses an empty value even when a filter would fill it", function()
		local result = with_clipboard("{clipboard|length}", "")
		helpers.assert_eq(result.reason, "empty_value")
		helpers.assert_eq(result.name, "clipboard")
		helpers.assert_eq(with_clipboard("a{clipboard|default:x}", "").ops[1].text, "ax")
	end)

	helpers.it("types nothing at all for an empty text", function()
		helpers.assert_eq(render("{type:}").ops, {})
		helpers.assert_eq(render("{set:x=}{get:x}").ops, {})
		helpers.assert_eq(render("{clipboard|hide|paste}").ops, {})
	end)
end)

helpers.describe("template conditions (hotstring-templates)", function()
	local function branch(condition, value)
		return with_clipboard("{if:" .. condition .. "}yes{else}no{/if}", value).ops[1].text
	end

	helpers.it("compares a whole value with =", function()
		helpers.assert_eq(branch("clipboard=fr", "fr"), "yes")
		helpers.assert_eq(branch("clipboard=f", "fr"), "no")
		helpers.assert_eq(branch("clipboard!=f", "fr"), "yes")
	end)

	helpers.it("looks for a plain text anywhere with ~", function()
		helpers.assert_eq(branch("clipboard~No", "Notes"), "yes")
		helpers.assert_eq(branch("clipboard~tes", "Notes"), "yes")
		helpers.assert_eq(branch("clipboard~zzz", "Notes"), "no")
		helpers.assert_eq(branch("clipboard~N.t", "Notes"), "no")
		helpers.assert_eq(branch("clipboard~", ""), "yes")
	end)
end)

helpers.describe("template env and errors (hotstring-templates)", function()
	helpers.it("needs an os and a provider", function()
		local compiled = engine.compile("x")
		for _, env in ipairs({ { provider = function() end }, { os = "linux" }, { os = 1, provider = function() end } }) do
			raises(function() engine.render(compiled, env) end, "template env needs os and provider")
		end
		raises(function() engine.render(compiled) end, "template env needs os and provider")
	end)

	helpers.it("raises the fault of a driver as it is", function()
		local ok, failure = pcall(render, "{uuid}", { uuid = function() error("boom", 0) end })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, "boom")
		ok, failure = pcall(with_clipboard, "{clipboard}", 12)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, "template provider clipboard returned a number")
		local details = { code = 1 }
		ok, failure = pcall(render, "{uuid}", { uuid = function() error(details, 0) end })
		helpers.assert_eq(ok, false)
		helpers.assert_true(rawequal(failure, details), "the same error object")
	end)

	helpers.it("needs the clock for a date and leaves a draw to the driver", function()
		raises(function() render("{date}") end, "template env.now is required")
		raises(function() render("{random:#greetings}") end, "a draw is resolved by the driver")
	end)

	helpers.it("refuses a variable of the registry it does not know how to type", function()
		local handle = assert(io.open(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), "rb"))
		local data = require("core.text.engine.json").decode(handle:read("*a"))
		handle:close()
		data.variables[#data.variables + 1] = { id = "weather", family = "text", arg = "none", required = false,
			text = true, os = { linux = "yes" } }
		local extended = require("hotstrings.engine.template").new(data)
		local result = extended.render(extended.compile("{weather}"), { os = "linux", provider = function() end })
		helpers.assert_eq(result.reason, "provider_unavailable")
		helpers.assert_eq(result.name, "weather")
	end)
end)

helpers.describe("template preview and requirements (hotstring-templates)", function()
	helpers.it("shows an address and a workflow in brackets", function()
		local text = engine.preview(engine.compile("{open:https://example.org}{workflow:w_1}{key:a}{enter}"),
			{ os = "linux", provider = function() end })
		helpers.assert_eq(text, "[https://example.org][w_1][a]↵")
	end)

	helpers.it("asks for a repeated value once", function()
		local needs = engine.requirements(engine.compile("{clipboard}{clipboard|upper}{if:clipboard}x{/if}"))
		helpers.assert_eq(needs, { { name = "clipboard" } })
	end)

	helpers.it("says that each key, effect and sink acts", function()
		for _, template in ipairs({ "{key:a}", "{enter}", "{tab}", "{paste:x}", "{open:https://example.org}",
			"{workflow:w}", "{notify:x}", "{beep}", "{clipboard|paste}", "{clipboard|open}",
			"{repeat:2}{beep}{/repeat}", "{if:clipboard}{else}{tab}{/if}" }) do
			local _, acts = engine.requirements(engine.compile(template))
			helpers.assert_eq(acts, true, template)
		end
		local _, acts = engine.requirements(engine.compile("{clipboard|upper}{wait:1}{cursor}"))
		helpers.assert_eq(acts, false)
	end)
end)
